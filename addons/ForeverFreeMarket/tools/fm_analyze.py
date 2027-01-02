#!/usr/bin/env python3
"""ForeverFreeMarket analyzer: market questions answered from the saved data, outside the game.

Reads the ForeverFreeMarket saved variables (and optionally Auctionator / ForeverArtisan ones) and
prints tables; it writes nothing. Standard library only, Python 3.8+.

Usage (from anywhere):
  python3 fm_analyze.py summary
  python3 fm_analyze.py item "Camp Tent"
  python3 fm_analyze.py price "Camp Tent" --hours 8 --conf 0.9 --qty 20 --cost 240
  python3 fm_analyze.py movers
  python3 fm_analyze.py sales
  python3 fm_analyze.py craft --prof Leatherworking
  python3 fm_analyze.py flips [--top 30] [--no-sweeps] [--older <ForeverFreeMarket.lua copy> ...]
                              [--feed-dump <feed-dump.jsonl.gz>]
  python3 fm_analyze.py room [item ...] [--days 7] [--share 25]
  python3 fm_analyze.py listings [--rows 40] [--resamples 1000] [--plans 5] [--older <ForeverFreeMarket.lua copy> ...]
  python3 fm_analyze.py waits [--resamples 300] [--older <ForeverFreeMarket.lua copy> ...]
  python3 fm_analyze.py holds [--draws 2000] [--feed <Feed.lua>] [--older <ForeverFreeMarket.lua copy> ...]
  python3 fm_analyze.py levels --items <ItemSparse.csv> <Item.csv> [--older <ForeverFreeMarket.lua copy> ...]
  python3 fm_analyze.py weeks [--weights 100 50] [--share 0.8] [--min-profit 50s] [--rows 30]
                              [--older <ForeverFreeMarket.lua copy> ...]
  python3 fm_analyze.py rises [<ForeverFreeMarket.lua> [<older copy> ...]]
  python3 fm_analyze.py confidence [<ForeverFreeMarket.lua> [<older copy> ...]]

Paths are found automatically (the game's WTF folder next to the AddOns folder, or one mounted at
~/mnt/WTF); override with --sv <ForeverFreeMarket.lua> and --addon <AddOns/ForeverFreeMarket folder>.
"""

import argparse
import bisect
import collections
import csv
import functools
import glob
import gzip
import json
import math
import os
import random
import re
import statistics
import sys
import textwrap
import time

EPOCH = 1767225600  # minutes since this moment (2026-01-01 UTC) in all ForeverFreeMarket stamps
AUCTIONATOR_DAY0 = None  # computed from local time like Auctionator (2020-01-01 00:00 local)
AH_CUT = 0.05
CLEAN_GAP_MIN = 8 * 60  # longer deep scan gaps cannot tell sales from expiries (Forever lists for 2/8/24h)
MIN_COVER_H = 2.0  # hours of usable scan intervals before a sales rate is shown
POST_HOURS = {'1': 2, '2': 8, '3': 24}  # Forever post durations by the PostItem duration index

# --------------------------------------------------------------------------- Lua saved variables

_TOKEN = re.compile(r'''
    (?P<ws>\s+)
  | (?P<comment>--[^\n]*)
  | (?P<str>"(?:[^"\\]|\\.)*")
  | (?P<num>-?(?:\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+)|-?inf(?![A-Za-z0-9_])|-?nan(?![A-Za-z0-9_]))
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*)
  | (?P<sym>[\[\]{}=,;])
''', re.S | re.X)

_ESCAPES = {'n': '\n', 't': '\t', 'r': '\r', '\\': '\\', '"': '"', "'": "'", 'a': '\a', 'b': '\b',
            'f': '\f', 'v': '\v', '\n': '\n'}


def _unescape(body):
    if '\\' not in body:
        return body
    out = []
    i, n = 0, len(body)
    while i < n:
        ch = body[i]
        if ch != '\\':
            out.append(ch)
            i += 1
            continue
        nxt = body[i + 1]
        if nxt.isdigit():
            j = i + 1
            while j < n and j < i + 4 and body[j].isdigit():
                j += 1
            out.append(chr(int(body[i + 1:j])))
            i = j
        else:
            out.append(_ESCAPES.get(nxt, nxt))
            i += 2
    return ''.join(out)


def _tokens(text):
    for m in _TOKEN.finditer(text):
        kind = m.lastgroup
        if kind in ('ws', 'comment'):
            continue
        yield kind, m.group(kind)


class _Parser:
    def __init__(self, text):
        self.it = _tokens(text)
        self.tok = next(self.it, (None, None))

    def advance(self):
        tok = self.tok
        self.tok = next(self.it, (None, None))
        return tok

    def expect(self, value):
        kind, val = self.advance()
        if val != value:
            raise ValueError('expected %r, got %r' % (value, val))

    def value(self):
        kind, val = self.advance()
        if kind == 'str':
            return _unescape(val[1:-1])
        if kind == 'num':
            if val in ('inf', '-inf', 'nan', '-nan'):
                return float(val)
            f = float(val)
            return int(f) if f.is_integer() and 'e' not in val.lower() and '.' not in val else f
        if kind == 'name':
            return {'true': True, 'false': False, 'nil': None}.get(val, val)
        if val == '{':
            return self.table()
        raise ValueError('unexpected token %r' % (val,))

    def table(self):
        result = {}
        index = 1
        while True:
            kind, val = self.tok
            if val == '}':
                self.advance()
                return result
            if val == '[':
                self.advance()
                key = self.value()
                self.expect(']')
                self.expect('=')
                result[key] = self.value()
            else:
                result[index] = self.value()
                index += 1
            kind, val = self.tok
            if val in (',', ';'):
                self.advance()


def load_saved_variables(path):
    """{global name: value} of a WoW SavedVariables file (latin-1 text keeps raw bytes)."""
    with open(path, 'rb') as fh:
        text = fh.read().decode('latin-1')
    parser = _Parser(text)
    out = {}
    while parser.tok[0] is not None:
        kind, name = parser.advance()
        if kind != 'name':
            continue
        parser.expect('=')
        out[name] = parser.value()
    return out


def as_list(table):
    if isinstance(table, list):
        return table
    if not isinstance(table, dict):
        return []
    return [table[i] for i in range(1, len(table) + 1) if i in table]


def fix_text(s):
    """latin-1 decoded UTF-8 -> proper text."""
    if not isinstance(s, str):
        return s
    try:
        return s.encode('latin-1').decode('utf-8')
    except (UnicodeDecodeError, UnicodeEncodeError):
        return s


# --------------------------------------------------------------------------- the cancel lines of 1.88 to 1.215.0
CANCELS_REPAIR = 1  # the AddOn's mark of a mended log (R.cancelsRepair)


def mend_cancels(r):
    """A realm's R.events as the AddOn's one-time repair leaves it (FM.RepairCancels in scan/Ledger.lua, FRV-826): until
    1.215.0 every sale and expiry of an auction while you were online was logged as a cancel too. Each word of the AH
    (nsold, nexpired) takes one ocancel line of its auction in its minute, else the next one: that line becomes the sale
    of an auction of one unit (osold), the end of one that ran out (ogone), or goes (a stack's sale, one another line
    tells of). A file the AddOn mended already is left as it is. Returns (events, sold, gone, dropped, kept)"""
    events = as_list(r.get('events'))
    mark = r.get('cancelsRepair')
    if isinstance(mark, (int, float)) and mark >= CANCELS_REPAIR:
        return events, 0, 0, 0, 0
    words, cancels, told = {}, [], {'nsold': set(), 'nexpired': set()}
    for i, line in enumerate(events):
        f = line.split(',') if isinstance(line, str) else []
        t = b36(f[0]) if len(f) > 2 else None
        if t is None:
            continue
        if f[2] in ('nsold', 'nexpired') and len(f) > 4 and f[4]:
            words.setdefault((f[1], f[4]), []).append({'t': t, 'kind': f[2], 'taken': False})
        elif len(f) > 6 and f[6]:
            if f[2] == 'ocancel':
                cancels.append((i, t, f))
            elif f[2] == 'osold':
                told['nsold'].add((f[1], f[6]))
            elif f[2] in ('ogone', 'oexpire'):
                told['nexpired'].add((f[1], f[6]))
    new, sold, gone, dropped = {}, 0, 0, 0
    for gap in (0, 1):
        for i, t, f in cancels:
            if i in new:
                continue
            ident = (f[1], f[6])
            word = next((w for w in words.get(ident, []) if not w['taken'] and abs(w['t'] - t) == gap), None)
            if not word:
                continue
            word['taken'] = True
            if ident in told[word['kind']] or (word['kind'] == 'nsold' and (b36(f[4]) or 1) > 1):
                new[i] = None
                dropped += 1
                continue
            sale = word['kind'] == 'nsold'
            new[i] = ','.join(f[:2] + ['osold' if sale else 'ogone'] + f[3:])
            told[word['kind']].add(ident)
            sold, gone = sold + (1 if sale else 0), gone + (0 if sale else 1)
    lines = [new.get(i, line) for i, line in enumerate(events)]
    return [line for line in lines if line is not None], sold, gone, dropped, len(cancels) - len(new)

# --------------------------------------------------------------------------- CBOR (Auctionator)


def cbor_loads(data):
    pos = 0

    def read(n):
        nonlocal pos
        chunk = data[pos:pos + n]
        pos += n
        return chunk

    def length(info):
        if info < 24:
            return info
        size = {24: 1, 25: 2, 26: 4, 27: 8}.get(info)
        if size is None:
            return None  # indefinite
        return int.from_bytes(read(size), 'big')

    def item():
        nonlocal pos
        initial = data[pos]
        pos += 1
        major, info = initial >> 5, initial & 31
        if major == 0:
            return length(info)
        if major == 1:
            return -1 - length(info)
        if major in (2, 3):
            n = length(info)
            if n is None:
                parts = []
                while data[pos] != 0xff:
                    parts.append(item())
                pos += 1
                raw = b''.join(p if isinstance(p, bytes) else p.encode('latin-1') for p in parts)
            else:
                raw = read(n)
            return raw if major == 2 else raw.decode('utf-8', 'replace')
        if major == 4:
            n = length(info)
            if n is None:
                out = []
                while data[pos] != 0xff:
                    out.append(item())
                pos += 1
                return out
            return [item() for _ in range(n)]
        if major == 5:
            n = length(info)
            out = {}
            if n is None:
                while data[pos] != 0xff:
                    k = item()
                    out[k] = item()
                pos += 1
                return out
            for _ in range(n):
                k = item()
                out[k] = item()
            return out
        if major == 6:
            length(info)
            return item()
        # major 7
        if info == 20:
            return False
        if info == 21:
            return True
        if info in (22, 23):
            return None
        import struct
        if info == 25:
            h = int.from_bytes(read(2), 'big')
            sign = -1 if h & 0x8000 else 1
            exp, frac = (h >> 10) & 0x1f, h & 0x3ff
            if exp == 0:
                return sign * frac * 2 ** -24
            if exp == 31:
                return sign * float('inf') if frac == 0 else float('nan')
            return sign * (1 + frac / 1024) * 2 ** (exp - 15)
        if info == 26:
            return struct.unpack('>f', read(4))[0]
        if info == 27:
            return struct.unpack('>d', read(8))[0]
        return None

    return item()

# --------------------------------------------------------------------------- formatting


def b36(s):
    if s is None or s == '':
        return None
    try:
        return int(s, 36)
    except ValueError:
        return None


def money(c):
    if c is None:
        return '-'
    c = int(round(c))
    sign = '-' if c < 0 else ''
    c = abs(c)
    g, s, cc = c // 10000, (c // 100) % 100, c % 100
    if g:
        return '%s%dg %02ds %02dc' % (sign, g, s, cc)
    if s:
        return '%s%ds %02dc' % (sign, s, cc)
    return '%s%dc' % (sign, cc)


def parse_money(text):
    """'3s50c', '1g2s', '350' (copper) -> copper"""
    if text is None:
        return None
    t = str(text).replace(' ', '').lower()
    if re.fullmatch(r'\d+', t):
        return int(t)
    total = 0
    for amount, unit in re.findall(r'(\d+)([gsc])', t):
        total += int(amount) * {'g': 10000, 's': 100, 'c': 1}[unit]
    return total


def stamp_to_epoch(s):
    m = b36(s)
    return None if m is None else EPOCH + m * 60


def ago(epoch, now=None):
    if epoch is None:
        return '?'
    d = (now or time.time()) - epoch
    if d < 3600:
        return '%dm' % (d // 60)
    if d < 172800:
        return '%.1fh' % (d / 3600)
    return '%.1fd' % (d / 86400)


def when(epoch):
    return time.strftime('%d.%m. %H:%M', time.localtime(epoch)) if epoch else '?'


def table(rows, headers):
    rows = [[str(c) for c in r] for r in rows]
    widths = [len(h) for h in headers]
    for r in rows:
        for i, c in enumerate(r):
            widths[i] = max(widths[i], len(c))
    line = '  '.join(h.ljust(widths[i]) for i, h in enumerate(headers))
    print(line)
    print('  '.join('-' * w for w in widths))
    for r in rows:
        print('  '.join(c.rjust(widths[i]) if i else c.ljust(widths[i]) for i, c in enumerate(r)))

# --------------------------------------------------------------------------- paths


def find_paths(args):
    here = os.path.dirname(os.path.abspath(__file__))
    addon = args.addon or os.path.dirname(here)
    if args.sv:
        sv = args.sv
    else:
        candidates = []
        roots = [os.path.join(addon, '..', '..', '..', 'WTF'), os.path.expanduser('~/mnt/WTF')]
        for root in roots:
            candidates += glob.glob(os.path.join(root, 'Account', '*', 'SavedVariables', 'ForeverFreeMarket.lua'))
        if not candidates:
            sys.exit('ForeverFreeMarket.lua saved variables not found (play once, /reload, or pass --sv)')
        sv = max(candidates, key=os.path.getmtime)
    return os.path.abspath(addon), os.path.abspath(sv)

# --------------------------------------------------------------------------- market data

# scans (field 23, 1.137, FRV-436): the scans a merged record holds, empty (1) for a record of one scan; buys (field 24):
# those of them with a buy, which Picks' trust counts (FM.Buyers: intervals)
DEEP_FIELDS = ['t', 'min', 'qty', 'n', 'q5', 'q20', 'median', 'own', 'gap', 'sold', 'soldN', 'soldVal',
               'amb', 'rep', 'new', 'newMin', 'ladder', 'sales', 'newLadder', 'ownMin', 'minOther', 'soldLow', 'scans',
               'buys']
CARRIED = ['min', 'qty', 'n', 'q5', 'q20', 'median', 'own', 'ladder', 'ownMin', 'minOther']
# the compact format of a full deep record (FRV-883, core/Records.lua, REFERENCE.md Data format): the characters of its three
# that say which fields are empty, repeat another or are written, those states in their order, the fields only "d" has
COMPACT_DIGITS = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'
COMPACT_STATES = [('priced', 2), ('n', 2), ('q5', 2), ('q20', 2), ('median', 4), ('gap', 4), ('sold', 2), ('soldN', 2),
                  ('soldLow', 4), ('amb', 2), ('rep', 2), ('new', 2), ('newMin', 4)]
COMPACT_MORE = ['own', 'ladder', 'sales', 'newLadder', 'ownMin', 'minOther', 'scans', 'buys']


def parse_ladder(s):
    out = []
    for part in (s or '').split('/'):
        bits = part.split(':')
        if len(bits) >= 2 and bits[0]:
            out.append(tuple(b36(b) or 0 for b in bits))
    return out


def character_settings(account, realm, char=None):
    """The settings the AddOn's plan reads for one character (1.68, FRV-228): the account-wide ones
    (ForeverMarketDB.settings, kept as they were before 1.68) with that character's own on top
    (realms[...].settings[char]: filters, the Picks row, the shares of C/24h, the Profit rule). char = its key or
    full name, any case; without one the character with settings that was seen last. Returns (settings, key or None)"""
    settings = dict(account or {})
    own = realm.get('settings') if isinstance(realm, dict) else None
    if not isinstance(own, dict) or not own:
        return settings, None
    info = realm.get('charInfo') if isinstance(realm.get('charInfo'), dict) else {}
    key = None
    if char:
        want = char.lower()
        for k in own:
            full = (info.get(k) or {}).get('full') if isinstance(info.get(k), dict) else None
            if k.lower() == want or (isinstance(full, str) and full.lower() == want):
                key = k
        if key is None:
            sys.exit('No settings of the character %s, known: %s' % (char, ', '.join(sorted(own))))
    else:
        def seen(k):
            e = info.get(k)
            return (e.get('seen') or 0) if isinstance(e, dict) else 0
        key = max(sorted(own), key=seen)
    if isinstance(own.get(key), dict):
        settings.update(own[key])
    return settings, key


def to36(n):
    """a whole number in base36"""
    digits, out = '0123456789abcdefghijklmnopqrstuvwxyz', ''
    while True:
        n, rest = divmod(n, 36)
        out = digits[rest] + out
        if not n:
            return out


def unpack_record(raw, before):
    """A compact record ('c...' or 'd...', FRV-883) behind one of the minute `before`: its fields as the old format has them"""
    def number(text):
        n = 0
        for ch in text:
            n = n * 62 + COMPACT_DIGITS.index(ch)
        return n

    delta, layout, state = int(raw[1:3], 36), number(raw[3:6]), {}
    for name, states in COMPACT_STATES:
        layout, state[name] = divmod(layout, states)
    values = iter(raw[6 if raw[0] == 'c' else 8:].split(','))
    f = dict.fromkeys(DEEP_FIELDS, '')
    f['t'] = 'r' + to36(before + delta)
    if state['priced']:
        f['min'] = next(values)
    f['qty'] = next(values)
    f['n'] = f['qty'] if state['n'] else next(values)
    if state['priced']:
        f['q5'] = f['qty'] if state['q5'] else next(values)
        f['q20'] = f['q5'] if state['q20'] else next(values)
    if state['median']:
        f['median'] = f['min'] if state['median'] == 1 else next(values)
    if state['gap']:
        f['gap'] = next(values) if state['gap'] == 3 else to36(delta + state['gap'] - 1)
    if state['sold']:
        f['sold'] = next(values)
        f['soldN'] = f['sold'] if state['soldN'] else next(values)
        f['soldVal'] = next(values)
    for name in ('amb', 'rep', 'new'):
        if state[name]:
            f[name] = next(values)
    if state['newMin']:
        f['newMin'] = {1: f['min'], 2: f['median']}.get(state['newMin']) or next(values)
    if state['soldLow']:
        f['soldLow'] = {1: '0', 2: f['sold']}.get(state['soldLow']) or next(values)
    if raw[0] == 'd':
        more = number(raw[6:8])
        for bit, name in enumerate(COMPACT_MORE):
            if more >> bit & 1:
                f[name] = next(values)
    out = [f[name] for name in DEEP_FIELDS]
    while len(out) > 22 and out[-1] == '':
        out.pop()
    return out


def detail_records(detail):
    """The records of an item's 'd' in either format as lists of fields of the old one, oldest first. Compact ones without a
    record before them are left out: nothing tells their time"""
    out, before = [], None
    for raw in (detail or '').split(';'):
        if not raw:
            continue
        if raw[0] in 'cd':
            if before is None:
                continue
            f = unpack_record(raw, before)
        else:
            f = raw.split(',')
        before = int(f[0][1:], 36)
        out.append(f)
    return out


class Market:
    def __init__(self, sv_path, realm=None, char=None):
        self.sv_path = sv_path
        self.sv_dir = os.path.dirname(sv_path)
        self.saved_at = os.path.getmtime(sv_path)
        data = load_saved_variables(sv_path).get('ForeverMarketDB') or {}
        realms = data.get('realms') or {}
        if not realms:
            sys.exit('No market data yet.')
        if realm:
            matches = [k for k in realms if realm.lower() in k.lower()]
            if not matches:
                sys.exit('Realm not found, known: ' + ', '.join(realms))
            # the neutral Auction House's bucket (FRV-896) comes last: a realm's name alone is a faction's
            self.realm_key = min(matches, key=lambda k: k.endswith('-Neutral'))
        else:
            def last_scan(k):
                scans = as_list(realms[k].get('scans'))
                return stamp_to_epoch(scans[-1].split(',')[0][1:]) if scans else 0
            # the neutral one only when --realm names it
            self.realm_key = max([k for k in realms if not k.endswith('-Neutral')] or realms, key=last_scan)
        self.r = realms[self.realm_key]
        self.r['events'] = mend_cancels(self.r)[0]  # a file no build with FRV-826 has saved yet
        self.settings, self.char = character_settings(data.get('settings'), self.r, char)
        self.items = self.r.get('items') or {}
        self.names = {k: fix_text(v) for k, v in (self.r.get('names') or {}).items()}
        # the items with full depth: R.depth since 1.80 (FRV-144), R.watch in an older file
        self.depth = self.r.get('depth') or self.r.get('watch') or {}
        self.scans = [s.split(',') for s in as_list(self.r.get('scans'))]
        self._auctionator = None
        self.now = time.time()

    # ---- names
    def name(self, key):
        return self.names.get(str(key)) or self.extra_names().get(str(key)) or 'item:%s' % key

    def extra_names(self):
        if not hasattr(self, '_extra_names'):
            self._extra_names = {}
        return self._extra_names

    def find(self, query):
        q = str(query).strip()
        if q in self.items or q in self.names:
            return [q]
        m = re.search(r'item:(\d+)', q)
        if m:
            return [m.group(1)]
        if q.isdigit():
            return [q]
        low = q.lower()
        exact = [k for k, n in self.names.items() if n.lower() == low]
        if exact:
            return exact
        return sorted([k for k, n in self.names.items() if low in n.lower()], key=lambda k: len(self.names[k]))

    # ---- records
    def records(self, key):
        item = self.items.get(str(key)) or {}
        out = []
        last_full = None
        for f in detail_records(item.get('d')):
            kind, t = f[0][0], stamp_to_epoch(f[0][1:])
            if kind == 'b':
                out.append({'kind': 'b', 't': t, 'min': b36(f[1]) if len(f) > 1 else None,
                            'qty': b36(f[2]) if len(f) > 2 else 0, 'own': len(f) > 3 and f[3] == '1'})
                continue
            if len(f) > 1 and f[1] == '=':
                rec = {k: (last_full or {}).get(k) for k in CARRIED}
                rec.update({'kind': 'r', 't': t, 'gap': b36(f[2]) if len(f) > 2 else None, 'unchanged': True,
                            'scans': (b36(f[3]) if len(f) > 3 else None) or 1})
                for k in ('sold', 'soldN', 'soldVal', 'amb', 'rep', 'new', 'soldLow', 'buys'):
                    rec[k] = 0
                out.append(rec)
                continue
            rec = {'kind': 'r', 't': t}
            for i, name in enumerate(DEEP_FIELDS[1:], start=1):
                v = f[i] if i < len(f) else ''
                if name in ('ladder', 'sales', 'newLadder'):
                    rec[name] = parse_ladder(v)
                else:
                    rec[name] = b36(v)
            for k in ('sold', 'soldN', 'soldVal', 'amb', 'rep', 'new', 'own', 'qty', 'n'):
                rec[k] = rec[k] or 0
            rec['scans'] = rec['scans'] or 1
            last_full = rec
            out.append(rec)
        return out

    def rollups(self, key):
        item = self.items.get(str(key)) or {}
        out = []
        for raw in (item.get('r') or '').split(';'):
            f = raw.split(',')
            if len(f) < 10:
                continue
            day = b36(f[0][1:])
            n, n_min, min_min, sum_min, sum_qty, sold, sold_val, amb, gap = (b36(x) or 0 for x in f[1:10])
            # the day's units bought at the cheapest price and its answers to a price (FRV-1020); None: a day begun before
            bought = b36(f[13]) if len(f) > 13 else None
            answers = None if bought is None else (b36(f[14]) or 0) if len(f) > 14 else 0
            out.append({'day': day, 'date': EPOCH + day * 86400, 'n': n, 'nMin': n_min, 'sumMin': sum_min, 'minMin': min_min or None,
                        'avgMin': sum_min / n_min if n_min else None, 'avgQty': sum_qty / n if n else 0,
                        'sold': sold, 'soldVal': sold_val, 'amb': amb, 'gap': gap, 'bought': bought, 'answers': answers})
        return out

    def months(self, key):
        """The item's monthly rollups (daily rollups older than 30 days, 60 until 1.290): 'M<month>,days,sumDay,low,scans,n,sumQty'
        and, on a month line written from 1.90 on (FRV-317), ',sold,soldVal,soldDays'. Without those fields, or with no
        measured day (soldDays 0), the month's demand is not known: 'sold' and 'soldVal' are None, never 0."""
        item = self.items.get(str(key)) or {}
        out = []
        for raw in (item.get('m') or '').split(';'):
            f = raw.split(',')
            if len(f) < 7 or not f[0].startswith('M'):
                continue
            month = b36(f[0][1:])
            days, sum_day, low, scans, n, sum_qty = (b36(x) for x in f[1:7])
            sold, sold_val, sold_days = (b36(x) for x in f[7:10]) if len(f) >= 10 else (None, None, None)
            known = sold is not None and sold_val is not None and bool(sold_days)
            out.append({'month': month, 'year': 2026 + month // 12, 'mon': month % 12 + 1, 'days': days or 0,
                        'avg': sum_day / days if days and sum_day else None, 'low': low, 'scans': scans or 0,
                        'n': n or 0, 'avgQty': sum_qty / n if n and sum_qty else 0,
                        'sold': sold if known else None, 'soldVal': sold_val if known else None,
                        'soldDays': sold_days if known else None})
        return out

    def searches(self, key):
        """The item's AH search records. One of an item search ('i') from before the AddOn's repair of FRV-276 (all
        of them in data an older build saved) divided a grouped row's price by its count: its ladder keeps only the
        levels of one unit, which a single auction made, and 'exact' is False when it had others."""
        item = self.items.get(str(key)) or {}
        repaired = (self.r.get('itemSearchRepaired') or {}).get('t')
        out = []
        for raw in (item.get('s') or '').split(';'):
            f = raw.split(',')
            if len(f) < 5:
                continue
            rec = {'t': stamp_to_epoch(f[0][1:]), 'kind': f[1], 'full': f[2] == '1', 'n': b36(f[3]) or 0,
                   'ladder': parse_ladder(f[4]), 'exact': True}
            if rec['kind'] == 'i' and (repaired is None or rec['t'] < repaired):
                kept = [level for level in rec['ladder'] if len(level) >= 2 and level[1] == 1]
                rec['exact'] = len(kept) == len(rec['ladder'])
                rec['ladder'] = kept
            if len(f) >= 10 and f[5]:
                rec.update({'gap': b36(f[5]), 'sold': b36(f[6]) or 0, 'soldVal': b36(f[7]) or 0,
                            'rep': b36(f[8]) or 0, 'new': b36(f[9]) or 0})
            out.append(rec)
        return out

    # ---- derived
    def demand(self, key, hours=72):
        """Units bought per hour: deep scan diffs + exact search diffs within the window.

        Only deep scan intervals up to CLEAN_GAP_MIN count: over longer gaps every vanished auction could
        have expired, so they cannot tell sales apart. Rates stay None below MIN_COVER_H hours of usable
        intervals, because a 20 minute window extrapolated to a day is noise."""
        since = self.now - hours * 3600
        sold = amb = new = 0.0
        cover = 0.0
        intervals = long_skipped = 0
        new_ratios = []
        prev_min = None
        for rec in self.records(key):
            if rec['kind'] != 'r':
                continue
            if rec['t'] and rec['t'] >= since and rec.get('gap'):
                if rec['gap'] > CLEAN_GAP_MIN:
                    long_skipped += 1
                    prev_min = rec.get('min') or prev_min
                    continue
                cover += rec['gap'] / 60
                sold += rec['sold']
                amb += rec['amb']
                new += rec['new']
                intervals += 1
                if prev_min and rec.get('newLadder'):
                    for level in rec['newLadder']:
                        new_ratios.append((level[0] / prev_min, level[1]))
            prev_min = rec.get('min') or prev_min
        s_sold = s_cover = 0.0
        for rec in self.searches(key):
            # exact by auction ID, but over long gaps cancelled auctions pile up among the "sold" ones
            if rec['t'] and rec['t'] >= since and rec.get('gap') and rec['gap'] <= CLEAN_GAP_MIN:
                s_sold += rec['sold']
                s_cover += rec['gap'] / 60
        if cover < MIN_COVER_H:  # fall back to the daily rollups (older than 72h, provable sales only)
            for roll in self.rollups(key)[-7:]:
                cover += roll['gap'] / 60
                sold += roll['sold']
        rate_low = sold / cover if cover else None
        rate_mid = (sold + 0.5 * amb) / cover if cover else None
        rate_high = (sold + amb) / cover if cover else None
        new_rate = new / cover if cover else None
        if s_cover >= 1 and rate_mid is not None and cover >= MIN_COVER_H:
            # exact search diffs are short but precise: pool them
            rate_mid = (rate_mid * cover + (s_sold / s_cover) * s_cover * 0.5) / (cover + s_cover * 0.5)
        elif s_cover >= MIN_COVER_H and s_cover > cover:
            rate_low = rate_mid = rate_high = s_sold / s_cover
            cover = s_cover
        if cover < MIN_COVER_H:
            rate_low = rate_mid = rate_high = None
        return {'low': rate_low, 'mid': rate_mid, 'high': rate_high, 'cover': cover, 'intervals': intervals,
                'longSkipped': long_skipped, 'newRate': new_rate, 'newRatios': new_ratios}

    def current(self, key):
        """Freshest view of the market: ladder, min, qty, age."""
        recs = self.records(key)
        deep = next((r for r in reversed(recs) if r['kind'] == 'r'), None)
        browse = next((r for r in reversed(recs) if r['kind'] == 'b'), None)
        search = next((s for s in reversed(self.searches(key)) if s['exact']), None)
        view = {'source': None, 't': None, 'min': None, 'qty': 0, 'ladder': None, 'approx': False}
        candidates = []
        if deep:
            candidates.append(('deep', deep['t'], deep))
        if browse:
            candidates.append(('browse', browse['t'], browse))
        if search:
            candidates.append(('search', search['t'], search))
        if not candidates:
            return view
        source, t, rec = max(candidates, key=lambda c: c[1] or 0)
        view.update({'source': source, 't': t})
        if source == 'search':
            view['ladder'] = [(u, q) for u, q in rec['ladder']]
            view['min'] = rec['ladder'][0][0] if rec['ladder'] else None
            view['qty'] = sum(q for _, q in rec['ladder'])
            view['partial'] = not rec['full'] or rec['n'] > len(rec['ladder'])
        else:
            view['min'] = rec.get('min')
            view['qty'] = rec.get('qty') or 0
            ladder = deep.get('ladder') if deep and source == 'deep' else None
            if not ladder and source == 'deep':
                ladder = self.last_scan_ladder(key, deep['t'])
            if ladder:
                view['ladder'] = [(u, q) for u, q in ladder]
            elif deep and deep.get('min'):
                view['ladder'] = approx_ladder(deep)
                view['approx'] = True
            elif rec.get('min'):
                view['ladder'] = [(rec['min'], rec.get('qty') or 0)]
                view['approx'] = True
        return view

    def has_variants(self, key):
        """random suffix item (the AddOn saw different names under this item ID)"""
        return (self.items.get(str(key)) or {}).get('v') == 1

    def last_scan_ladder(self, key, t, skip_own=False):
        """Exact price ladder of the newest deep scan, from its auction fingerprints (kept for every item)."""
        last = self.r.get('last') or {}
        if not last.get('t') or abs(last['t'] - t) > 120:
            return None
        fps = (last.get('fp') or {}).get(str(key))
        if not fps:
            return None
        levels = {}
        for fp in fps.split(','):
            bits = fp.split(':')
            if len(bits) < 3 or (skip_own and bits[0] == '@'):
                continue
            count, buyout = b36(bits[1]) or 1, b36(bits[2]) or 0
            unit = int(buyout / count + 0.5)
            levels[unit] = levels.get(unit, 0) + count
        return sorted(levels.items()) or None

    # ---- Auctionator history
    def auctionator(self):
        if self._auctionator is not None:
            return self._auctionator
        self._auctionator = {}
        path = os.path.join(self.sv_dir, 'Auctionator.lua')
        if not os.path.exists(path):
            return self._auctionator
        try:
            sv = load_saved_variables(path)
            # first, so a price database that cannot be read does not cost them
            self.vendor = {str(k): v for k, v in (sv.get('AUCTIONATOR_VENDOR_PRICE_CACHE') or {}).items()}
            db = sv.get('AUCTIONATOR_PRICE_DATABASE') or {}
            realms = [_price_parts(v) for k, v in db.items() if k != '__dbversion']
            # the realm with the most data
            for part in max(realms, key=lambda parts: sum(map(len, parts)), default=[]):
                raw = cbor_loads(part.encode('latin-1')) or {}  # an empty table reads as a list
                for key, value in raw.items():
                    if isinstance(value, (bytes, bytearray)):
                        value = cbor_loads(bytes(value))  # older per item CBOR format
                    value = _str_keys(value)
                    if isinstance(value, dict):
                        self._auctionator[_text(key)] = value
            if realms and not self._auctionator:
                print('(Auctionator history not readable: no item found in its price database)')
        except Exception as exc:  # history is optional
            print('(Auctionator history not readable: %s)' % exc)
        return self._auctionator

    def vendor_price(self, key):
        self.auctionator()
        return getattr(self, 'vendor', {}).get(str(key))


def _price_parts(entry):
    """The CBOR strings of a realm's entry in AUCTIONATOR_PRICE_DATABASE: one string, or a table of them (each part
    holds up to 10,000 items, no item is in two) next to serialized = true; none for any other form."""
    return [part for part in ([entry] if isinstance(entry, str) else as_list(entry)) if isinstance(part, str)]


def _text(value):
    return value.decode('latin-1') if isinstance(value, (bytes, bytearray)) else str(value)


def _str_keys(value):
    """WoW's CBOR writes strings as byte strings: make dict keys plain text, recursively."""
    if isinstance(value, dict):
        return {_text(k): _str_keys(v) for k, v in value.items()}
    if isinstance(value, list):
        return [_str_keys(v) for v in value]
    return value


def approx_ladder(rec):
    """Piecewise ladder from deep record stats when no full ladder is stored."""
    m, qty = rec['min'], rec.get('qty') or 0
    q5, q20, med = rec.get('q5') or 0, rec.get('q20') or 0, rec.get('median') or m
    pts = [(m, max(1, q5 // 2)), (int(m * 1.05), max(0, q5 - q5 // 2)), (int(m * 1.2), max(0, q20 - q5))]
    rest = max(0, qty - q20)
    if rest:
        pts.append((max(int(m * 1.2) + 1, med), rest // 2))
        pts.append((max(int(m * 1.2) + 2, int(med * 1.3)), rest - rest // 2))
    return [p for p in pts if p[1] > 0]

# --------------------------------------------------------------------------- price model


def _poisson(lam, rng):
    if lam <= 0:
        return 0
    if lam > 60:
        return max(0, int(round(rng.gauss(lam, math.sqrt(lam)))))
    L, k, p = math.exp(-lam), 0, 1.0
    while True:
        p *= rng.random()
        if p <= L:
            return k
        k += 1


def simulate(ladder, price, n, hours, rate, rate_shape, new_rate, frac_below, sims=4000, seed=7):
    """P(all n units sold within hours), expected fraction sold."""
    ahead = sum(q for u, q in ladder if u <= price)  # equal price: older listings first
    rng = random.Random(seed)
    all_sold = 0
    sold_total = 0.0
    for _ in range(sims):
        lam = rng.gammavariate(rate_shape, rate / rate_shape) if rate > 0 else 0
        demand = _poisson(lam * hours, rng)
        undercut = _poisson(new_rate * hours * frac_below, rng) if new_rate else 0
        got = demand - ahead - undercut
        if got >= n:
            all_sold += 1
        sold_total += min(n, max(0, got))
    return all_sold / sims, sold_total / sims / n, ahead


def fraction_below(ratios, price, cur_min):
    if not cur_min:
        return 0.7
    target = price / cur_min
    if sum(q for _, q in ratios) >= 5:
        total = sum(q for _, q in ratios)
        below = sum(q for r, q in ratios if r < target) + 0.5 * sum(q for r, q in ratios if r == target)
        return below / total
    return 0.5 if price <= cur_min else 0.85


def recommend(market, key, hours, conf, qty, cost=None, mode='all', rate_per_day=None):
    view = market.current(key)
    dem = market.demand(key)
    out = {'view': view, 'demand': dem, 'rows': [], 'pick': None}
    if not view['ladder'] or not view['min']:
        return out
    if rate_per_day is not None:  # your own assumption: wide uncertainty
        rate, shape = rate_per_day / 24, 1.0
    else:
        rate = dem['mid'] or 0
        shape = max(0.7, min(12.0, (dem['cover'] or 0) / 6))
    ladder = sorted(view['ladder'])
    cur_min = view['min']
    candidates = set()
    for u, _ in ladder[:12]:
        candidates.add(max(1, u - 1))
    candidates.add(max(1, cur_min - 1))
    for f in (0.9, 0.95, 0.97):
        candidates.add(max(1, int(cur_min * f)))
    if cost:
        candidates.add(int(math.ceil(cost / (1 - AH_CUT))))
    # new listings (competition) per hour: measured when there is enough data, else as many as are bought
    measured = (dem['cover'] or 0) >= MIN_COVER_H
    new_rate = (dem['newRate'] or 0) if measured else rate
    ratios = dem['newRatios'] if measured else []
    rows = []
    for p in sorted(candidates):
        frac = fraction_below(ratios, p, cur_min)
        p_all, e_frac, ahead = simulate(ladder, p, qty, hours, rate, shape, new_rate, frac)
        revenue = e_frac * qty * p * (1 - AH_CUT)
        profit = revenue - e_frac * qty * cost if cost else None
        rows.append({'price': p, 'ahead': ahead, 'pAll': p_all, 'eFrac': e_frac, 'revenue': revenue, 'profit': profit})
    out['rows'] = rows
    metric = 'pAll' if mode == 'all' else 'eFrac'
    ok = [r for r in rows if r[metric] >= conf and (cost is None or r['price'] * (1 - AH_CUT) >= cost)]
    out['pick'] = max(ok, key=lambda r: r['price']) if ok else None
    return out

# --------------------------------------------------------------------------- commands


def cmd_summary(m, args):
    print('Data: %s  (saved %s ago)' % (m.sv_path, ago(m.saved_at)))
    print('Realm: %s   items tracked: %d   with full depth: %d' % (m.realm_key, len(m.items), len(m.depth)))
    deep = [s for s in m.scans if s[0].startswith('r')]
    browse = [s for s in m.scans if s[0].startswith('b')]
    print('Scans stored: %d deep, %d Auctionator' % (len(deep), len(browse)))
    rows = []
    for s in m.scans[-12:]:
        t = stamp_to_epoch(s[0][1:])
        rows.append([when(t), 'deep' if s[0][0] == 'r' else 'auctionator', s[1] if len(s) > 1 else '',
                     b36(s[2]) or '' if len(s) > 2 else '', b36(s[3]) or '' if len(s) > 3 else '',
                     (b36(s[8]) or 0) if len(s) > 8 and s[8] else '', money(b36(s[6])) if len(s) > 6 else ''])
    table(rows, ['when', 'type', 'src', 'auctions', 'items', 'sold~', 'gold'])
    gold = [g.split(',') for g in as_list(m.r.get('gold'))]
    if gold:
        print('\nGold (last entries):')
        for g in gold[-6:]:
            print('  %s  %-12s %s' % (when(stamp_to_epoch(g[0])), g[1], money(b36(g[2]))))


def cmd_item(m, args):
    for key in m.find(args.query)[:3]:
        print('=' * 78)
        print('%s  [%s]  %s' % (m.name(key), key, '(full depth: %s)' % m.depth[key] if key in m.depth else ''))
        if m.has_variants(key):
            print('Random suffix item: "of Spirit", "of the Eagle"... share this key, so prices mix variants of different value')
        view = m.current(key)
        dem = m.demand(key)
        print('Now: %s, %s listed  (%s, %s ago%s)' % (money(view['min']), view['qty'], view['source'], ago(view['t']),
              ', ladder approximated' if view['approx'] else ''))
        if dem['mid'] is not None:
            print('Bought: %.1f/day (range %.1f-%.1f), new listings %.1f/day, coverage %.1fh in %d intervals' % (
                dem['mid'] * 24, (dem['low'] or 0) * 24, (dem['high'] or 0) * 24, (dem['newRate'] or 0) * 24,
                dem['cover'], dem['intervals']))
        elif dem['cover']:
            print('Bought: not enough data yet (%.1fh of usable scan intervals, needs %.0fh%s)' % (
                dem['cover'], MIN_COVER_H, '; %d interval(s) over 8h skipped' % dem['longSkipped'] if dem['longSkipped'] else ''))
        else:
            print('Bought: unknown yet (needs deep scans or searches of this item at most 8h apart)')
        if view['ladder']:
            print('Ladder: ' + '  '.join('%s x%d' % (money(u), q) for u, q in sorted(view['ladder'])[:10]))
        vendor = m.vendor_price(key)
        if vendor:
            print('Vendor sells it for: %s' % money(vendor))
        recs = m.records(key)[-args.rows:]
        if recs:
            rows = []
            for r in recs:
                if r['kind'] == 'b':
                    rows.append([when(r['t']), 'auc', money(r['min']), r['qty'], '', '', '', '', ''])
                else:
                    rows.append([when(r['t']), 'deep' + ('=' if r.get('unchanged') else ''), money(r['min']), r['qty'],
                                 r.get('own') or '', '%dm' % r['gap'] if r.get('gap') else '', r['sold'] or '', r['amb'] or '',
                                 '%s@%s' % (r['new'], money(r['newMin'])) if r['new'] else ''])
            table(rows, ['when', 'src', 'min', 'qty', 'yours', 'gap', 'sold', 'sold?', 'new'])
        searches = m.searches(key)[-6:]
        if searches:
            print('Searches:')
            for s in searches:
                extra = ' | %dm: sold %d, reposted %d, new %d' % (s['gap'], s['sold'], s['rep'], s['new']) if s.get('gap') else ''
                print('  %s %s%s  %s%s' % (when(s['t']), s['kind'], '' if s['full'] else ' (partial)',
                      '  '.join('%s x%d' % (money(u), q) for u, q in s['ladder'][:6]), extra))
        roll = m.rollups(key)[-10:]
        if roll:
            print('Daily (older than 72h):')
            for d in roll:
                print('  %s  min %s avg %s  qty~%d  sold %d (+%d?)' % (time.strftime('%d.%m.', time.gmtime(d['date'])),
                      money(d['minMin']), money(d['avgMin']), d['avgQty'], d['sold'], d['amb']))
        months = m.months(key)[-12:]
        if months:
            print('Monthly (older than the daily ones):')
            for mo in months:
                demand = ('sold %d for %s on %d measured days' % (mo['sold'], money(mo['soldVal']), mo['soldDays'])
                          if mo['sold'] is not None else 'sold not known')
                print('  %02d.%d  low %s avg %s  %d days  qty~%d  %s' % (mo['mon'], mo['year'], money(mo['low']),
                      money(mo['avg']), mo['days'], mo['avgQty'], demand))
        hist = m.auctionator().get(key)
        if hist and args.history:
            day0 = auctionator_day0()
            print('Auctionator daily history:')
            days = sorted(int(d) for d in (hist.get('h') or {}))
            for d in days[-14:]:
                h = hist.get('h', {}).get(str(d))
                lo = (hist.get('l') or {}).get(str(d)) if isinstance(hist.get('l'), dict) else None
                a = (hist.get('a') or {}).get(str(d))
                print('  %s  low %s  high %s  qty %s' % (time.strftime('%d.%m.', time.localtime(day0 + d * 86400)),
                      money(lo), money(h), a))


def auctionator_day0():
    return time.mktime((2020, 1, 1, 0, 0, 0, 0, 0, -1))


def cmd_price(m, args):
    keys = m.find(args.query)
    if not keys:
        sys.exit('Item not found: %s' % args.query)
    key = keys[0]
    cost = parse_money(args.cost) if args.cost else None
    res = recommend(m, key, args.hours, args.conf, args.qty, cost, args.mode, args.rate)
    view, dem = res['view'], res['demand']
    print('%s [%s]: now %s, %s listed (%s, %s ago)' % (m.name(key), key, money(view['min']), view['qty'],
          view['source'], ago(view['t'])))
    if args.rate is not None:
        print('Demand assumed: %.1f/day (--rate)' % args.rate)
    elif dem['mid'] is None:
        print('Demand unknown: needs %.0fh of deep scans (or searches) at most 8h apart, has %.1fh.' % (
            MIN_COVER_H, dem['cover'] or 0))
        print('Give your own estimate with --rate <sold per day> (e.g. from: sales) to simulate anyway.')
        return
    else:
        print('Demand ~%.1f/h (%.1f/day), new listings ~%.1f/day, coverage %.1fh' % (
            dem['mid'], dem['mid'] * 24, (dem['newRate'] or 0) * 24, dem['cover']))
    if not res['rows']:
        print('No market data for this item.')
        return
    rows = []
    for r in res['rows']:
        rows.append([money(r['price']), r['ahead'], '%.0f%%' % (r['pAll'] * 100), '%.0f%%' % (r['eFrac'] * 100),
                     money(r['revenue']), money(r['profit']) if r['profit'] is not None else ''])
    table(rows, ['price', 'cheaper', 'P(all %d sold %dh)' % (args.qty, args.hours), 'E[sold]', 'E[revenue]', 'E[profit]'])
    pick = res['pick']
    if pick:
        print('\nPick: %s  (P(all)=%.0f%%, expected %.0f%% sold within %dh)' % (money(pick['price']), pick['pAll'] * 100,
              pick['eFrac'] * 100, args.hours))
    else:
        print('\nNo price reaches %.0f%% %s within %dh%s.' % (args.conf * 100, 'all sold' if args.mode == 'all' else 'sold',
              args.hours, ' above cost' if cost else ''))
    if view.get('approx'):
        print('(ladder approximated from summary stats: an item gets exact depth once you post or search it)')


def cmd_movers(m, args):
    rows = []
    for key in m.items:
        recs = [r for r in m.records(key) if r.get('min')]
        if len(recs) < 2:
            continue
        last = recs[-1]
        if last['t'] < m.now - 36 * 3600:
            continue
        # the record closest to 24h before the last one, at least 12h older
        older = [r for r in recs if r['t'] <= last['t'] - 12 * 3600]
        if not older:
            continue
        old = min(older, key=lambda r: abs(last['t'] - 24 * 3600 - r['t']))
        change = last['min'] / old['min'] - 1
        dem = m.demand(key, hours=48)
        per_day = dem['mid'] * 24 if dem['mid'] is not None else None
        turnover = per_day * last['min'] if per_day is not None else None
        rows.append((key, change, last, old, per_day, turnover))
    traded = [r for r in rows if r[5] is not None]
    print('Most traded (estimated copper turnover per day):')
    if traded:
        best = sorted(traded, key=lambda r: -r[5])[:args.top]
        table([[m.name(k)[:30], money(l['min']), l['qty'], '%.0f' % pd, money(t), '%+.0f%%' % (c * 100)]
               for k, c, l, o, pd, t in best], ['item', 'min', 'listed', 'sold/day', 'turnover/day', 'price'])
    else:
        print('  not enough data yet: sales rates need %.0fh of deep scans at most 8h apart' % MIN_COVER_H)
    print('\nBiggest price moves (now vs. ~24h before, at least 12h):')
    moves = sorted([r for r in rows if min(r[2]['qty'] or 0, r[3]['qty'] or 0) >= 3], key=lambda r: -abs(r[1]))[:args.top]
    table([[m.name(k)[:30], when(o['t']), money(o['min']), money(l['min']), '%+.0f%%' % (c * 100), o['qty'], l['qty'],
            '%.0f' % pd if pd is not None else '?']
           for k, c, l, o, pd, t in moves], ['item', 'before at', 'before', 'now', 'change', 'qty before', 'qty now', 'sold/day'])


def parse_invoice(f):
    """stamp,char,type,item,player,qty,bid,buyout,deposit,cut. On Forever "bid" is the money of the sale
    (the total) and "buyout" holds the quantity for commodity sales, so the total is bid."""
    def num(i):
        return (b36(f[i]) or 0) if len(f) > i and f[i] else 0
    qty = num(5) or 1
    total = num(6) or num(7)
    cut = num(9)
    return {'t': stamp_to_epoch(f[0]), 'char': f[1] if len(f) > 1 else '', 'type': f[2] if len(f) > 2 else '',
            'name': fix_text(f[3]) if len(f) > 3 else '', 'qty': qty, 'total': total, 'cut': cut, 'net': total - cut}


def split_count(name):
    """'Feathered Arrow (200)' -> ('Feathered Arrow', 200); 'Insignia Cap' -> ('Insignia Cap', None)"""
    match = re.match(r'^(.*?) \((\d+)\)$', name or '')
    return (match.group(1), int(match.group(2))) if match else (name or '', None)


def weighted_median(pairs):
    """[(value, weight), ...] sorted by value -> weighted median or None"""
    total = sum(w for _, w in pairs)
    if not total:
        return None
    acc = 0
    for value, w in pairs:
        acc += w
        if acc >= total / 2:
            return value
    return pairs[-1][0]


def match_sales(m, days):
    """Your posts matched FIFO per item with what happened to them: sale invoices and sold auctions,
    cancelled auctions / mails, expired mails. Returns (posts, unmatched invoices, all invoices)."""
    since = m.now - days * 86400
    posts = []
    for f in (p.split(',') for p in as_list(m.r.get('posts'))):
        if len(f) < 7:
            continue
        t = stamp_to_epoch(f[0])
        if t < since:
            continue
        posts.append({'t': t, 'char': f[1], 'key': f[2], 'qty': b36(f[3]) or 1, 'unit': b36(f[4]) or 0,
                      'hours': POST_HOURS.get(f[5], 24), 'kind': f[6], 'sold': 0, 'exp': 0, 'can': 0,
                      'waits': [], 'net': 0.0})
    by_key = {}
    for p in posts:
        by_key.setdefault(p['key'], []).append(p)
    names = {k: m.name(k).lower() for k in by_key}

    def key_for(name):
        low = (name or '').lower()
        best = None
        for k, n in names.items():
            if low == n:
                return k
            if low.startswith(n + ' ') and (best is None or len(n) > len(names[best])):
                best = k  # random suffix gear: "Sentinel Gloves of the Falcon"
        return best

    def allocate(key, qty, t, field, net=None, fits=None):
        for p in by_key.get(key, []):
            if qty <= 0:
                break
            if p['t'] > t + 600 or post_rest(p) <= 0 or (fits and not fits(p)):
                continue
            take = min(post_rest(p), qty)
            p[field] += take
            if field == 'sold':
                p['waits'].append((max(0.0, (t - p['t']) / 3600), take))
                p['net'] += net * take if net is not None else take * p['unit'] * (1 - AH_CUT)
            qty -= take
        return qty

    invoices = [parse_invoice(i.split(',')) for i in as_list(m.r.get('invoices'))]
    invoices = [i for i in invoices if i['t'] >= since - 3600]
    seller = sorted([i for i in invoices if i['type'] == 'seller'], key=lambda i: i['t'])
    unmatched, invoiced = {}, {}
    for inv in seller:
        key = key_for(inv['name'])
        left = allocate(key, inv['qty'], inv['t'], 'sold', inv['net'] / inv['qty']) if key else inv['qty']
        if key:
            invoiced[key] = invoiced.get(key, 0) + inv['qty']
        if left > 0:
            u = unmatched.setdefault(inv['name'], [0, 0])
            u[0] += left
            u[1] += inv['net'] * left / inv['qty']

    events = [f for f in (e.split(',') for e in as_list(m.r.get('events')))
              if len(f) >= 3 and stamp_to_epoch(f[0]) >= since]
    events.sort(key=lambda f: stamp_to_epoch(f[0]))
    # sold auctions seen at the AH whose mail was not read yet (beyond what the invoices cover), without those that came
    # back: gone early, and no sale mail came (FRV-1157)
    came_back = ListingsBook(m.r, minutes_of(m.saved_at), since=minutes_of(since)).came_back
    seen_sold = {}
    for f in events:
        if f[2] in ('osold', 'opart') and len(f) >= 5:
            q, e = b36(f[4]) or 1, came_back.get(f[6]) if f[2] == 'osold' and len(f) > 6 and f[8:9] != ['s'] else None
            if e:
                q = q - e['back'] if b36(f[0]) == e['t'] else 0
            if q > 0:
                seen_sold.setdefault(f[3], []).append((stamp_to_epoch(f[0]), q))
    for key, sales in seen_sold.items():
        extra = sum(q for _, q in sales) - invoiced.get(key, 0)
        for t, q in sales:
            if extra <= 0:
                break
            take = min(q, extra)
            allocate(key, take, t, 'sold')
            extra -= take
    # cancelled: your auctions first, cancel mails only beyond those
    cancelled = {}
    for f in events:
        if f[2] == 'ocancel' and len(f) >= 5:
            q = b36(f[4]) or 1
            cancelled[f[3]] = cancelled.get(f[3], 0) + q
            allocate(f[3], q, stamp_to_epoch(f[0]), 'can')
    for e in came_back.values():
        cancelled[e['key']] = cancelled.get(e['key'], 0) + e['back']
        allocate(e['key'], e['back'], epoch_of(e['t']), 'can')
    for f in events:
        if f[2] not in ('mexpired', 'mcancelled') or len(f) < 4:
            continue
        name, count = split_count(fix_text(f[3]))
        key = key_for(name)
        if not key:
            continue
        t = stamp_to_epoch(f[0])
        if f[2] == 'mcancelled':
            if cancelled.get(key, 0) > 0:  # the same cancel, seen at the AH already
                cancelled[key] -= count or 1
            else:
                allocate(key, count or 1, t, 'can')
            continue

        def ran_out(p, t=t):  # an expired auction ran its full time before the mail
            return p['t'] + p['hours'] * 3600 <= t + 2 * 3600
        if count is None:
            first = next((p for p in by_key.get(key, []) if post_rest(p) > 0 and ran_out(p)), None)
            count = 1 if not first or first['kind'] == 'i' else post_rest(first)
        allocate(key, count, t, 'exp', fits=ran_out)
    return posts, unmatched, invoices


def post_rest(p):
    return p['qty'] - p['sold'] - p['exp'] - p['can']


def cmd_sales(m, args):
    posts, unmatched, invoices = match_sales(m, args.days)
    by_key = {}
    for p in posts:
        by_key.setdefault(p['key'], []).append(p)
    print('Your sales in the last %d days (posts matched with mails and your auctions):' % args.days)
    rows = []
    for key, plist in sorted(by_key.items(), key=lambda kv: -sum(p['qty'] for p in kv[1])):
        posted = sum(p['qty'] for p in plist)
        sold = sum(p['sold'] for p in plist)
        exp = sum(p['exp'] for p in plist)
        can = sum(p['can'] for p in plist)
        listed = sum(post_rest(p) for p in plist if m.now < p['t'] + p['hours'] * 3600)
        unknown = posted - sold - exp - can - listed
        net = sum(p['net'] for p in plist)
        wait = weighted_median(sorted(w for p in plist for w in p['waits']))
        ended = sold + exp + can + unknown
        rows.append([m.name(key)[:28], posted, sold, exp, can, listed, unknown,
                     '%.0f%%' % (100 * sold / ended) if ended else '',
                     money(net / sold) if sold else '', money(net) if sold else '', '%.1fh' % wait if wait is not None else ''])
    table(rows, ['item', 'posted', 'sold', 'expired', 'cancel', 'listed', 'unknown', 'sold%', 'net/unit', 'net', 'sold after'])
    print('  unknown = ended while you were away and its mail was not read yet (sold or expired)')
    if unmatched:
        print('\nSold, but the post was not logged (posted before the AddOn or by another character):')
        for name, (q, net) in sorted(unmatched.items(), key=lambda kv: -kv[1][1]):
            print('  %-28s x%-4d net %s' % (name[:28], q, money(net)))

    print('\nYour posts (latest %d):' % args.rows)
    rows = []
    for p in posts[-args.rows:]:
        open_now = m.now < p['t'] + p['hours'] * 3600
        state = ['%d %s' % (p[f], label) for f, label in (('sold', 'sold'), ('exp', 'expired'), ('can', 'cancelled')) if p[f]]
        if post_rest(p):
            state.append('%d %s' % (post_rest(p), 'listed' if open_now else 'unknown'))
        wait = weighted_median(sorted(p['waits']))
        rows.append([when(p['t']), m.name(p['key'])[:28], p['qty'], money(p['unit']), '%dh' % p['hours'],
                     ', '.join(state), '%.1fh' % wait if wait is not None else ''])
    table(rows, ['posted', 'item', 'qty', 'unit', 'time', 'result', 'sold after'])

    seller = [i for i in invoices if i['type'] == 'seller']
    if seller:
        print('\nSale invoices (mail, time = when the mail was sent):')
        for i in sorted(seller, key=lambda i: i['t'])[-args.rows:]:
            print('  %s  %-28s x%-4s %s  (net %s)' % (when(i['t']), i['name'][:28], i['qty'], money(i['total']), money(i['net'])))
        print('  net total: %s' % money(sum(i['net'] for i in seller)))
    bought = [i for i in invoices if i['type'] == 'buyer']
    if bought:
        print('\nYour purchases (mail):')
        agg = {}
        for i in bought:
            a = agg.setdefault(i['name'], [0, 0])
            a[0] += i['qty']
            a[1] += i['total']
        for name, (q, total) in sorted(agg.items(), key=lambda kv: -kv[1][1]):
            print('  %-28s x%-5d %s  (%s each)' % (name[:28], q, money(total), money(total / q)))


def load_reagent_dbs(sv_dir, prof):
    out = []
    for path in glob.glob(os.path.join(sv_dir, 'ForeverArtisan_%s.lua' % (prof or '*'))):
        name = os.path.basename(path)[len('ForeverArtisan_'):-4]
        if name in ('Core', 'Contacts', 'Camping'):
            pass
        try:
            sv = load_saved_variables(path)
        except Exception:
            continue
        for gname, db in sv.items():
            if not isinstance(db, dict) or 'chars' not in db:
                continue
            for char, data in (db.get('chars') or {}).items():
                recipes = (data or {}).get('recipes') or {}
                out.append((name, char, data.get('skill'), recipes))
    return out


def cmd_craft(m, args):
    dbs = load_reagent_dbs(m.sv_dir, args.prof)
    if not dbs:
        sys.exit('No ForeverArtisan profession data found.')
    vendor_buy = {}
    m.auctionator()
    for k, v in getattr(m, 'vendor', {}).items():
        vendor_buy[str(k)] = v
    rows = []
    for prof, char, skill, recipes in dbs:
        for rname, r in recipes.items():
            if not isinstance(r, dict) or (not r.get('learned') and not args.all):
                continue
            product = str(r.get('itemId') or '')
            pv = m.current(product)
            if not pv['min']:
                hist = m.auctionator().get(product)
                if not hist or not hist.get('m'):
                    continue
                pv = {'min': hist['m'], 'qty': '(auc)'}
            cost, missing = 0, []
            for reagent in as_list(r.get('reagents')):
                rid = str(reagent.get('id'))
                n = reagent.get('n') or 1
                price = vendor_buy.get(rid)
                if price is None:
                    price = m.current(rid)['min']
                if price is None:
                    hist = m.auctionator().get(rid)
                    price = hist.get('m') if hist else None
                if price is None:
                    missing.append(fix_text(reagent.get('name') or rid))
                    continue
                cost += price * n
            if missing:
                continue
            makes = r.get('makes') or 1
            revenue = pv['min'] * makes * (1 - AH_CUT)
            dem = m.demand(product, hours=72)
            per_day = (dem['mid'] or 0) * 24
            rows.append([fix_text(rname)[:32], prof[:4], money(cost), money(pv['min']), money(revenue - cost),
                         '%.0f' % per_day if dem['mid'] is not None else '?', pv['qty'], r.get('grayAt') or '',
                         revenue - cost])
    rows.sort(key=lambda r: -r[-1])
    print('Crafting margins (product min price, 5% cut, reagents at vendor or AH min):')
    table([r[:-1] for r in rows[:args.top]], ['recipe', 'prof', 'cost', 'sells', 'profit', 'sold/day', 'listed', 'gray'])

# --------------------------------------------------------------------------- flips


# --------------------------------------------------------------------------- flips (FRV-139)
# `flips`: the Flip rule of FRV-135 and FRV-279 (trade/calc/FlipRule.lua FM.FlipRule; measured in FRV-137 and FRV-274, the
# Confluence page "ForeverFreeMarket Flip: the strategies and the rule (Underpriced, Buy-out, Dip), with the backtest":
# https://envelopment.atlassian.net/wiki/spaces/~712020b06cd5a60c92413493fad43098103a66/pages/24641538) measured again
# on the days the saved variables hold. Older copies (--older) add the deep records and rollups they still had and the
# full ladder of their last scan: all three strategies are backtested on those full ladders (each copy's last.fp), one
# flip per item per 8h as FRV-274 counted (FRV-281); the Dip also on the hourly records (their ladders estimated from
# the record stats, as FRV-137 did: more rows, no depth). flip_rule and flip_outcome are
# FM.FlipRule and FM.FlipOutcome rule for rule: tests/tools/test_flip_rule.py holds them to tests/fixtures/
# flip_cases.txt, which tests/foreverfreemarket/flips_test.lua holds the Lua to. The Dip of an item over 5g has two more
# gates since 1.92 (FRV-310, FRV-311, measured in FRV-308), and a commodity has a shallow Dip (FRV-319; after a slide
# too and with a lot up to 10g since 1.136, FRV-376, measured in FRV-357): the guards table (GUARDS) measures the Dip
# with and without each, the shallow Dip's bounds until 1.135 too, by both halves of the days and a bootstrap over the
# items.
# An item with 3 to under 10 buyers a day (a thin market, FRV-336, measured in FRV-313) gets the Buy-out of units up to
# 40% of usual and 5g in all: its rows are reported apart, and THIN_VARIANTS measures each of its constants. From 7
# buyers a day it gets a Dip where that gives none (FRV-1288), one of the items' Dips below.
# The backtest runs on covered hours (FRV-355, measured in FRV-342): a listing's clock runs only inside record
# intervals of at most CLEAN_GAP_MIN, as a record after a night without scans shows about no sale (scan/Diff.lua);
# the count by the clock stays beside it as the lower bound.
# An Underpriced flip and a Buy-out are listed at the price rule's price with its Confidence (FRV-1025, FM.FlipLister:
# FlipSeries.lister, confidence_prices), as Picks and Selling list them; the strict count puts the units of others that
# stay under that price in front of the listing. Until 1.261 they were listed at the rule's own price (LIST_OWN) and
# counted at a fixed share sold in 8h.

# FM.UsualPrice and FM.FlipSignals' u7d (trade/calc/): the 7 days before the day, a price on 3 of them at least (8
# days until 1.139, FRV-487). The flip port, usual_price and the waits report read the same window
USUAL_DAYS, USUAL_MIN_DAYS = 7, 3
# The newest of them, whose scans are all in the 72 hours of records until the day ends: each counts at the median of its
# scans, an older one at the average of all its scans, folded or not (trade/calc/Usual.lua FoldDay, FRV-886; west of UTC the
# game averages the day before yesterday too, as its rollup takes the evening scans of the day before)
RECORD_DAYS = 2

FLIP = {'MARGIN': 0.20, 'CAP': 1.10, 'WALL_MIN': 0.85, 'WALL_UNITS': 3, 'WALL_SHARE': 0.10, 'DIP': 0.75,
        'DEAR': 50000, 'DIP_DEAR': 0.70, 'SLIDE': 0.95,   # FRV-310, FRV-311: the Dip of an item over 5g
        'TARGET': 0.95, 'FLOOD': 1.5, 'STOCK_DAYS': 2,
        # FRV-1285 (measured in FRV-377): the swing gate is an item's alone. None = a commodity's Dip and Buy-out at any
        # swing that is known (0.60 until 1.264)
        'SWING': {False: 0.60, True: None},
        # FRV-1286 (measured in FRV-377): an item's Buy-out has a gate of its own, its Dip keeps SWING; 0.60 until 1.267
        'BUYOUT_SWING': 0.80,
        'MIN_BUYERS': {False: 10, True: 50},   # FRV-1287: a commodity 100 until 1.264
        'BATCH': {False: 0.5, True: 0.06},
        # FRV-1025: under this Confidence a flip listed now is none. LIST_OWN is the port's alone: True measures the list
        # price until 1.261, the rule's own, with its Confidence
        'LEAST': 0.15, 'LIST_OWN': False,
        'MISS': 0.85, 'MIN_USUAL': 20, 'MIN_PROFIT': 100, 'DEPOSIT_SHARE': 0.07,
        'BUYOUT': 2, 'HALF': 0.5, 'DEPTH_NEAR': 8, 'DEPTH_MAX': 24,   # FRV-279: the Buy-out, the Dip's depth
        # FRV-853 (measured in FRV-832): a commodity's clean Dip (no slide before it, at most DEPTH_NEAR hours of buyers
        # left under the target) buys two batches, the second counted at SECOND x the first's yield
        'DIP_BATCHES': 2, 'SECOND': 0.96,
        'DEAR_COMMODITY': 10000,   # FRV-852: a commodity over 1g has the cells WAIT[True]['dear'] where they promise less
        # FRV-341: a Dip's listing once the price is back: a unit brings yield x the target after the cut, less deposits
        # x its 8h deposit (measured in FRV-357 by the fixed count, FRV-375: an item 0.94 and 0.9, a commodity's deep
        # Dip 0.98 and 0.4, its shallow Dip its own 1.00 and 0.3; the tables below print a strategy's Expected and its
        # strict count over the same gold, so a market that no longer fits them shows)
        'BACK': {False: {'yield': 0.94, 'deposits': 0.9}, True: {'yield': 0.98, 'deposits': 0.4},
                 'shallow': {'yield': 1.00, 'deposits': 0.3}},
        'WAIT': {False: {'near': {'p8': 0.70, 'p24': 0.85, 'p48': 0.95, 'hours': 4},
                         'far': {'p8': 0.40, 'p24': 0.85, 'p48': 0.95, 'hours': 10}},
                 # FRV-852 (measured in FRV-832 on 1,055 Dips, 112 full ladders): a commodity's by the hours of buyers
                 # under the target (upTo, inclusive), without and after a slide; dear: its usual price over 1g (56 Dips)
                 True: {'steady': [{'upTo': 2, 'p8': 0.84, 'p24': 0.94, 'p48': 0.97, 'hours': 2},
                                   {'upTo': 4, 'p8': 0.72, 'p24': 0.91, 'p48': 0.97, 'hours': 4},
                                   {'upTo': 6, 'p8': 0.62, 'p24': 0.88, 'p48': 0.97, 'hours': 5},
                                   {'upTo': 8, 'p8': 0.48, 'p24': 0.73, 'p48': 0.89, 'hours': 9},
                                   {'upTo': 12, 'p8': 0.44, 'p24': 0.70, 'p48': 0.81, 'hours': 11},
                                   {'upTo': 16, 'p8': 0.26, 'p24': 0.63, 'p48': 0.81, 'hours': 13},
                                   {'upTo': 24, 'p8': 0.17, 'p24': 0.50, 'p48': 0.69, 'hours': 24}],
                        'slid': [{'upTo': 2, 'p8': 0.68, 'p24': 0.88, 'p48': 0.92, 'hours': 4},
                                 {'upTo': 4, 'p8': 0.45, 'p24': 0.75, 'p48': 0.91, 'hours': 10},
                                 {'upTo': 6, 'p8': 0.40, 'p24': 0.75, 'p48': 0.85, 'hours': 10},
                                 {'upTo': 8, 'p8': 0.31, 'p24': 0.60, 'p48': 0.78, 'hours': 15},
                                 {'upTo': 12, 'p8': 0.30, 'p24': 0.55, 'p48': 0.78, 'hours': 20},
                                 {'upTo': 16, 'p8': 0.20, 'p24': 0.54, 'p48': 0.72, 'hours': 24},
                                 {'upTo': 24, 'p8': 0.12, 'p24': 0.45, 'p48': 0.63, 'hours': 27}],
                        'dear': {'steady': {'p8': 0.48, 'p24': 0.62, 'p48': 0.81, 'hours': 11},
                                 'slid': {'p8': 0.20, 'p24': 0.34, 'p48': 0.57, 'hours': 41}}}},
        'MIN_RECORDS': 24,
        # FRV-319: a commodity's shallow Dip: the robust price over DIP and at most SHALLOW x usual, units up to
        # SHALLOW_BUY x usual (0.82 until 1.264, FRV-1284), one batch of them SHALLOW_COST at most (None in a variant: any
        # gold; 5g until 1.135).
        # SHALLOW_SLIDE is the port's alone: None = after a slide too (FRV-376, measured in FRV-357); a number measures
        # the guard the shallow Dip had until 1.135 (the 24h median known and at that x usual or more, 0.95)
        'SHALLOW': 0.87, 'SHALLOW_BUY': 0.84, 'SHALLOW_COST': 100000, 'SHALLOW_SLIDE': None,
        # FRV-336 (measured in FRV-313): a thin market, an item with THIN_BUYERS to under MIN_BUYERS buyers a day, gets
        # the Buy-out of units at most THIN_TOP x usual, THIN_GOLD in all (None in a variant: any gold), never an
        # Underpriced flip, and from DIP_BUYERS buyers on, where that gives none, the Dip of an item with 10 (FRV-1288,
        # measured in FRV-377; no Dip until 1.267).
        # THIN_SWING is the port's alone: None = that Buy-out at any swing, also one not known (FRV-1286); a number measures
        # it under a gate (0.60 until 1.267)
        'THIN_BUYERS': 3, 'THIN_TOP': 0.40, 'THIN_GOLD': 50000, 'THIN_SWING': None, 'DIP_BUYERS': 7}
FLIP_MARGIN_BUY = FLIP['TARGET'] * (1 - AH_CUT) / (1 + FLIP['MARGIN'])   # the Dip's dearest unit x usual by the margin
FLIP_NAME = {'under': 'Underpriced', 'buyout': 'Buy-out', 'dip': 'Dip'}
FLIP_BURST_SHARE, FLIP_BURST_KEEP, FLIP_OLD_RECORD = 0.3, 0.15, 0.3   # FM.Buyers (Picks' Demand)
# the strict count: three listings of 8 hours (covered hours since FRV-355: FlipSeries.listing), what is left then at
# half its price
FLIP_ROUNDS, FLIP_HAIRCUT = 3, 0.5
FLIP_HOLD, FLIP_WAIT_MAX = 8, 48   # one flip per item per 8h after its listing (FRV-274); a Dip waits 48h at most
FLIP_DEPTH_OFF = 48   # the depth table measures what DEPTH_MAX refuses with the gate at 48h (FRV-281)
# trade/Cost.lua FM.Deposit (FRV-242): a commodity post made before FLOOR_UNTIL paid at least 1s, one since at least 1c
FLIP_FLOOR_UNTIL, FLIP_DEPOSIT_FLOOR, FLIP_DEPOSIT_LEAST = 1794978660, 100, 1


def _round(x):
    return int(math.floor(x + 0.5))


def flip_slid(st, U, c=FLIP):
    """FM.FlipSlid (FRV-852): whether a commodity's Dip comes after a slide: the 24h median before the newest record under
    SLIDE x usual, or not known"""
    return st.get('med24') is None or st['med24'] < c['SLIDE'] * U


def flip_wait(commodity, depth, buyers, slid=None, U=0, c=FLIP):
    """FM.FlipWait (FRV-831): the wait's cell by the units of others under a Dip's target (a commodity's also by slid,
    flip_slid's answer, None as after a slide, and by its usual price U, FRV-852), the hours (the cell's median, never
    under the depth; whole, rounded up) and the depth in hours of buyers"""
    cells = c['WAIT'][bool(commodity)]
    hours = depth / (buyers / 24.0) if buyers > 0 else 0
    if commodity:
        row = 'steady' if slid is False else 'slid'
        cell = next((band for band in cells[row] if hours <= band['upTo']), cells[row][-1])
        dear = cells['dear'][row]
        if U > c['DEAR_COMMODITY'] and dear['p48'] < cell['p48']:
            cell = dear
    else:
        cell = cells['near' if hours <= c['DEPTH_NEAR'] else 'far']
    return cell, int(math.ceil(max(cell['hours'], hours) - 1e-9)), hours


def flip_outcome(r, commodity, dep, units, cost, c=FLIP):
    """FM.FlipOutcome: expected, worst, chance, hours, the wait's cell (None for a flip listed now). One listed now
    (FRV-1025): the share of its units its Confidence says (r['chance'], at the list price r['sell']) earns the price after
    the cut less its cost, the rest loses its deposit. A Dip with its cell (r['wait']) and hours (r['hours'], else the
    cell's): its one listing once the price is back by BACK (FRV-341; a commodity's shallow Dip, r['shallow'], by its own
    pair, FRV-375), the second batch of a clean one (r['batches'] 2, FRV-853) at SECOND of that yield, every unit beyond
    them at HALF the list price less its deposit"""
    cut = 1 - AH_CUT
    z = r['sell']
    dep = c['DEPOSIT_SHARE'] * z if dep is None else dep
    if r['kind'] != 'dip':
        q = r['chance']
        return (q * (units * z * cut - cost) - (1 - q) * units * dep, units * (c['MISS'] * z * cut - dep) - cost, q, 0,
                None)
    half = c['HALF'] * z * cut - dep
    first = min(units, r.get('batch') or units)
    extra = units - first
    b = c['BACK']['shallow'] if commodity and r.get('shallow') else c['BACK'][bool(commodity)]
    second = min(extra, ((r.get('batches') or 1) - 1) * (r.get('batch') or 0))
    back = (first * (b['yield'] * z * cut - b['deposits'] * dep)
            + second * (c['SECOND'] * b['yield'] * z * cut - b['deposits'] * dep) + (extra - second) * half - cost)
    w = r['wait']
    miss = units * (c['MISS'] * r['rp'] * cut - dep) - cost
    return w['p48'] * back + (1 - w['p48']) * miss, miss, w['p48'], r.get('hours') or w['hours'], w


def _robust_now(ladder, listed):
    need, cum = max(2, 0.02 * listed), 0
    for u, q in ladder:
        cum += q
        if cum >= need:
            return u
    return ladder[-1][0]


def _take_cheapest(ladder, ymax, under, most, max_cost=None):
    """FlipRule.lua TakeCheapest: the cheapest units a Dip buys, up to ymax, `most` of them, for max_cost at most: units,
    cost and the dearest one's price"""
    units = cost = 0
    top = None
    for u, q in ladder:
        if u > ymax or units >= most or (under and u >= under):
            break
        take = min(q, most - units)
        if max_cost is not None:
            take = min(take, int(math.floor((max_cost - cost) / u)))
        if take < 1:
            break
        units, cost, top = units + take, cost + take * u, u
    return units, cost, top


def _dip_dearest(U, shallow, c=FLIP):
    """the dearest unit a Dip buys: with the margin at the target, a commodity's shallow Dip up to SHALLOW_BUY x usual"""
    return c['SHALLOW_BUY'] * U if shallow else c['TARGET'] * U * (1 - AH_CUT) / (1 + c['MARGIN'])


def flip_rule(ladder, st, lim=None, c=FLIP, strategies=('under', 'buyout', 'dip')):
    """FM.FlipRule: (row, why[, the market's Underpriced flip or Buy-out the limits left no buy of]). ladder = [(unit,
    units)] of others cheapest first, st = the signals (commodity, u72, u7d, buyers, listed72, swing, fresh, floor,
    under, med24, dep8 or deposit(units, price); list(units, cost of one, the listings that stay, the rule's own price, any)
    -> the list price, its Confidence, why there is none: FlipSeries.lister, or conf: the Confidence at the rule's own
    price), lim = {maxUnits, maxCost, any, held, one}. strategies: the hourly records have
    no full ladders, so the backtest runs only the Dip on them (FRV-137 did the same). An item with THIN_BUYERS to
    under MIN_BUYERS buyers a day (a thin market, FRV-336; not with any) gets the Buy-out, whose row has thin, and from
    DIP_BUYERS on an ordinary Dip (FRV-1288). A row's
    clear is the rule's own price (every unit of others under it is bought), sell the list price; ahead, the port's alone:
    the units of others that stay under the list price"""
    if not ladder:
        return None, 'nothing listed'
    if not st or st.get('u72') is None:
        return None, 'no usual price yet'
    lim = lim or {}
    anyl = lim.get('any')
    com = bool(st.get('commodity'))
    U = min(st['u72'], st['u7d']) if st.get('u7d') is not None else st['u72']
    if U < c['MIN_USUAL'] and not anyl:
        return None, 'usual price under 20c'
    buyers = st.get('buyers') or 0
    # a thin market (FRV-336): an item with THIN_BUYERS to under MIN_BUYERS buyers a day, the Buy-out, from DIP_BUYERS on
    # a Dip (FRV-1288)
    thin = not com and not anyl and c['THIN_BUYERS'] <= buyers < c['MIN_BUYERS'][False]
    thin_dip = thin and buyers >= c['DIP_BUYERS']
    if buyers < c['MIN_BUYERS'][com] and not anyl and not thin:
        return None, 'too few buyers'
    listed = sum(q for _, q in ladder)
    if listed > c['STOCK_DAYS'] * buyers and not anyl:
        return None, 'more than 2 days of stock listed'
    batch = max(1, int(math.floor(c['BATCH'][com] * buyers * 8 / 24)))
    cut = 1 - AH_CUT
    floor, under = st.get('floor') or 1, st.get('under')
    n = len(ladder)
    need = max(c['WALL_UNITS'], c['WALL_SHARE'] * listed)
    cap = int(math.floor(c['CAP'] * U))

    def dep_of(units, sell):
        return st['deposit'](units, sell) if st.get('deposit') else st.get('dep8')

    def finish(r):
        r.pop('value', None)
        r.update({'U': U, 'batch': batch, 'listed': listed})
        dep = dep_of(r['units'], r['sell'])
        r['dep'] = c['DEPOSIT_SHARE'] * r['sell'] if dep is None else dep
        expected, worst, chance, hours, w = flip_outcome(r, com, dep, r['units'], r['cost'], c)
        r.update({'expected': _round(expected), 'worst': _round(worst), 'chance': chance, 'hours': hours,
                  'score': _round(expected * 8 / (8 + hours)), 'promised': _round(r['promised'])})
        if w:
            r.update({'p8': w['p8'], 'p24': w['p24'], 'p48': w['p48']})
        return r

    def list_at(r, k, yours):
        """List of FM.FlipRule: the list price and Confidence of a flip of the k + 1 cheapest levels, its Expected
        (value); returns why it is none (yours: an amount you set is one at any chance, else as the market judges it)"""
        stay = ladder[k + 1:]
        r['sell'], r['chance'], none = r['clear'], st.get('conf'), None
        if st.get('list'):
            r['sell'], r['chance'], none = st['list'](r['units'], r['cost'] / r['units'], stay, r['clear'],
                                                      yours or c['LIST_OWN'])
        r['ahead'] = sum(q for u, q in stay if u < r['sell'])
        r['value'] = flip_outcome(r, com, dep_of(r['units'], r['sell']), r['units'], r['cost'], c)[0]
        if yours:
            return None
        if none == 'fair' or r['chance'] < c['LEAST']:
            return 'no fair chance to sell: %d%% in 8h' % math.floor(r['chance'] * 100)
        if none or r['value'] <= 0:
            return 'no profit left after the cut and deposits'
        return None

    def wall_above(k):
        acc = 0
        for j in range(k + 1, n):
            acc += ladder[j][1]
            if acc >= need:
                return ladder[j][0], acc
        return None, None

    def fits(units, cost):
        return ((lim.get('maxUnits') is None or units <= lim['maxUnits'])
                and (lim.get('maxCost') is None or cost <= lim['maxCost']))

    full = best = unlisted = None   # unlisted: why the flip it would be is none, its listing
    why = ('a thin market: a Buy-out or a Dip only, of a market at 75% of its usual price or under' if thin_dip
           else 'a thin market: a Buy-out only, of a market at 75% of its usual price or under' if thin
           else 'no cheap units under a wall')
    if 'under' in strategies and not thin:
        units = cost = 0
        for k in range(n - 1):
            if under and ladder[k][0] >= under:
                break
            units += ladder[k][1]
            cost += ladder[k][1] * ladder[k][0]
            wall, support = wall_above(k)
            if wall is None:
                break
            if wall < c['WALL_MIN'] * U:
                continue
            nxt = ladder[k + 1][0]
            clear = min(cap, nxt - 1)   # never above the cheapest listing that stays (FRV-172), never above the cap
            if clear < floor or ladder[k][0] > clear * cut / (1 + c['MARGIN']):
                continue
            cand = {'kind': 'under', 'units': units, 'cost': cost, 'top': ladder[k][0], 'clear': clear, 'next': nxt,
                    'nextQty': ladder[k + 1][1], 'wall': wall, 'support': support,
                    'promised': units * clear * cut - cost, 'k': k}
            if full is None or cand['promised'] > full['promised']:
                full = cand
            if fits(units, cost) and (best is None or cand['promised'] > best['promised']):
                best = cand
        if full and full['units'] > batch and not anyl:
            why, full, best = 'the cheap units are more than one listing sells', None, None
        elif full and full['promised'] < c['MIN_PROFIT']:
            why, full, best = 'profit under 1s', None, None
        if best and best['promised'] >= c['MIN_PROFIT']:
            unlisted = list_at(best, best.pop('k'), anyl)
            if not unlisted:
                return finish(best), None
            full = None   # (a Buy-out or a Dip may still take them)
        if full:
            why = 'the limits leave no buy that earns the margin under the listing that stays'
            # an amount you set is too small for them: where they are no flip of the market's either, a Buy-out or a Dip may
            # still take them (FRV-1347)
            if not anyl or full['units'] <= batch and not list_at(full, full['k'], False):
                return None, why, full
    why = unlisted or why
    if 'buyout' not in strategies and 'dip' not in strategies:
        return None, why
    # the Dip's gates (a Buy-out passes them too, with a swing of its own): the market itself is under the usual price
    rp = _robust_now(ladder, listed)

    def swings(most):
        """FM.FlipSwings: whether the price swings too much, most None = any swing that is known"""
        swing = st.get('swing')
        return swing is None or most is not None and swing >= most
    # a commodity's shallow dip (FRV-319): over the dip line and at most SHALLOW of usual
    shallow = rp > c['DIP'] * U
    if shallow and not (com and 'dip' in strategies and rp <= c['SHALLOW'] * U):
        return None, why
    no_buyout = False
    if not anyl:
        if not st.get('fresh'):
            return None, unlisted or 'under usual for over a day: a new price, not a dip'
        if listed >= c['FLOOD'] * (st.get('listed72') or listed):
            return None, unlisted or 'a flood: 1.5 times the usual units listed'
        # an item's Buy-out has a gate of its own, a thin market's none (FRV-1286). It refuses the Buy-out alone: a variant
        # may give the Dip the wider one (SWEEPS)
        gate = c['SWING'][True] if com else c['THIN_SWING'] if thin else c['BUYOUT_SWING']
        no_buyout = swings(gate) and not (thin and gate is None)
        if no_buyout and (thin and not thin_dip or swings(c['SWING'][com])):
            return None, unlisted or 'the price swings too much for a usual price'
        # a shallow Dip has no slide guard since 1.136 (FRV-376); SHALLOW_SLIDE measures the one it had
        if shallow and c['SHALLOW_SLIDE'] is not None:
            if st.get('med24') is None:
                return None, unlisted or 'a shallow dip: no price of the day before'
            if st['med24'] < c['SHALLOW_SLIDE'] * U:
                return None, unlisted or 'under usual for a day: a slide, not a dip'
    target = c['TARGET'] * U
    z = int(math.floor(target))
    if z < floor:
        return None, 'the target price is under the lowest price the AH allows'
    thin_why = 'a thin market: no Buy-out of its cheap units earns the margin and 1s'
    if 'buyout' in strategies and not shallow and not no_buyout:
        # Buy-out (FRV-279): every unit under the list price bought, listed now; none in a shallow dip. A thin market's
        # (FRV-336) takes a level only while its unit is at most THIN_TOP x usual and the whole buy THIN_GOLD at most
        most = c['BUYOUT'] * batch
        # (an amount you set lifts a thin market's two limits, but a Buy-out over them is not the market's own: its Dip is,
        # FRV-1347)
        few = anyl and not com and c['DIP_BUYERS'] <= buyers < c['MIN_BUYERS'][False]
        full = best = None
        units = cost = 0
        for k in range(n):
            if under and ladder[k][0] >= under:
                break
            if thin and ladder[k][0] > c['THIN_TOP'] * U:
                if k == 0:
                    thin_why = 'a thin market: no unit at 40% of the usual price or under'
                break
            units += ladder[k][1]
            cost += ladder[k][1] * ladder[k][0]
            if units > most and not anyl:
                if thin and k == 0:
                    thin_why = 'a thin market: more cheap units than two listings sell'
                break
            if thin and c['THIN_GOLD'] is not None and cost > c['THIN_GOLD']:
                if k == 0:
                    thin_why = 'a thin market: a buy over 5g'
                break
            nxt = ladder[k + 1][0] if k + 1 < n else None
            wall, support = wall_above(k)
            if nxt is None:
                clear = z                                  # nothing of others stays: the Dip's target
            elif wall is not None and wall >= c['WALL_MIN'] * U:
                clear = min(cap, nxt - 1)                  # a wall of the real market stays above
            else:
                clear = min(z, nxt - 1)                    # thin or low listings stay: under them, at most the target
            if clear < floor or ladder[k][0] > clear * cut / (1 + c['MARGIN']):
                continue
            cand = {'kind': 'buyout', 'units': units, 'cost': cost, 'top': ladder[k][0], 'clear': clear, 'next': nxt,
                    'nextQty': ladder[k + 1][1] if nxt is not None else 0, 'wall': wall, 'support': support,
                    'promised': units * clear * cut - cost, 'rp': rp, 'thin': thin or None}
            if cand['promised'] < c['MIN_PROFIT']:
                continue
            # (one over two listings or without a fair chance, which only an amount you set reaches, is not the market's own)
            own = units <= most and not (anyl and list_at(cand, k, False))
            if few and (ladder[k][0] > c['THIN_TOP'] * U or c['THIN_GOLD'] is not None and cost > c['THIN_GOLD']):
                own = False
            no = list_at(cand, k, anyl)
            if no:
                unlisted = unlisted or no
                continue
            if own and (full is None or cand['value'] > full['value']):
                full = cand
            if fits(units, cost) and (best is None or cand['value'] > best['value']):
                best = cand
        if best:
            return finish(best), None
        if full:
            # the market has a Buy-out this pick's limits cannot pay for: no part of it and no wait behind the rest
            return None, 'the limits leave no buy-out of the units under the list price', full
    if thin and not thin_dip:
        return None, unlisted or thin_why   # under DIP_BUYERS buyers a day a thin market has no Dip (FRV-336, FRV-1288)
    if 'dip' not in strategies:
        return None, why
    if not anyl and swings(c['SWING'][com]):
        return None, unlisted or 'the price swings too much for a usual price'   # an item's Dip (FRV-1286)
    # a dear item's Dip (FRV-310, FRV-311): only a deeper dip, and none after a slide; the Buy-out above keeps the
    # general line, an amount you set passes
    if not com and U > c['DEAR'] and not anyl:
        if rp > c['DIP_DEAR'] * U:
            return None, 'an item over 5g: a Dip only at 70% of the usual price or under'
        if st.get('med24') is not None and st['med24'] < c['SLIDE'] * U:
            return None, 'under usual for a day: a slide, not a dip'
    # the Dip: one batch, a commodity's clean one two (FRV-853), behind at most DEPTH_MAX hours of buyers
    ymax = _dip_dearest(U, shallow, c)
    below = sum(q for u, q in ladder if u < z)   # the units of others under the target
    slid, batches, single = None, 1, None
    if com:
        slid = flip_slid(st, U, c)
        # the market's own two batches decide (what is held of them, lim['held'], and the rest), not the part a pick's
        # limits leave
        held = lim.get('held') or 0
        rest = 0 if slid else _take_cheapest(ladder, ymax, under, c['DIP_BATCHES'] * batch - held)[0]
        if not slid and held + rest > batch and buyers > 0 and (below - rest) / (buyers / 24.0) <= c['DEPTH_NEAR']:
            def expected(k):
                """what the first k of those batches are expected to earn, the units held at the cheapest price now"""
                n = min(k * batch, held + rest)
                paid = _take_cheapest(ladder, ymax, under, n - held)[1] + min(n, held) * ladder[0][0]
                return flip_outcome({'kind': 'dip', 'sell': z, 'rp': rp, 'batch': batch, 'batches': k, 'shallow': shallow,
                                     'wait': flip_wait(True, below + held - n, buyers, slid, U, c)[0]},
                                    True, dep_of(n, z), n, paid, c)[0]

            # one batch where the second adds nothing to Expected (FRV-1235), or where a pick asks for one (lim['one'])
            if not lim.get('one') and (anyl or expected(c['DIP_BATCHES']) > expected(1)):
                batches = c['DIP_BATCHES']
            else:
                single = lim.get('one') or 'expected'
    most = batches * batch
    if lim.get('maxUnits') is not None:
        most = lim['maxUnits'] if anyl else min(most, lim['maxUnits'])
    units, cost, top = _take_cheapest(ladder, ymax, under, most, lim.get('maxCost'))
    if units < 1:
        if ladder[0][0] <= ymax and not (under and ladder[0][0] >= under):
            return None, 'the limits leave no buy'
        return None, ('a shallow dip: no unit at 84% of the usual price or under' if shallow
                      else 'the dip is not deep enough for the margin')
    promised = units * z * cut - cost
    if promised < c['MIN_PROFIT']:
        return None, 'profit under 1s'
    if shallow and c['SHALLOW_COST'] is not None and not anyl:
        # the market's lot decides (one batch of those units, also where two are bought), not the part of it a pick's
        # limits leave
        lot = _take_cheapest(ladder, ymax, under, batch)[1]
        if lot > c['SHALLOW_COST']:
            # FM.FlipRule's text at the rule's 10g; a variant names its own gold
            return None, 'a shallow dip: a buy over %gg' % (c['SHALLOW_COST'] / 10000.0)
    depth = below - units
    cell, wait, hours = flip_wait(com, depth, buyers, slid, U, c)
    if hours > c['DEPTH_MAX'] and not anyl:
        return None, ('%d units of others under the target: about %dh of buyers (a Dip waits behind 24h at most)'
                      % (depth, int(math.floor(hours))))
    return finish({'kind': 'dip', 'units': units, 'cost': cost, 'top': top, 'clear': z, 'sell': z, 'promised': promised,
                   'rp': rp, 'depth': depth, 'depthHours': hours, 'wait': cell, 'hours': wait, 'shallow': shallow or None,
                   'batches': batches, 'slid': slid, 'single': single}), None


def flip_robust(rec):
    """FM.FlipRobust of a parsed deep record: a price one cheap unit cannot move"""
    m = rec.get('min')
    if not m:
        return None
    need = max(2, 0.02 * (rec.get('qty') or 0))
    if (rec.get('q5') or 0) >= need:
        rp = m
    elif (rec.get('q20') or 0) >= need:
        rp = 1.1 * m
    else:
        rp = 1.2 * m + 0.3 * max(0, (rec.get('median') or m) - 1.2 * m)
    if rec.get('minOther') and rp < rec['minOther']:
        rp = rec['minOther']
    return rp


@functools.lru_cache(maxsize=None)
def _days_of_quarter(quarter):
    """(the local day, its index) of a quarter hour since 1970: a local day starts on one in every time zone. Cached,
    because localtime looks at the system's time zone each time and the flip signals ask for the same hours often"""
    lt = time.localtime(quarter * 900)
    day = (lt.tm_year, lt.tm_mon, lt.tm_mday)
    return day, int(time.mktime(day + (12, 0, 0, 0, 0, -1)) // 86400)


def _local_day(t):
    return _days_of_quarter(int(t // 900))[0]


def _day_index(t):
    """local days as FM's DayOf counts them (consecutive integers)"""
    return _days_of_quarter(int(t // 900))[1]


def _utc_day(t):
    """the day of a scan's rollup: UTC days since EPOCH"""
    return int((t - EPOCH) // 86400)


def _roll_day(day):
    """the local day a rollup counts on (trade/calc/Usual.lua RollupDay)"""
    return _day_index(EPOCH + day * 86400 + 43200)


def _others_min(rec):
    """FM.OthersMin of a parsed record: the cheapest price of others, None without one or when it cannot tell"""
    if rec.get('kind') == 'b':
        return None if rec.get('own') else rec.get('min')
    return rec.get('minOther') or (None if rec.get('ownMin') else rec.get('min')) or None


def whole_rolls(rolls, recs):
    """the daily rollups of one copy, each with the scans of its day that the same copy still has as records: folding takes
    a record out of them, so no scan counts twice (trade/calc/Usual.lua DayLows). A scan of the next local day (east of UTC, after
    midnight) joins the day only once it is folded, as in the game. rolls: [{'day', 'nMin', 'sumMin', and 'nOth',
    'sumOth' where others' prices were apart}], recs: Market.records; the rollups come with avgMin"""
    out = {roll['day']: dict(roll) for roll in rolls}
    for rec in recs if out else ():
        roll = out.get(_utc_day(rec['t'])) if rec.get('t') else None
        if roll is None or roll.get('sumMin') is None or _day_index(rec['t']) > _roll_day(roll['day']):
            continue
        n, p, others = rec.get('scans') or 1, rec.get('min'), _others_min(rec)
        if roll.get('nOth') is None:
            roll['nOth'], roll['sumOth'] = roll['nMin'], roll['sumMin']
        if p:
            roll['nMin'], roll['sumMin'] = roll['nMin'] + n, roll['sumMin'] + n * p
        if others:
            roll['nOth'], roll['sumOth'] = roll['nOth'] + n, (roll['sumOth'] or 0) + n * others
    for roll in out.values():
        roll['avgMin'] = roll['sumMin'] / roll['nMin'] if roll.get('nMin') and roll.get('sumMin') is not None else None
    return [out[day] for day in sorted(out)]


def _median(vals):
    return statistics.median(vals) if vals else None


SERIES_FIELDS = ('t', 'min', 'qty', 'n', 'q5', 'q20', 'median', 'own', 'gap', 'sold', 'new', 'newMin', 'ladder',
                 'newLadder', 'ownMin', 'minOther', 'soldLow', 'unchanged', 'scans')   # what FlipSeries reads of a record


class FlipSeries:
    """One item's deep records merged over the copies (oldest first), with what the signals and the sale simulator
    read: the robust price, the buyers of each interval (FM.Buyers), the units listed, the new listings"""

    def __init__(self, key, recs, rolls, commodity, deposit):
        self.key, self.commodity, self.deposit_of = key, commodity, deposit
        prev = None
        for rec in recs:
            if rec.get('unchanged') and prev is not None:
                for k in CARRIED:
                    if rec.get(k) is None:
                        rec[k] = prev.get(k)
            prev = rec
        self.recs = recs
        self.T = [r['t'] for r in recs]
        self.Q = [r.get('qty') or 0 for r in recs]
        self.GAP = [r.get('gap') for r in recs]
        self.S = [r.get('scans') or 1 for r in recs]  # the scans each record holds (FRV-436: merged records)
        self.RP = [flip_robust(r) for r in recs]
        B, prev_qty = [], None
        for i, r in enumerate(recs):
            units = 0.0
            g = self.GAP[i]
            if g and not r.get('unchanged'):
                sold = r.get('sold') or 0
                units = r.get('soldLow')
                if units is None:
                    units = sold * FLIP_OLD_RECORD
                # a merged record (scans > 1, FRV-436) holds its units capped scan by scan already
                if (r.get('scans') or 1) == 1 and prev_qty and sold > FLIP_BURST_SHARE * prev_qty \
                        and (r.get('new') or 0) >= 0.5 * sold:
                    units = min(units, FLIP_BURST_KEEP * prev_qty)
            B.append(units)
            prev_qty = self.Q[i]
        self.B = B
        self._high = None    # the highest robust price of the 72h up to each record (high)
        self._signals = {}   # i -> the signals of record i (they do not depend on the constants the sweeps change)
        self._follows = {}   # the backtest of a listing, the same for each sweep that makes the same row
        self._markets = {}   # i -> what the price rule reads of the item as of record i (market)
        self.rolls = {}
        for roll in rolls:
            n, s = roll.get('nOth'), roll.get('sumOth')
            if not n:
                n, s = roll.get('nMin'), roll.get('sumMin')
            if n and s is not None:
                self.rolls[_roll_day(roll['day'])] = s / n
        # each day's average cheapest of others: its rollup (whole_rolls), else that of its records
        own = {}
        for r in recs:
            p = _others_min(r)
            if p:
                e = own.setdefault(_utc_day(r['t']), [0, 0])
                e[0] += p * (r.get('scans') or 1)
                e[1] += r.get('scans') or 1
        self.averages = {_roll_day(day): s / n for day, (s, n) in own.items()}
        self.averages.update(self.rolls)

    def idx(self, t):
        return bisect.bisect_right(self.T, t) - 1

    def lo(self, i, hours):
        return bisect.bisect_right(self.T, self.T[i] - hours * 3600)

    def fwd(self, i, hours):
        t = self.T[i] + hours * 3600
        if t > self.T[-1]:
            return None
        return bisect.bisect_right(self.T, t) - 1

    def high(self, i):
        """the highest robust price of the 72 hours up to record i (0: none): the usual price of signals(i) is never
        over it, so a record whose cheapest unit is no dip even against it needs no signals"""
        if self._high is None:
            out, top = [], collections.deque()   # top: the records of the window that may be its highest, dearest first
            for k, t in enumerate(self.T):
                p = self.RP[k] or 0
                while top and (self.RP[top[-1]] or 0) <= p:
                    top.pop()
                top.append(k)
                while self.T[top[0]] <= t - 72 * 3600:
                    top.popleft()
                out.append(self.RP[top[0]] or 0)
            self._high = out
        return self._high[i]

    def signals(self, i, c=FLIP):
        """FM.FlipSignals as of record i: the signals FM.FlipRule reads (a copy: the caller adds floor); fresh with
        the dip line of the constants c"""
        st = self._signals.get(i)
        if st is None:
            st = self._signals[i] = self._signals_of(i)
        out = dict(st)
        U = st['_U']
        out['fresh'] = bool(U) and st['_max24'] is not None and st['_max24'] > c['DIP'] * U
        out['list'] = lambda *listing: self.lister(i, out, *listing)
        return out

    # ---- how a flip listed now is listed (FRV-1025)
    def market(self, i, st):
        """FM.ConfidenceMarket as of record i, of the records alone (no listings of yours, no mark of answers, no daily
        line; Picks' FM.FlipUsual where the item's days tell no usual price)"""
        if i not in self._markets:
            t, bought, answers, cover, before = self.T[i], 0.0, 0, 0.0, None
            since = EPOCH + (_utc_day(t) - _list_constants()['FLOW_DAYS']) * 86400
            for j in range(bisect.bisect_right(self.T, since) if not self.commodity else i + 1, i + 1):
                r, g = self.recs[j], self.GAP[j]
                if g and 0 < g <= CLEAN_GAP_MIN:
                    cover += g
                    if not r.get('unchanged'):
                        bought += r.get('soldLow') or 0
                        if before and r.get('new') and r.get('newMin') and r['newMin'] <= before['min']:
                            answers += 1
                if r.get('min'):
                    before = r
            known = cover >= CONF_COVER
            today = _day_index(t)
            days = [self.averages[d] for d in range(today - USUAL_DAYS, today) if d in self.averages]
            usual = _median(days) if self.commodity or len(days) >= USUAL_MIN_DAYS else None
            self._markets[i] = {'commodity': self.commodity, 'perDay': st['buyers'], 'usual': usual or st['_U'],
                                'bought': bought / cover * 1440 if known else None,
                                'answers': answers / cover * 1440 if known else None}
        return self._markets[i]

    def lister(self, i, st, units, cost, stay, own, anyl):
        """FM.FlipLister: (the list price, its Confidence, why there is none) of `units` that cost `cost` each beside the
        listings that stay, at record i: the price rule's price for 8h; with anyl where it has none, or for LIST_OWN: the
        flip rule's own price"""
        C, m = _list_constants(), self.market(i, st)
        eight = st['deposit'](units, own)
        eight = FLIP['DEPOSIT_SHARE'] * own if eight is None else eight
        if not anyl:
            line = confidence_prices(m, units, cost, stay, C, {2: eight / 4, 8: eight}, cost / (1 - AH_CUT), 8,
                                     st.get('floor') or 1)[8]
            return line.get('price') or line['i']['price'], line['chance'], line.get('why')
        return own, confidence_of(confidence_look(m, own, units, cost, stay), 8, C)[0], None

    def _weighted(self, values, a, b):
        """values[a:b] that are set, each as often as the scans its record holds (FRV-436: a merged record's state
        stands for each of its scans, as FM.FlipSignals counts them)"""
        return [v for v, s in zip(values[a:b], self.S[a:b]) if v for _ in range(s)]

    def _signals_of(self, i):
        a72, a24 = self.lo(i, 72), self.lo(i, 24)
        rp72 = self._weighted(self.RP, a72, i + 1)
        st = {'commodity': self.commodity, 'records': sum(self.S[a72:i + 1])}  # FM.FlipSignals counts scans
        st['u72'] = _median(rp72) if st['records'] >= FLIP['MIN_RECORDS'] and len(rp72) >= 4 else None
        qs = [q for q in self._weighted(self.Q, a72, i + 1) if q > 0]
        st['listed72'] = _median(qs)
        st['swing'] = None
        if len(rp72) >= 8:
            v = sorted(rp72)
            mid = statistics.median(v)
            st['swing'] = (v[int(0.9 * (len(v) - 1))] - v[int(0.1 * (len(v) - 1))]) / mid if mid else None
        today = _day_index(self.T[i])
        days, todays = {}, []
        # the records of the RECORD_DAYS local days before today (one day more for the hour a clock change adds)
        for j in range(bisect.bisect_left(self.T, self.T[i] - (RECORD_DAYS + 2) * 86400), i + 1):
            p = self.RP[j]
            if not p:
                continue
            d = _day_index(self.T[j])
            if d == today:
                todays.extend([p] * self.S[j])
            elif today - RECORD_DAYS <= d < today:
                days.setdefault(d, []).extend([p] * self.S[j])
        vals = []
        for d in range(today - USUAL_DAYS, today):
            v = statistics.median(days[d]) if d in days else self.averages.get(d)
            if v is not None:
                vals.append(v)
        st['u7d'] = statistics.median(vals) if len(vals) >= USUAL_MIN_DAYS else None
        st['today'] = _median(todays)
        st['_U'] = st['u72'] and (min(st['u72'], st['u7d']) if st['u7d'] is not None else st['u72'])
        rp24 = [p for p in self.RP[a24:i + 1] if p]
        st['_max24'] = max(rp24, default=None)
        # the slide guard of a dear item's Dip (FRV-310): the day before this record's newest scan, the dip itself
        st['med24'] = _median(self._weighted(self.RP, a24, i) + ([self.RP[i]] * (self.S[i] - 1) if self.RP[i] else []))
        bought = cover = 0.0
        for j in range(a72, i + 1):
            g = self.GAP[j]
            if g and 0 < g <= CLEAN_GAP_MIN:
                cover += g
                bought += self.B[j]
        st['buyers'] = bought / cover * 1440 if cover >= MIN_COVER_H * 60 else None
        t = self.T[i]   # a listing of this record's time: its deposit takes the floor of that time (FRV-272)
        st['deposit'] = lambda units, price: self.deposit_of(units, price, t)
        return st

    # ---- the sale simulator (FRV-137 sim.py): buyers take the cheapest units first
    def ladder(self, i):
        """the ladder of record i: the stored one of an item with full depth, else the estimate from its stats"""
        r = self.recs[i]
        m, qty = r.get('min'), self.Q[i]
        if not m or qty <= 0:
            return []
        lad = r.get('ladder')
        if lad:
            out = [(u, q) for u, q in lad]
            rest = qty - sum(q for _, q in out)
            if rest > 0:
                out.append((max(out[-1][0] + 1, r.get('median') or 0), rest))
            return out
        q5, q20, med = r.get('q5') or 0, r.get('q20') or 0, r.get('median') or m
        pts = [(m, max(1, q5 // 2)), (int(m * 1.05), max(0, q5 - q5 // 2)), (int(m * 1.2), max(0, q20 - q5))]
        rest = max(0, qty - q20)
        if rest:
            pts.append((max(int(m * 1.2) + 1, med), rest // 2))
            pts.append((max(int(m * 1.2) + 2, int(med * 1.3)), rest - rest // 2))
        return [p for p in pts if p[1] > 0]

    def undercut(self, i, z):
        """units newly listed under z in record i's interval (their spread from the cheapest new one when no ladder)"""
        r = self.recs[i]
        new = r.get('new') or 0
        if not new:
            return 0
        nl = r.get('newLadder')
        if nl:
            return sum(q for u, q in nl if u < z)
        nm = r.get('newMin')
        if not nm or nm >= z:
            return 0
        ratio = z / nm
        share = 0.5 * min(1.0, (ratio - 1) / 0.05) if ratio < 1.05 else min(1.0, 0.5 + 0.5 * (ratio - 1.05) / 0.35)
        return new * share

    # ---- the hours the records cover (FRV-355, measured in FRV-342): scan/Diff.lua counts a gone auction as sold only
    # when the record interval is shorter than the auction's time left band, so a record after an interval over
    # CLEAN_GAP_MIN (a night without scans) shows about no sale. Those hours have buyers nobody counted, not none: a
    # listing's clock runs only inside the clean intervals
    def clean(self, j):
        """record j closes a clean interval: a deep scan gap of at most CLEAN_GAP_MIN"""
        g = self.GAP[j]
        return bool(g) and 0 < g <= CLEAN_GAP_MIN

    def next_covered(self, t):
        """the first moment at or after t inside a clean record interval (None: none left)"""
        for j in range(self.idx(t) + 1, len(self.T)):
            if self.clean(j):
                return max(t, self.T[j] - self.GAP[j] * 60)
        return None

    def covered_hours(self, t0, most):
        """the hours inside clean record intervals after t0, counted up to `most`"""
        run, need = 0.0, most * 3600
        for j in range(self.idx(t0) + 1, len(self.T)):
            if self.clean(j):
                run += max(0.0, self.T[j] - max(self.T[j] - self.GAP[j] * 60, t0))
                if run >= need:
                    return most
        return run / 3600

    def uncovered(self, t0, hours):
        """of [t0, t0 + hours], cut at the last record: (the hours outside clean record intervals, the hours)"""
        end = min(t0 + hours * 3600, self.T[-1])
        if end <= t0:
            return 0.0, 0.0
        cov = 0.0
        for j in range(self.idx(t0) + 1, len(self.T)):
            if self.T[j] - CLEAN_GAP_MIN * 60 >= end:
                break   # no clean interval from here on reaches back into [t0, end]
            a = self.T[j] - (self.GAP[j] or 0) * 60
            if self.clean(j):
                cov += max(0.0, min(self.T[j], end) - max(a, t0))
        total = end - t0
        return max(0.0, total - cov) / 3600, total / 3600

    def simulate(self, t0, n, z, hours=8, covered=True, ahead=0.0):
        """n units listed at z at t0 for `hours`: the units sold (listing's first value)"""
        return self.listing(t0, n, z, hours, covered, ahead)[0]

    def listing(self, t0, n, z, hours=8, covered=True, ahead=0.0):
        """n units listed at z at t0 for `hours`, `ahead` units of others in front of them: (the units sold, the moment
        the listing ended, the hours it ran). covered (FRV-355): its clock runs only inside clean record intervals, so
        it ends after `hours` covered hours (a night without scans gives it no time and no buyers), or earlier when it
        sold out or the records end; else by the clock (the count until 1.100: no buyer at all in those hours)"""
        if not covered:
            return self._by_clock(t0, n, z, hours, ahead), t0 + hours * 3600, float(hours)
        if self.idx(t0) < 0:
            return 0.0, t0, 0.0
        need, run, left, t_end = hours * 3600.0, 0.0, float(n), t0
        for j in range(self.idx(t0) + 1, len(self.T)):
            if not self.clean(j):
                continue
            tj = self.T[j]
            a = tj - self.GAP[j] * 60
            lo = max(a, t0)
            if tj <= lo:
                continue
            use = min(tj - lo, need - run)
            frac = use / (tj - a)
            ahead += self.undercut(j, z) * frac
            b = self.B[j] * frac
            take = min(b, ahead)
            ahead -= take
            left -= min(b - take, left)
            run += use
            t_end = lo + use
            if left <= 1e-9 or run >= need - 1e-6:
                break
        return n - left, t_end, run / 3600

    def _by_clock(self, t0, n, z, hours=8, ahead=0.0):
        """the listing by the clock (the simulator until 1.100): the units sold"""
        i0 = self.idx(t0)
        if i0 < 0:
            return 0.0
        end, left = t0 + hours * 3600, float(n)
        for j in range(i0 + 1, len(self.T)):
            tj, gap = self.T[j], self.GAP[j]
            if not gap:
                if tj >= end:
                    break
                continue
            a = tj - gap * 60
            lo, hi = max(a, t0), min(tj, end)
            if hi <= lo:
                if a >= end:
                    break
                continue
            frac = (hi - lo) / (tj - a)
            ahead += self.undercut(j, z) * frac
            b = self.B[j] * frac
            take = min(b, ahead)
            ahead -= take
            left -= min(b - take, left)
            if left <= 1e-9 or tj >= end:
                break
        return n - left

    def follow(self, t1, n, z, cost, dep_unit, ahead=0.0):
        """what a listing of n units at z at t1 earned: the simulator's gold and the share it sold (one listing of 8
        covered hours, the rest at the robust price where it ended less 1c), the gold at 75% sold (your sell-through),
        the strict count on covered hours (strict(): None without FLIP_ROUNDS x 8 covered hours of records after t1)
        and, as g_clock, the strict count by the clock (the count until 1.100, with 24.5h of records after t1, else
        None: the lower bound, no buyer at all in the hours without records). ahead: the units of others listed under z
        then, which the buyers take before the first listing's (FRV-1025: a flip listed over a listing that stays)"""
        key = (t1, n, z, cost, dep_unit, ahead)
        if key not in self._follows:
            self._follows[key] = self._follow(t1, n, z, cost, dep_unit, ahead)
        return dict(self._follows[key])

    def _follow(self, t1, n, z, cost, dep_unit, ahead):
        sold, t8, ran = self.listing(t1, n, z, ahead=ahead)
        # the rest later at the robust price where the listing ended; at z when the records end before it did
        j8 = self.idx(t8) if ran >= 8 - 1e-6 else -1
        late = min(z, (self.RP[j8] or z) - 1) if j8 >= 0 else z

        def gold(sd):
            rest = n - sd
            return sd * z * (1 - AH_CUT) + rest * late * (1 - AH_CUT) - cost - dep_unit * rest
        return {'sold': sold, 'g_sim': gold(sold), 'g_f': gold(0.75 * n),
                'g_strict': self.strict(t1, n, z, cost, dep_unit, ahead=ahead),
                'g_clock': self._clock(t1, n, z, cost, dep_unit, ahead)}

    def strict(self, t1, n, z, cost, dep_unit, new=False, ahead=0.0):
        """the strict count on covered hours (FRV-355; FRV-342's strict_cov): FLIP_ROUNDS listings of 8 covered hours
        each, a relisting at the first covered moment after the one before ended, 1c under the robust price then (new:
        under the cheapest new listing since the listing before began), never above the price before; a failed unit's
        deposit lost each time; what is left at FLIP_HAIRCUT of its last price. None without FLIP_ROUNDS x 8 covered
        hours of records after t1 (whatever sold: a row near the records' end that sold out is left out with the rest)"""
        if self.covered_hours(t1, FLIP_ROUNDS * 8) < FLIP_ROUNDS * 8 - 1e-6:
            return None
        left, g, t, price, t_prev = float(n), -float(cost), t1, z, t1
        for k in range(FLIP_ROUNDS):
            start = self.next_covered(t) if k else t1
            if start is None:
                return None
            if k:
                if new:
                    low = self.new_low(t_prev, start, price)
                    if low < price:
                        price = max(1, low - 1)
                else:
                    j = self.idx(start)
                    rp = self.RP[j] if j >= 0 else None
                    if rp:
                        price = max(1, min(price, int(rp) - 1))
            sd, t_end, _ = self.listing(start, left, price, ahead=0.0 if k else ahead)
            g += sd * price * (1 - AH_CUT)
            left -= sd
            if left <= 1e-6:
                break
            g -= dep_unit * left * (price / z)
            t_prev, t = start, t_end
        if left > 1e-6:
            g += left * FLIP_HAIRCUT * price * (1 - AH_CUT)
        return g

    def _clock(self, t1, n, z, cost, dep_unit, ahead=0.0):
        """the strict count by the clock (the count until 1.100): three 8h listings at t1, t1 + 8h and t1 + 16h, the
        robust price then less 1c, never above z; None without 24.5h of records after t1"""
        if (self.T[-1] - t1) / 3600 < 24.5:
            return None
        left, strict, t, price = float(n), -cost, t1, z
        for k in range(FLIP_ROUNDS):
            if k:
                j = self.idx(t)
                rp = self.RP[j] if j >= 0 else None
                if rp:
                    price = max(1, min(price, int(rp) - 1))
            sd = self.simulate(t, left, price, covered=False, ahead=0.0 if k else ahead)
            strict += sd * price * (1 - AH_CUT)
            left -= sd
            if left <= 1e-6:
                break
            strict -= dep_unit * left * (price / z)
            t += 8 * 3600
        if left > 1e-6:
            strict += left * FLIP_HAIRCUT * price * (1 - AH_CUT)
        return strict

    def new_low(self, t_from, t_to, p):
        """the cheapest new listing of the intervals in (t_from, t_to] when it is under p, else p: what undercut a
        listing at p. The robust price of the real timeline still holds the units a flip bought"""
        for j in range(self.idx(t_from) + 1, len(self.T)):
            if self.T[j] > t_to:
                break
            r = self.recs[j]
            nm = r.get('newMin')
            if nm and (r.get('new') or 0) > 0 and nm < p:
                p = nm
        return p

    def strict_new(self, t1, n, z, cost, dep_unit, ahead=0.0):
        """the second strict count (FRV-274's follow_cf, FRV-281), on covered hours since FRV-355 (strict(new=True)):
        each relisting goes 1c under the cheapest new listing since the listing before began (never above z), not
        under the real timeline's robust price, in which the level a buy-out bought is still listed; None without
        FLIP_ROUNDS x 8 covered hours of records after t1"""
        key = ('new', t1, n, z, cost, dep_unit, ahead)
        if key not in self._follows:
            self._follows[key] = self.strict(t1, n, z, cost, dep_unit, new=True, ahead=ahead)
        return self._follows[key]


def _flip_deposit(dep, commodity):
    """the 8h deposit of one unit of a listing of `units` posted at t (epoch seconds; None: now), R.deposits as
    FM.Deposit reads it: a commodity listing pays at least 1s before FLOOR_UNTIL, at least 1c since (FRV-242,
    FRV-272; a rate under 1c a unit counts as FM.Deposit counts it, the cheapest commodities have one); None unknown"""
    d = dep and dep.get(2)
    if not d or not isinstance(d.get(1), (int, float)) or d.get(1) < 0:
        return lambda units, price, t=None: None
    rate, floor = d.get(1), d.get(2) or 0

    def per_unit(units, price, t=None):
        if units <= 0:
            return None
        if not commodity:
            return max(1, floor, rate)
        least = FLIP_DEPOSIT_FLOOR if t is not None and t < FLIP_FLOOR_UNTIL else FLIP_DEPOSIT_LEAST
        return max(least, floor, math.floor(rate * units + 1e-6)) / units
    return per_unit


def _flip_ladder_of(fps):
    """last.fp fingerprints -> [(unit, units)] of others, cheapest first (your own auctions left out)"""
    levels = {}
    for fp in str(fps).split(','):
        b = fp.split(':')
        if len(b) < 3 or b[0] == '@':
            continue
        count, buyout = b36(b[1]) or 1, b36(b[2]) or 0
        if count > 0:
            unit = int(buyout / count + 0.5)
            levels[unit] = levels.get(unit, 0) + count
    return sorted(levels.items())


def _flip_variants(m, feed_path):
    """the random suffix items the flip rule skips (FM.HasVariants): the mark items[key].v = 1 where the data has been
    repaired (r.variantsRepair, FRV-138: before it the mark was on 94% of all items), and the feed's list of items seen
    with two bonus lists (ForeverFreeMarket_DataFeed's Feed.lua); a commodity never counts (the caller checks)"""
    out = set()
    if m.r.get('variantsRepair'):
        out.update(k for k, it in m.items.items() if isinstance(it, dict) and it.get('v') == 1)
    if feed_path and os.path.exists(feed_path):
        with open(feed_path, encoding='latin-1') as fh:
            found = re.search(r'variants\s*=\s*"([^"]*)"', fh.read())
        if found:
            out.update(k for k in found.group(1).split(',') if k)
    return out


class FeedDump(Market):
    """The feed server's snapshot records (FRV-247): a dump of its table feed_snapshot, one JSON object per line and
    snapshot, oldest first ({"house", "t", "gap", "auctions", "items", "sold", "recs"}; services/forever-market-feed's
    README has the command), plain or gzip. `recs` is the records string the AddOn imports ("itemKey|deep record;..."),
    so records(key) reads an item's as the ones of a saved file. The feed knows no seller: no record marks your own
    auctions (fields 8, 20 and 21 are empty)"""

    def __init__(self, path):
        self.path, self.snapshots, self.first, self.last = path, 0, None, None
        house, recs = None, {}
        with open(path, 'rb') as fh:
            packed = fh.read(2) == b'\x1f\x8b'
        with (gzip.open if packed else open)(path, 'rt', encoding='utf-8') as fh:
            for number, line in enumerate(fh, 1):
                if not line.strip():
                    continue
                try:
                    row = json.loads(line)
                    t, row_house, text = int(row['t']), row['house'], row['recs']
                except (ValueError, KeyError, TypeError):
                    sys.exit('%s, line %d: no snapshot of the feed server' % (path, number))
                if house is not None and row_house != house:
                    sys.exit('%s, line %d: a second auction house (%s after %s)' % (path, number, row_house, house))
                if self.last is not None and t <= self.last:
                    sys.exit('%s, line %d: the snapshots are not in the order of their time' % (path, number))
                house, self.last = row_house, t
                self.first = t if self.first is None else self.first
                self.snapshots += 1
                for part in text.split(';'):
                    key, _, rec = part.partition('|')
                    if rec:
                        recs.setdefault(key, []).append(rec)
        if not self.snapshots:
            sys.exit('%s: no snapshot in it' % path)
        self.items = {}
        while recs:   # an item's lines joined one by one, so the strings are not held twice
            key, lines = recs.popitem()
            self.items[key] = {'d': ';'.join(lines)}


class _DumpRecord:
    """a record of the dump with the fields FlipSeries reads, as small as it gets: 30 days are about 5 million of them"""
    __slots__ = SERIES_FIELDS

    def __init__(self, rec):
        for name in SERIES_FIELDS:
            setattr(self, name, rec.get(name))

    def get(self, name, default=None):
        value = getattr(self, name, None)
        return default if value is None else value

    def __getitem__(self, name):
        return getattr(self, name)

    def __setitem__(self, name, value):
        setattr(self, name, value)


def _dump_fills(saved, dumped):
    """the dump's records of an item that the saved ones leave room for. A saved record always stays; a record of the
    dump joins them when its interval (its gap up to its time) overlaps no clean interval (up to CLEAN_GAP_MIN) of a
    saved one, so no buyer counts twice: the days before the first saved record, and the hours no scan of the saved
    files covered. A saved record after a longer gap counts no sale, so the dump's records inside that gap join it.
    Stamps and gaps are rounded to the minute apart from each other, so intervals may overlap by one"""
    if not saved:
        return list(dumped)
    taken = {r['t'] for r in saved}
    spans = []   # the saved records' clean intervals, joined, in the order of time
    for r in saved:
        g = r.get('gap')
        if not g or not 0 < g <= CLEAN_GAP_MIN:
            continue
        a, b = r['t'] - g * 60, r['t']
        while spans and a <= spans[-1][1] + 60:   # it may reach back over more than one
            before = spans.pop()
            a, b = min(a, before[0]), max(b, before[1])
        spans.append((a, b))
    starts = [a for a, _ in spans]
    out = []
    for r in dumped:
        t = r['t']
        if t in taken:
            continue
        a = t - (r.get('gap') or 0) * 60
        # the last span that starts over a minute before this record: of those the one that ends last
        k = bisect.bisect_left(starts, t - 60) - 1
        if k >= 0 and spans[k][1] > a + 60:
            continue
        out.append(r)
    return out


class _DumpUse:
    """which records of the series came from the dump and which from the saved files, by local day, and what the dump's
    missing sellers change (FRV-247): the robust price of the saved records with auctions of yours read without them.
    The buyers cannot be compared: where both have a snapshot, the saved record is the AddOn's import of the feed's"""

    def __init__(self):
        self.days = {}        # (year, month, day) -> [records of the dump, records of the saved files]
        self.own = self.moved = 0   # the saved records with auctions of yours, those whose robust price moved without

    def add(self, saved, added):
        for side, recs in enumerate((added, saved)):
            for r in recs:
                self.days.setdefault(_local_day(r['t']), [0, 0])[side] += 1
        for r in saved:
            if r.get('own'):
                self.own += 1
                a = flip_robust({k: r.get(k) for k in ('min', 'qty', 'q5', 'q20', 'median')})
                b = flip_robust(r)
                self.moved += 1 if a and b and abs(a - b) > 0.01 * b else 0

    def spans(self):
        """[(first day, last day, source, records of the dump, records of the saved files)]: days in a row with one
        source (up to 5% of the other's records) joined"""
        out = []
        for day in sorted(self.days):
            d, s = self.days[day]
            share = d / (d + s)
            source = 'the dump' if share >= 0.95 else 'the saved variables' if share <= 0.05 else 'both'
            if out and out[-1][2] == source:
                out[-1][1] = day
                out[-1][3] += d
                out[-1][4] += s
            else:
                out.append([day, day, source, d, s])
        return out


def _flip_data(m, older, variants=(), dump=None, use=None):
    """the series of every item over the copies, the moments with full ladders, the days covered; with the feed
    server's dump (FRV-247) the hours no saved record covers come from it (_dump_fills; use: what came from where)"""
    copies = [m] + list(older)   # newest first: a record or a rollup of a newer copy wins
    keys = set()
    for c in copies + ([dump] if dump else []):
        keys.update(c.items.keys())
    series, moments = {}, {}
    for c in copies:
        last = c.r.get('last') or {}
        t = last.get('t')
        if t and t not in moments:
            moments[t] = {'t': t, 'source': last.get('source'), 'fp': last.get('fp') or {}}
    deposits = m.r.get('deposits') or {}
    first = last_t = None
    for key in keys:
        by_t, rolls = {}, {}
        for c in reversed(copies):
            own, had = c.records(key), []
            for rec in own:
                if rec['kind'] == 'r' and rec['t']:
                    by_t[rec['t']] = rec
            item = c.items.get(str(key)) or {}
            for raw in (item.get('r') or '').split(';'):
                f = raw.split(',')
                if len(f) < 5 or not f[0][1:]:
                    continue
                day = b36(f[0][1:])
                roll = {'day': day, 'nMin': b36(f[2]) or 0, 'sumMin': b36(f[4])}
                if len(f) > 12 and f[10]:
                    roll.update({'nOth': b36(f[10]) or 0, 'sumOth': b36(f[12])})
                had.append(roll)
            rolls.update((roll['day'], roll) for roll in whole_rolls(had, own))
        recs = [by_t[t] for t in sorted(by_t)]
        dumped = [_DumpRecord(r) for r in dump.records(key) if r['t']] if dump else []
        if not recs and not dumped:
            continue
        commodity = any((r.get('qty') or 0) > (r.get('n') or 0) for r in recs + dumped)
        if str(key) in variants and not commodity:
            continue
        if dumped:
            added = _dump_fills(recs, dumped)
            if use is not None:
                use.add(recs, added)
            recs = sorted(recs + added, key=lambda r: r['t'])
        s = FlipSeries(key, recs, [rolls[d] for d in sorted(rolls)], commodity,
                       _flip_deposit(deposits.get(str(key)), commodity))
        series[key] = s
        first = s.T[0] if first is None else min(first, s.T[0])
        last_t = s.T[-1] if last_t is None else max(last_t, s.T[-1])
    return series, [moments[t] for t in sorted(moments)], first, last_t


def _flip_dip_exit(s, i, t0, U, c=FLIP, wait=FLIP_WAIT_MAX):
    """when a Dip found at record i (at t0) is listed: (j, True) for the first record within `wait` hours whose robust
    price is back at the target, else (the record `wait` hours on, False); (None, False) when the records end first"""
    target = c['TARGET'] * U
    for j in range(i + 1, len(s.T)):
        if (s.T[j] - t0) / 3600 > wait:
            break
        if s.RP[j] and s.RP[j] >= target:
            return j, True
    return s.fwd(i, wait), False


def _flip_follow(s, r, t1, z):
    """the backtest of a listing of r's units at z at t1: FlipSeries.follow (sim, strict on covered hours, g_clock the
    lower bound) with the second strict count as g_new, and as norec the hours of the 24 after t1 outside clean record
    intervals with those hours (FRV-355); the deposit of the listing's own time (a Dip found before the floor's cut can
    list after it, FRV-272), the rule's when unknown"""
    dep = s.deposit_of(r['units'], z, t1)
    dep = r['dep'] if dep is None else dep
    ahead = r.get('ahead') or 0.0
    out = s.follow(t1, r['units'], z, r['cost'], dep, ahead)
    out['g_new'] = s.strict_new(t1, r['units'], z, r['cost'], dep, ahead)
    out['norec'] = s.uncovered(t1, FLIP_ROUNDS * 8)
    return out


def _flip_rows(series, moments, c=FLIP, hold=FLIP_HOLD, follow=True):
    """the rule on each full ladder (Underpriced, Buy-out, Dip), one flip per item per `hold` hours (FRV-274: the copies
    are often minutes apart, so the same flip would count many times): an item is busy until `hold` hours after its
    flip's listing, after a waiting Dip until `hold` hours after the price was back or its 48h ended. A flip listed now
    is followed from the ladder's moment where 9h of records come after it; a Dip is listed when the robust price is
    back at its target within 48h (else at the price then) and followed where 56h of records come after it.
    follow=False: the rows only, no item busy"""
    rows, busy = [], {}
    for mo in moments:
        t = mo['t']
        for key, fps in mo['fp'].items():
            s = series.get(key)
            if not s or (follow and busy.get(key, 0) > t):
                continue
            lad = _flip_ladder_of(fps)
            if not lad:
                continue
            i0 = s.idx(t + 60)
            if i0 < 0:
                continue
            st = s.signals(i0, c)
            st['floor'] = 1 if s.commodity else 100
            r = flip_rule(lad, st, c=c)[0]
            if not r:
                continue
            r.update({'key': key, 't': t, 'c': s.commodity, 'buyers': st['buyers']})
            rows.append(r)
            if not follow:
                continue
            left = (s.T[-1] - t) / 3600
            if r['kind'] != 'dip':
                busy[key] = t + hold * 3600
                if left >= 9:
                    r['after'] = _flip_follow(s, r, t, r['sell'])
                continue
            j, back = _flip_dip_exit(s, i0, t, r['U'], c)
            if j is None:
                # the records end before the price was back and before its 48h: busy to their end
                busy[key] = t + (FLIP_WAIT_MAX + hold) * 3600
                continue
            t1 = s.T[j]
            z1 = max(1, min(int(s.RP[j] or r['rp']) - 1, int(r['U'])))
            r.update({'back': back, 'hours_back': (t1 - t) / 3600, 't1': t1, 'z1': z1})
            busy[key] = t1 + hold * 3600
            if left >= FLIP_WAIT_MAX + 8:
                r['after'] = _flip_follow(s, r, t1, z1)
    return rows


def _flip_dips(series, c=FLIP, wait=FLIP_WAIT_MAX):
    """the Dip of the rule on the hourly records (their ladders estimated: more rows than the full ladders, no depth),
    each followed: back at the target within 48h (else listed at the price then), listed for 8h; one dip per item at a
    time"""
    rows = []
    # the dearest unit a Dip buys, as a share of the usual price (the margin's, or a shallow Dip's): a record whose
    # cheapest unit is over it against the highest price of the 72h makes no row, which nearly all of them are
    dearest = max(c['TARGET'] * (1 - AH_CUT) / (1 + c['MARGIN']), c['SHALLOW_BUY']) * (1 + 1e-9)
    for key, s in series.items():
        if len(s.T) < 60:
            continue
        ps = [p for p in s.RP if p]
        if not ps or statistics.median(ps) < c['MIN_USUAL']:
            continue
        busy = 0
        for i in range(24, len(s.T)):
            t0 = s.T[i]
            if t0 < busy or (s.T[-1] - t0) / 3600 < wait + 8:
                continue
            lad = s.ladder(i)
            if not lad or not s.RP[i] or lad[0][0] > dearest * s.high(i):
                continue
            st = s.signals(i, c)
            st['floor'] = 1 if s.commodity else 100
            r, _ = flip_rule(lad, st, c=c, strategies=('dip',))[:2]
            if not r:
                continue
            j_exit, back = _flip_dip_exit(s, i, t0, r['U'], c, wait)
            t1 = s.T[j_exit]
            r.update({'key': key, 't': t0, 'c': s.commodity, 'back': back, 'hours_back': (t1 - t0) / 3600,
                      'buyers': st['buyers']})
            r['after'] = _flip_follow(s, r, t1, max(1, min(int(s.RP[j_exit] or r['rp']) - 1, int(r['U']))))
            rows.append(r)
            busy = t1 + 8 * 3600
    return rows


def _pct(a, b):
    return '%+.0f%%' % (100 * a / b) if b else '-'


def _flip_cell(rows, per):
    """a table row of a strategy and kind: rows, rows per ladder or a day (per = ladders or days), gold, Expected, the
    simulator (the units it sold, behind them the average Confidence of the flips listed now), the strict count on
    covered hours (its rows, and those left out: fewer than 24 covered hours of records after the listing), the same
    rows by the clock (the lower bound, FRV-355), the second strict count (new listings),
    the share of the 24h after the listings outside clean record intervals, the worst tenth"""
    done = [r for r in rows if r.get('after')]
    if not done:
        return [len(rows), '%.1f' % (len(rows) / per) if per else '-'] + ['-'] * 11
    cost = sum(r['cost'] for r in done)
    sim = sum(r['after']['g_sim'] for r in done)
    worst = sorted(r['after']['g_sim'] / r['cost'] for r in done)[int(0.1 * (len(done) - 1))]
    strict_text = clock_text = new_text = '-'
    strict_rows = [r for r in done if r['after']['g_strict'] is not None]
    if strict_rows:
        sc = sum(r['cost'] for r in strict_rows)
        sg = sum(r['after']['g_strict'] for r in strict_rows)
        strict_text = '%s (%s) %.0f%%, %d rows, %d left out' % (money(sg), _pct(sg, sc), 100 * sum(
            1 for r in strict_rows if r['after']['g_strict'] > 0) / len(strict_rows), len(strict_rows),
            len(done) - len(strict_rows))
        clock_rows = [r for r in strict_rows if r['after'].get('g_clock') is not None]
        if clock_rows:
            kc = sum(r['cost'] for r in clock_rows)
            kg = sum(r['after']['g_clock'] for r in clock_rows)
            clock_text = '%s (%s) %.0f%%' % (money(kg), _pct(kg, kc), 100 * sum(
                1 for r in clock_rows if r['after']['g_clock'] > 0) / len(clock_rows))
    hours = [r['after']['norec'] for r in done if r['after'].get('norec')]
    span = sum(h[1] for h in hours)
    norec_text = '%.0f%%' % (100 * sum(h[0] for h in hours) / span) if span else '-'
    new_rows = [r for r in done if r['after'].get('g_new') is not None]
    if new_rows:
        nc = sum(r['cost'] for r in new_rows)
        ng = sum(r['after']['g_new'] for r in new_rows)
        new_text = '%s (%s) %.0f%%' % (money(ng), _pct(ng, nc), 100 * sum(
            1 for r in new_rows if r['after']['g_new'] > 0) / len(new_rows))
    expected = sum(r['expected'] for r in done)
    return [len(rows), '%.1f' % (len(rows) / per) if per else '-', len(done), money(cost),
            '%s (%s)' % (money(expected), _pct(expected, cost)),
            '%.0f%%' % (100 * sum(r['after']['sold'] for r in done) / sum(r['units'] for r in done))
            + (' (%.0f%%)' % (100 * sum(r['chance'] * r['units'] for r in done) / sum(r['units'] for r in done))
               if all(r['kind'] != 'dip' for r in done) else ''),
            '%s (%s)' % (money(sim), _pct(sim, cost)),
            '%.0f%%' % (100 * sum(1 for r in done if r['after']['g_sim'] > 0) / len(done)), strict_text, clock_text,
            new_text, norec_text, '%+.0f%%' % (100 * worst)]


FLIP_CELL_HEAD = ['followed', 'gold in', 'Expected', 'sim: units sold (Conf.)', 'sim: gold', 'gain', 'strict: gold, gain',
                  'by the clock (lower bound)', 'strict, new listings', 'no records', 'worst 10%']


def _flip_gold(rows, which='g_strict'):
    """the strict count's gold (which: g_strict, or g_new for the second count), the gold in and the rows it covers"""
    done = [r for r in rows if r.get('after') and r['after'].get(which) is not None]
    return sum(r['after'][which] for r in done), sum(r['cost'] for r in done), len(done)


def _flip_depth_rows(rows, rows_off, c=FLIP):
    """the full ladders' Dips (followed) by the hours of buyers under their target: up to DEPTH_NEAR (its halves apart:
    a commodity's hours grow with the depth, FRV-831) and up to DEPTH_MAX from the rule's rows, and what DEPTH_MAX
    refuses from a run with the gate at FLIP_DEPTH_OFF; the rule's chances are the average of its rows' cells (a commodity's
    also go by a slide and a dear price, FRV-852), its hours their median"""
    near, most = c['DEPTH_NEAR'], c['DEPTH_MAX']
    bins = [(None, near / 2, 'up to %dh' % (near / 2), rows, True),
            (near / 2, near, '%d to %dh' % (near / 2, near), rows, True),
            (near, most, '%d to %dh' % (near, most), rows, True),
            (most, FLIP_DEPTH_OFF, '%d to %dh (refused)' % (most, FLIP_DEPTH_OFF), rows_off, False)]
    out = []
    for com in (False, True):
        for lo, hi, label, src, taken in bins:
            rs = [r for r in src if r['kind'] == 'dip' and r['c'] == com and r.get('after')
                  and (lo is None or r['depthHours'] > lo) and r['depthHours'] <= hi]
            if not rs:
                continue
            within = lambda h: '%.0f%%' % (100 * sum(1 for r in rs if r['back'] and r['hours_back'] <= h) / len(rs))
            hrs = sorted(r['hours_back'] for r in rs if r['back'])
            g, cost, n = _flip_gold(rs)
            gn, cn, _ = _flip_gold(rs, 'g_new')
            if taken:
                rule = '%.0f%% %.0f%% %.0f%% %.0fh' % (tuple(100 * statistics.mean(r['wait'][p] for r in rs)
                                                          for p in ('p8', 'p24', 'p48'))
                                                    + (statistics.median(r['hours'] for r in rs),))
            else:
                rule = 'refused (DEPTH_MAX %dh)' % most
            out.append(['commodities' if com else 'items', label, len(rs), within(8), within(24), within(48),
                        '%.0fh' % (hrs[len(hrs) // 2] if hrs else 0), money(sum(r['cost'] for r in rs)),
                        '%s (%s)' % (money(g), _pct(g, cost)) if n else '-',
                        '%s (%s)' % (money(gn), _pct(gn, cn)) if cn else '-', rule])
    return out


# each constant, its values, and whether the Dip on the hourly records reads it (BUYOUT is the Buy-out's, LIST_OWN and
# CAP is Underpriced's and the Buy-out's, the depth is not known on the hourly records). FLIP_PER_KIND: a value is a pair,
# an item's and a commodity's
FLIP_PER_KIND = ('MIN_BUYERS', 'SWING')
SWEEPS = [('MARGIN', 'margin after the cut', [0.10, 0.15, 0.20, 0.25, 0.30], True),
          ('MIN_BUYERS', 'buyers a day (item / commodity)', [(5, 50), (10, 25), (10, 50), (10, 100), (20, 200)], True),
          ('STOCK_DAYS', 'days of stock listed at most', [1, 2, 3, 4], True),
          ('SWING', 'the swing a Dip allows (item / commodity)',
           [(0.4, None), (0.5, None), (0.6, None), (0.8, None), (1.0, None), (0.6, 0.6), (0.6, 1.0)], True),
          ('BUYOUT_SWING', 'the swing an item\'s Buy-out allows', [0.6, 0.8, 1.0], False),
          ('DIP_BUYERS', 'an item\'s Dip from buyers a day', [5, 7, 10], True),
          ('CAP', 'the price a flip buys up to at most x usual', [1.0, 1.05, 1.10, 1.20], False),
          ('DIP', 'the dip line x usual', [0.65, 0.70, 0.75, 0.80], True),
          ('DEAR', 'a dear item: usual price over', [10000, 20000, 30000, 50000, 100000], True),
          ('DIP_DEAR', 'a dear item\'s dip line x usual (0.75: none)', [0.65, 0.70, 0.75], True),
          ('SLIDE', 'no Dip of a dear item: 24h median under x usual (0: off)', [0, 0.90, 0.95, 1.0], True),
          ('SHALLOW', 'a commodity\'s shallow dip up to x usual (0.75: none)', [0.75, 0.80, 0.84, 0.87, 0.90], True),
          ('SHALLOW_BUY', 'a shallow dip\'s units up to x usual', [0.80, 0.82, 0.84, 0.86], True),
          ('SHALLOW_COST', 'a shallow dip\'s lot at most', [20000, 50000, 100000, 200000, None], True),
          ('SHALLOW_SLIDE', 'no shallow Dip: 24h median under x usual (off: none)', [None, 0.90, 0.95, 1.0], True),
          ('BUYOUT', 'a Buy-out: listings at most', [1, 2, 3], False),
          ('DEPTH_MAX', 'a Dip waits behind hours of buyers', [8, 24, 48], False),
          ('LIST_OWN', 'listed at the flip rule\'s own price, not the price rule\'s (until 1.261)', [False, True], False)]


def plan_formula(f):
    """the Picks formula a plan log line (split on commas) was planned with (FRV-368, 1.103): its 12th field; a line of
    before 1.103 was ordered by score per gold, Maximize PPG"""
    return f[11] if len(f) > 11 and f[11] else 'ppg'


def plan_hours(f):
    """how long the pick of a plan log line (split on commas) lists for: 2 hours when its 13th field says so (FRV-830,
    1.220), else 8, as every line before it"""
    return 2 if len(f) > 12 and f[12] == '2' else 8


def plan_price(f):
    """the price per unit in copper a plan log line (split on commas) planned its listing at, and the Confidence of the
    listing at it in % (FRV-1022, 1.259): its 14th and 15th field; (None, None) for every line before it, whose conf was a
    product of factors for how far the numbers could be trusted"""
    if len(f) > 14 and f[13] and f[14]:
        return int(f[13]), int(f[14])
    return None, None


def _plan_flips(m, book):
    """the flip picks of the plan log against what you bought of the item within 12h (R.buys), listed within 12h
    and what those listings sold within 8h"""
    buys = []
    for line in as_list(m.r.get('buys')):
        f = str(line).split(',')
        if len(f) >= 4:
            buys.append((int(f[0]), f[1], int(f[2]), int(f[3])))
    out = []
    for line in as_list(m.r.get('plans')):
        f = str(line).split(',')
        if len(f) < 9 or f[3] != 'flip':
            continue
        t = b36(f[0])
        when_t = epoch_of(t)
        bought = sum(b[2] for b in buys if b[1] == f[2] and when_t <= b[0] < when_t + 12 * 3600)
        posts = [L for L in book.by_key.get(f[2], []) if t <= L['t'] < t + 12 * 60]
        out.append({'t': t, 'key': f[2], 'batch': int(f[4] or 0), 'invest': int(f[5] or 0), 'expected': int(f[6] or 0),
                    'extra': len(f) > 9 and 'x' in f[9], 'strategy': f[10] if len(f) > 10 and f[10] else '?',
                    'formula': plan_formula(f),
                    'bought': bought, 'listed': sum(L['n'] for L in posts),
                    'sold': sum(book.sold_before(L, L['t'] + 8 * 60) for L in posts)})
    return out


def _say(text):
    """a paragraph of the output, wrapped as the tables are wide"""
    for line in text.split('\n'):
        print(textwrap.fill(line, 118) if line else '')


def _sweep_value(v, name=None):
    if name in ('DEAR', 'SHALLOW_COST'):
        return money(v) if v is not None else 'any gold'
    if name == 'SHALLOW_SLIDE' and v is None:
        return 'off'
    return '/'.join('off' if x is None else str(x) for x in v) if isinstance(v, tuple) else str(v)


# The Dip's guards (FRV-310, FRV-311) and the shallow Dip of commodities (FRV-319) as variants of the constants, each
# measured with both halves of the days and a bootstrap over the items: (the Dip of commodities?, the line, the
# constants that differ)
GUARDS = [(False, 'the rule', {}),
          (False, 'without the slide guard (SLIDE 0)', {'SLIDE': 0}),
          (False, 'without a dear item\'s dip line (DIP_DEAR = DIP)', {'DIP_DEAR': FLIP['DIP']}),
          (False, 'without both (the rule until 1.91)', {'SLIDE': 0, 'DIP_DEAR': FLIP['DIP']}),
          (True, 'the rule (a shallow Dip: up to 87% of usual, bought up to 84%, after a slide too, the lot up to 10g)',
           {}),
          (True, 'without the shallow Dip (the rule until 1.91)', {'SHALLOW': FLIP['DIP']}),
          (True, 'a shallow Dip not after a slide (FRV-376: the rule until 1.135)', {'SHALLOW_SLIDE': FLIP['SLIDE']}),
          (True, 'a shallow Dip\'s lot up to 5g (FRV-376: the rule until 1.135)', {'SHALLOW_COST': 50000}),
          (True, 'both (the shallow Dip from 1.92 to 1.135)', {'SHALLOW_SLIDE': FLIP['SLIDE'], 'SHALLOW_COST': 50000}),
          (True, 'a shallow Dip\'s lot of any gold', {'SHALLOW_COST': None}),
          (True, 'a shallow Dip bought with the margin (up to 75% of usual)', {'SHALLOW_BUY': FLIP_MARGIN_BUY})]
FLIP_DRAWS = 4000   # resamples of the items (FRV-308's bootstrap, seed 7)
# A thin market's Buy-out (FRV-336) as variants of its constants: (the line, the constants that differ). THIN_TOP 0.50
# measures again the band from 40 to 50% of usual that FRV-336 left out; THIN_BUYERS 10 is the rule until 1.94 (none)
THIN_VARIANTS = [('the rule: 3 to 10 buyers, units up to 40% of usual, 5g, any swing', {}),
                 ('units up to 30% of usual', {'THIN_TOP': 0.30}),
                 ('units up to 50% of usual', {'THIN_TOP': 0.50}),
                 ('units up to 60% of usual', {'THIN_TOP': 0.60}),
                 ('the buy up to 1g', {'THIN_GOLD': 10000}),
                 ('the buy up to 10g', {'THIN_GOLD': 100000}),
                 ('the buy of any gold', {'THIN_GOLD': None}),
                 ('from 2 buyers a day', {'THIN_BUYERS': 2}),
                 ('from 4 buyers a day', {'THIN_BUYERS': 4}),
                 ('from 5 buyers a day', {'THIN_BUYERS': 5}),
                 ('a swing under 60% (FRV-1286: the rule until 1.267)', {'THIN_SWING': 0.60}),
                 ('units up to 50% of usual, a swing under 60%', {'THIN_TOP': 0.50, 'THIN_SWING': 0.60})]


def _flip_split(rows, dips):
    """the moment that halves the days: the median time of the rule's rows on the full ladders that have a strict
    count (where FRV-308 split its halves), of its hourly Dips where there is none; None without either"""
    for rs in (rows, dips):
        ts = [r['t'] for r in rs if r.get('after') and r['after'].get('g_strict') is not None]
        if ts:
            return statistics.median(ts)
    return None


def _flip_boot(rows, draws=FLIP_DRAWS, seed=7):
    """how sure the sign of the strict gold is: a bootstrap over the items (an item is drawn with all its rows, `draws`
    resamples of as many items as there are): the share of the draws with a gain, and the 5% and 95% points of the
    gain on the gold in; None without a row that has a strict count"""
    by = {}
    for r in rows:
        a = r.get('after')
        if a and a.get('g_strict') is not None:
            e = by.setdefault(r['key'], [0, 0.0])
            e[0] += r['cost']
            e[1] += a['g_strict']
    if not by:
        return None
    items = [by[k] for k in sorted(by, key=str)]
    rng = random.Random(seed)
    res = []
    for _ in range(draws):
        pick = [rng.choice(items) for _ in items]
        cost = sum(e[0] for e in pick)
        res.append(sum(e[1] for e in pick) / cost if cost else 0.0)
    res.sort()
    return sum(1 for x in res if x > 0) / draws, res[int(0.05 * draws)], res[max(0, int(0.95 * draws) - 1)]


def _flip_halves(rows, split):
    """the strict gain of the first and the second half of the days, the rows with a strict count in brackets"""
    def half(first):
        g, cost, n = _flip_gold([r for r in rows if (split is None or r['t'] <= split) == first])
        return '%s (%d)' % (_pct(g, cost), n) if n else '-'
    return '%s / %s' % (half(True), half(False))


def _flip_guard_cells(rows, split):
    """a line of the guards table for one set of rows: those with a strict count, their gold in, the strict gold and
    its gain, the gain of the first and the second half of the days (rows), the draws with a gain, 90% of the draws"""
    g, cost, n = _flip_gold(rows)
    if not n:
        return [0, '-', '-', '-', '-', '-']
    share, lo, hi = _flip_boot(rows)
    return [n, money(cost), '%s (%s)' % (money(g), _pct(g, cost)), _flip_halves(rows, split),
            '%.0f%%' % (100 * share), '%+.0f%% to %+.0f%%' % (100 * lo, 100 * hi)]


def _flip_thin_cells(rows, split):
    """a line of the thin market's table (FRV-336): the guards' cells with the second strict count (new listings) and
    the share of rows with a gain by the strict count next to the first"""
    cells = _flip_guard_cells(rows, split)
    g, cost, n = _flip_gold(rows)
    if n:
        gained = sum(1 for r in rows if r.get('after') and (r['after'].get('g_strict') or 0) > 0)
        cells[2] += ', %.0f%% gain' % (100 * gained / n)
    gn, cn, nn = _flip_gold(rows, 'g_new')
    return cells[:3] + ['%s (%s)' % (money(gn), _pct(gn, cn)) if nn else '-'] + cells[3:]


# ---- the commodity Dips by depth and slide (FRV-855): FRV-832's tables, the measurement behind FLIP.WAIT.commodity,
# DIP_BATCHES, SECOND and DEAR_COMMODITY, made again on the days given
DIP_STEPS = (1, 2, 3, 5)   # the batches a Dip is bought with: the steps are the 2nd, the 3rd, the 4th and 5th batch


def _dip_band(hours, c=FLIP):
    """the band of FLIP.WAIT.commodity a depth in hours of buyers falls into (upTo inclusive, as flip_wait reads it)"""
    bands = c['WAIT'][True]['steady']
    return next((k for k, band in enumerate(bands) if hours <= band['upTo']), len(bands) - 1)


def _dip_wait(s, r, c=FLIP, most=FLIP_WAIT_MAX):
    """how the Dip r waited: back (the robust price at the target within `most` hours) after `hours`, else followed for
    `follow` hours (to `most` or the records' end: wait_km counts it until then), and `inflow`, the units newly listed
    under the target until then"""
    t0, target, inflow = r['t'], c['TARGET'] * r['U'], 0.0
    for j in range(s.idx(t0 + 60) + 1, len(s.T)):
        hours = (s.T[j] - t0) / 3600
        if hours > most:
            break
        inflow += s.undercut(j, r['sell'])
        if s.RP[j] and s.RP[j] >= target:
            return {'back': True, 'hours': hours, 'follow': hours, 'inflow': inflow}
    follow = min(most, max(0.0, (s.T[-1] - t0) / 3600))
    return {'back': False, 'hours': None, 'follow': follow, 'inflow': inflow}


def _dip_sizes(s, r, ladder, c=FLIP):
    """the followed Dip r bought with DIP_STEPS batches of the cheapest units it may buy, one listing of all of them when
    r's is made: {batches: {units, cost, g_strict, g_new}}; {} for a Dip not followed"""
    out = {}
    for k in DIP_STEPS if r.get('after') else ():
        units, cost, _ = _take_cheapest(ladder, _dip_dearest(r['U'], r.get('shallow'), c), None, k * r['batch'])
        after = _flip_follow(s, {'units': units, 'cost': cost, 'dep': r['dep']}, r['t1'], r['z1'])
        out[k] = {'units': units, 'cost': cost, 'g_strict': after['g_strict'], 'g_new': after['g_new']}
    return out


def _dip_rows(series, moments, c=FLIP):
    """the commodity Dips of the full ladders up to DEPTH_MAX as FRV-832 measured the cells: each bought with one batch
    (its depth is what one batch leaves, as in the cells), a deeper one keeping its item busy too; with their band,
    their wait (_dip_wait) and their sizes (_dip_sizes)"""
    commodities = {key: s for key, s in series.items() if s.commodity}
    ladders = {mo['t']: mo['fp'] for mo in moments}
    out = []
    for r in _flip_rows(commodities, moments, dict(c, DIP_BATCHES=1, DEPTH_MAX=math.inf)):
        if r['kind'] != 'dip' or r['depthHours'] > c['DEPTH_MAX']:
            continue
        s = commodities[r['key']]
        r.update({'band': _dip_band(r['depthHours'], c), 'waited': _dip_wait(s, r, c),
                  'sizes': _dip_sizes(s, r, _flip_ladder_of(ladders[r['t']][r['key']]), c)})
        out.append(r)
    return out


def _dip_back(rows):
    """back at the target within 8h, 24h and 48h (Kaplan-Meier: a Dip whose records end first counts until then) and the
    median hours, as text"""
    if not rows:
        return ['-'] * 4
    steps = wait_km([r['waited'] for r in rows])
    median = wait_median(steps)
    return ['%.0f%%' % (100 * wait_back(steps, h)) for h in (8, 24, 48)] + [
        '%.0fh' % median if median is not None else 'over %dh' % FLIP_WAIT_MAX]


def _dip_gold(rows, split):
    """the Dips with a strict count: their number, gold in, Expected, strict gold and its halves of the days, as text"""
    g, cost, n = _flip_gold(rows)
    if not n:
        return [0] + ['-'] * 4
    expected = sum(r['expected'] for r in rows if r.get('after') and r['after'].get('g_strict') is not None)
    return [n, money(cost), '%s (%s)' % (money(expected), _pct(expected, cost)), '%s (%s)' % (money(g), _pct(g, cost)),
            _flip_halves(rows, split)]


def _dip_cells(rows, c=FLIP):
    """the cells of FLIP.WAIT.commodity: (name, its Dips, its constants or None): each band without and after a slide, all
    of either, then the dear commodities of either (they are in their bands too)"""
    cells = c['WAIT'][True]
    out = []
    for slid, name, label in ((False, 'steady', 'no slide'), (True, 'slid', 'after a slide')):
        mine, low = [r for r in rows if r['slid'] == slid], 0
        for k, band in enumerate(cells[name]):
            out.append(('%s, %s' % (label, '%d to %dh' % (low, band['upTo']) if low else 'up to %dh' % band['upTo']),
                        [r for r in mine if r['band'] == k], band))
            low = band['upTo']
        out.append(('%s, all' % label, mine, None))
    for slid, name, label in ((False, 'steady', 'no slide'), (True, 'slid', 'after a slide')):
        out.append(('usual over %s, %s' % (money(c['DEAR_COMMODITY']), label),
                    [r for r in rows if r['slid'] == slid and r['U'] > c['DEAR_COMMODITY']], cells['dear'][name]))
    return out


def _dip_step(rows, k):
    """what the step to k batches (DIP_STEPS) brought beside the size before it: the Dips with a strict count and more
    units to buy, the step's own gold in, its strict gold, the Dips with a gain, and the second strict count's gold on
    its gold in"""
    before = DIP_STEPS[DIP_STEPS.index(k) - 1] if k != DIP_STEPS[0] else None
    none = {'units': 0, 'cost': 0, 'g_strict': 0.0, 'g_new': 0.0}
    n = cost = gains = new_cost = 0
    gold = new_gold = 0.0
    for r in rows:
        b = (r['sizes'] or {}).get(k)
        a = r['sizes'][before] if b and before else none
        if not b or b['g_strict'] is None or b['units'] <= a['units']:
            continue
        step, more = b['cost'] - a['cost'], b['g_strict'] - a['g_strict']
        n, cost, gold, gains = n + 1, cost + step, gold + more, gains + (more > 0)
        if b['g_new'] is not None and a['g_new'] is not None:
            new_cost, new_gold = new_cost + step, new_gold + b['g_new'] - a['g_new']
    return n, cost, gold, gains, new_gold, new_cost


def _dip_step_cells(rows, k, split):
    """a line of the size table: the step's Dips, gold in, strict gold, second strict count, share with a gain and the
    halves of the days, as text"""
    n, cost, gold, gains, new_gold, new_cost = _dip_step(rows, k)
    if not n:
        return [0] + ['-'] * 5
    halves = [_dip_step([r for r in rows if (r['t'] <= split) == first], k) for first in (True, False)]
    return [n, money(cost), '%s (%s)' % (money(gold), _pct(gold, cost)), _pct(new_gold, new_cost), '%.0f%%' % (100 * gains / n),
            ' / '.join('%s (%d)' % (_pct(h[2], h[1]), h[0]) if h[0] else '-' for h in halves)]


def _dip_report(rows, moments, c=FLIP):
    """the section "Commodity Dips by depth and slide" of `flips`: rows = _dip_rows"""
    _say('\nCommodity Dips by depth and slide (FRV-855: the tables of FRV-832, behind FLIP.WAIT.commodity, DIP_BATCHES and '
         'SECOND): the commodity Dips of the %d full ladders up to %dh of buyers under the target, each bought with '
         'one batch, as the cells were measured (the rule reads the hours two batches leave where it buys two)'
         % (len(moments), c['DEPTH_MAX']))
    if not rows:
        print('No commodity Dip on them.')
        return
    split = _flip_split(rows, [])
    # ---- 1. the cells
    _say('\n1. The cells: back at %.0f%% of usual within 8h / 24h / 48h (Kaplan-Meier: a Dip whose records end first counts '
         'until then) and the median hours, next to the cell\'s constants; Expected and the strict count of the Dips '
         'that have one; the halves of the days split at %s. Slide = the 24h median under %.0f%% of usual, or not known. '
         'The Dips of a usual price over %s are in their bands too'
         % (100 * c['TARGET'], when(split) if split else '-', 100 * c['SLIDE'], money(c['DEAR_COMMODITY'])))
    cells = _dip_cells(rows, c)
    table([[name, len(rs), len({r['key'] for r in rs})] + _dip_back(rs)
           + ['%.0f%% %.0f%% %.0f%% %dh' % (100 * w['p8'], 100 * w['p24'], 100 * w['p48'], w['hours']) if w else '-']
           + _dip_gold(rs, split) for name, rs, w in cells],
          ['cell', 'Dips', 'items', 'back in 8h', '24h', '48h', 'median', 'the rule', 'counted', 'gold in', 'Expected',
           'strict: gold', 'first / second half'])
    # ---- 2. the size
    near = c['DEPTH_NEAR']
    groups = (('no slide, up to %dh (clean: %d batches)' % (near, c['DIP_BATCHES']),
               [r for r in rows if r['depthHours'] <= near and not r['slid']]),
              ('after a slide, up to %dh' % near, [r for r in rows if r['depthHours'] <= near and r['slid']]),
              ('%d to %dh' % (near, c['DEPTH_MAX']), [r for r in rows if r['depthHours'] > near]))
    _say('\n2. The size: the same Dips bought with more batches of the units they may buy, one listing once the price is '
         'back. Each step\'s strict gold on the step\'s own gold (new: the second strict count, new listings), the Dips '
         'that had those units to buy and the share of them with a gain')
    steps = ('one batch', 'the 2nd', 'the 3rd', 'the 4th and 5th')
    table([[name, step] + _dip_step_cells(rs, k, split) for name, rs in groups for step, k in zip(steps, DIP_STEPS)],
          ['Dips', 'the step', 'Dips with it', 'its gold in', 'strict: gold', 'new', 'gain', 'first / second half'])
    # ---- 3. the Dips of one moment
    per = collections.Counter(r['t'] for r in rows)
    counts = sorted(per.values())
    p90 = counts[-(-9 * len(counts) // 10) - 1]   # the nearest rank: never under the median
    _say('\n3. The Dips of one moment: %d ladders have one or more (%d have none): %g in the median, %d at the p90, %d at '
         'the most. Expected against the strict count for the ladders up to the p90 and over it, those over it by date'
         % (len(counts), len(moments) - len(counts), statistics.median(counts), p90, counts[-1]))
    t = []
    for name, times in [('up to %d Dips' % p90, [x for x in per if per[x] <= p90]),
                        ('over %d Dips' % p90, [x for x in per if per[x] > p90])] + [
                            ('  ' + when(x), [x]) for x in sorted(per) if per[x] > p90]:
        rs = [r for r in rows if r['t'] in times]
        t.append([name, len(times), len(rs)] + _dip_back(rs) + _dip_gold(rs, split))
    table(t, ['ladders with', 'ladders', 'Dips', 'back in 8h', '24h', '48h', 'median', 'counted', 'gold in', 'Expected',
              'strict: gold', 'first / second half'])
    # ---- 4. what others list during the wait
    _say('\n4. The units newly listed under the target during the wait (until the price is back, %dh at most) over the '
         'depth, medians of the Dips followed that long that have units of others under the target' % FLIP_WAIT_MAX)
    t = []
    for name, rs, _ in cells:
        rs = [r for r in rs if r['depth'] > 0 and (r['waited']['back'] or r['waited']['follow'] >= FLIP_WAIT_MAX)]
        t.append([name, len(rs)] + (
            ['%.0f' % statistics.median(r['depth'] for r in rs), '%.0f' % statistics.median(r['waited']['inflow'] for r in rs),
             '%.2f' % statistics.median(r['waited']['inflow'] / r['depth'] for r in rs),
             '%.0f%%' % (100 * sum(1 for r in rs if r['waited']['inflow'] > r['depth']) / len(rs))] if rs else ['-'] * 4))
    table(t, ['cell', 'Dips', 'depth (units)', 'newly listed', 'new / depth', 'Dips with more new than depth'])


def _flip_dump_report(dump, use):
    """where the records came from with a dump, and what its missing sellers change"""
    total = [sum(d[side] for d in use.days.values()) for side in (0, 1)]
    _say('\nThe feed server\'s dump (FRV-247): %d snapshots from %s to %s. A record of the saved variables always '
         'stays; the dump fills the hours none of them covers (the days before an item\'s first saved record, the '
         'nights without scans): %d records of the dump, %d of the saved variables, by days'
         % (dump.snapshots, when(dump.first), when(dump.last), total[0], total[1]))
    day = lambda d: '%02d.%02d.%d' % (d[2], d[1], d[0])
    table([[day(a) if a == b else '%s to %s' % (day(a), day(b)), source, d, s]
           for a, b, source, d, s in use.spans()], ['days', 'records from', 'of the dump', 'of the saved variables'])
    text = 'The feed sees no seller, so the dump\'s records count your own auctions as others\'.'
    if use.own:
        text += (' Read that way, the robust price moves by over 1%% at %d of the %d saved records that show auctions of '
                 'yours.' % (use.moved, use.own))
    _say(text + ' The buyers can read higher or lower. Higher: an auction you took down and listed again in another '
         'quantity, or at a price over 30% away, can count as bought there, where an in-game scan knows it as yours and '
         'counts a repost. Lower: an auction of yours that was bought while another seller listed the same quantity at '
         '70 to 130% of its price counts as a repost there, where an in-game scan counts the buyer. By how much, and '
         'which of the two weighs more, is not measured.')


def cmd_flips(m, args):
    older = [Market(p, m.realm_key) for p in sorted(args.older or [], key=os.path.getmtime, reverse=True)]
    feed = args.feed or os.path.join(os.path.dirname(args.addon), 'ForeverFreeMarket_DataFeed', 'Feed.lua')
    variants = _flip_variants(m, feed)
    dump = FeedDump(args.feed_dump) if args.feed_dump else None
    use = _DumpUse() if dump else None
    series, moments, first, last_t = _flip_data(m, older, variants, dump, use)
    if not series:
        print('No deep records yet: the flip rule needs the per-scan records of a few days.')
        return
    print('Flips (FRV-135 and FRV-279 rule, FRV-137 and FRV-274 measured): records from %s to %s (%.1f days, %d items; '
          '%d random suffix items left out), %d full ladders (%s)' % (
              when(first), when(last_t), (last_t - first) / 86400, len(series), len(variants), len(moments),
              ', '.join(when(mo['t']) for mo in moments)))
    if dump:
        _flip_dump_report(dump, use)
        dump.items = {}   # every record is in its series now
    span = max(1e-9, (last_t - first) / 86400)
    memo_rows, memo_dips = {}, {}

    def rows_of(c):
        k = repr(sorted(c.items()))
        if k not in memo_rows:
            memo_rows[k] = _flip_rows(series, moments, c)
        return memo_rows[k]

    def dips_of(c):
        k = repr(sorted(c.items()))
        if k not in memo_dips:
            memo_dips[k] = _flip_dips(series, c)
        return memo_dips[k]

    rows, dips = rows_of(FLIP), dips_of(FLIP)
    rows_off = rows_of(dict(FLIP, DEPTH_MAX=FLIP_DEPTH_OFF))
    # ---- the rows and their backtest on the full ladders, by strategy and kind
    t = []
    for kind in ('under', 'buyout', 'dip'):
        for c in (False, True):
            # the Buy-out of 10+ buyers a day here, a thin market's apart below (FRV-336)
            t.append([FLIP_NAME[kind], 'commodities' if c else 'items']
                     + _flip_cell([r for r in rows if r['kind'] == kind and r['c'] == c and not r.get('thin')],
                                  len(moments)))
            if kind == 'buyout' and not c:
                t.append(['Buy-out, thin market', 'items'] + _flip_cell([r for r in rows if r.get('thin')],
                                                                        len(moments)))
    # the shallow Dips among the commodities' (FRV-319: over 75% of usual), the numbers of their tooltip's backtest line,
    # and the others (FRV-340): the line of an ordinary commodity Dip's tooltip (FLIP.BACKTEST.dip.commodity)
    t.append(['  shallow', 'commodities'] + _flip_cell([r for r in rows if r.get('shallow')], len(moments)))
    t.append(['  not shallow', 'commodities'] + _flip_cell(
        [r for r in rows if r['kind'] == 'dip' and r['c'] and not r.get('shallow')], len(moments)))
    for c in (False, True):
        t.append(['all', 'commodities' if c else 'items'] + _flip_cell([r for r in rows if r['c'] == c], len(moments)))
    t.append(['all', ''] + _flip_cell(rows, len(moments)))
    _say('\nThe rows on the full ladders, one flip per item per %dh (an item is busy %dh after its flip\'s listing, after a '
         'waiting Dip %dh after the price was back or its %dh ended), and what they earned: Expected = the rule\'s own '
         'estimate (flip_outcome) with its share of the gold in, to hold against the strict count\'s; sim = the sale simulator '
         '(buyers of the records, undercuts in front, the share of the units sold in 8h and in brackets the average '
         'Confidence; Underpriced and Buy-out listed at the ladder\'s moment and '
         'followed with 9h of records after it, a Dip listed when the price is back at its target within 48h, else at '
         'the price then, and followed with 56h after it), gain = the share of rows with a gain, strict = three '
         'listings of 8 covered hours, each 1c under the robust price then, what is left at half its price. Covered '
         'hours (FRV-355): a listing\'s clock runs only inside record intervals of at most 8h; a longer one (a night '
         'without scans) shows about no sale, as the AddOn counts a gone auction as sold only within its time left, so '
         'it gives the listing no time and no buyers. A row with fewer than 24 covered hours of records after its '
         'listing is left out (its number shown). by the clock = the same rows by the count until 1.100, three 8h '
         'listings by the clock: the lower bound, no buyer at all in the hours without records; strict, new listings = '
         'the strict count with each relisting 1c under the cheapest new listing since (a level the flip bought is no '
         'undercut: the fair count for a Buy-out); no records = the share of the 24h after the listings in record '
         'intervals over 8h; worst 10%% of the rows (sim)'
         % (FLIP_HOLD, FLIP_HOLD, FLIP_HOLD, FLIP_WAIT_MAX))
    table(t, ['strategy', 'kind', 'rows', 'per ladder'] + FLIP_CELL_HEAD)
    # ---- the Dip on the hourly records
    t = [['Dip', 'commodities' if c else 'items'] + _flip_cell([r for r in dips if r['c'] == c], span)
         for c in (False, True)]
    t.append(['  shallow', 'commodities'] + _flip_cell([r for r in dips if r.get('shallow')], span))
    t.append(['  not shallow', 'commodities'] + _flip_cell([r for r in dips if r['c'] and not r.get('shallow')], span))
    _say('\nThe Dip on the hourly records (their ladders estimated from the record stats: more rows, no depth; one dip '
         'of an item at a time, followed with 56h of records after it)')
    table(t, ['strategy', 'kind', 'rows', 'a day'] + FLIP_CELL_HEAD)
    # ---- the full ladders' Dips by their depth against the rule's wait cells (FRV-279), and what DEPTH_MAX refuses
    _say('\nThe full ladders\' Dips by the hours of buyers under their target (dips followed): back at 95%% of usual, '
         'gold, both strict counts, against the rule\'s wait cells (FLIP.WAIT); over DEPTH_MAX measured with the gate '
         'at %dh' % FLIP_DEPTH_OFF)
    table(_flip_depth_rows(rows, rows_off), ['kind', 'others under the target', 'dips', 'back in 8h', '24h', '48h',
                                             'median hours', 'gold in', 'strict: gold', 'strict, new listings',
                                             'the rule'])
    _dip_report(_dip_rows(series, moments), moments)
    # ---- each constant with the value that earns the most here
    if not args.no_sweeps:
        t = []
        for name, label, values, hourly in SWEEPS:
            res = []
            for v in values:
                c = dict(FLIP)
                c[name] = {False: v[0], True: v[1]} if name in FLIP_PER_KIND else v
                rs = rows_of(c)
                g, cost, n = _flip_gold(rs)
                gn, cn, _ = _flip_gold(rs, 'g_new')
                res.append((v, g, cost, n, gn, cn, _flip_gold(dips_of(c)) if hourly else None))
            now = (FLIP[name][False], FLIP[name][True]) if name in FLIP_PER_KIND else FLIP[name]
            # the best value only where the values earn different gold (no rows: none is best; None is a value here)
            nothing = object()
            best = max(res, key=lambda x: x[1])[0] if len({_round(x[1]) for x in res}) > 1 else nothing
            best_new = max(res, key=lambda x: x[4])[0] if len({_round(x[4]) for x in res}) > 1 else nothing
            for v, g, cost, n, gn, cn, hd in res:
                marks = [w for w, on in (('rule', v == now), ('best', v == best), ('best (new listings)', v == best_new))
                         if on]
                t.append([label, _sweep_value(v, name), ', '.join(marks), n, money(cost), '%s (%s)' % (money(g), _pct(g, cost)),
                          '%s (%s)' % (money(gn), _pct(gn, cn)),
                          '%s (%s), %d rows' % (money(hd[0]), _pct(hd[0], hd[1]), hd[2]) if hd else '-'])
        _say('\nThe constants: each value on the full ladders (all three strategies, one flip per item per 8h; rows '
             'with the strict count), its gold in and both strict counts; the Dip on the hourly records where it reads '
             'the constant; best = the most strict gold here')
        table(t, ['constant', 'value', '', 'rows', 'gold in', 'strict: gold', 'strict, new listings',
                  'Dip, hourly records: strict'])
        # ---- the Dip's guards and the shallow Dip of commodities, each with the halves of the days and a bootstrap
        split = _flip_split(rows, dips)
        head = ['the Dip of', 'rows', 'gold in', 'strict: gold', 'first / second half', 'draws with a gain',
                '90% of the draws']
        on_ladders, on_hourly = [], []
        for com, label, change in GUARDS:
            c = dict(FLIP, **change)
            what = 'commodities' if com else 'items'
            for out, rs in ((on_ladders, rows_of(c)), (on_hourly, dips_of(c))):
                rs = [r for r in rs if r['kind'] == 'dip' and r['c'] == com]
                out.append(['%s: %s' % (what, label)] + _flip_guard_cells(rs, split))
                sh = [r for r in rs if r.get('shallow')]
                if sh:
                    out.append(['%s:   of them shallow Dips (over 75%% of usual)' % what] + _flip_guard_cells(sh, split))
                    out.append(['%s:     of those with an Expected profit' % what] + _flip_guard_cells(
                        [r for r in sh if r['expected'] > 0], split))
        _say('\nThe Dip\'s guards (FRV-310, FRV-311: a dear item\'s dip line and no Dip of it after a slide) and the '
             'shallow Dip of commodities (FRV-319), each as the rule with those constants, so a refused row leaves its '
             'item free for the next one; a shallow Dip without an Expected profit is a row the Flip tab hides and '
             'Picks leaves (few since FRV-341, which counts a Dip\'s listing by what such listings brought; until then '
             'six of seven). The Dip rows with the strict count, '
             'their gain in the first and the second half of the days (split at %s, the median time of the rule\'s '
             'rows; rows in brackets), and a bootstrap over the items (%d draws): the share of the draws with a gain, '
             'and the 5%% and 95%% points of the gain on the gold in' % (when(split) if split else '-', FLIP_DRAWS))
        print('On the full ladders:')
        table(on_ladders, head)
        print('On the hourly records:')
        table(on_hourly, head)
        # ---- a thin market's Buy-out (FRV-336) with each of its constants, on the full ladders
        t = []
        for label, change in THIN_VARIANTS:
            rs = [r for r in rows_of(dict(FLIP, **change)) if r.get('thin')]
            t.append([label] + _flip_thin_cells(rs, split))
            if change.get('THIN_TOP') == 0.50:
                # the band FRV-336 left out: the rows whose dearest unit is over the rule's line
                band = [r for r in rs if r['top'] > FLIP['THIN_TOP'] * r['U']]
                t.append(['  of them over %d%% of usual' % (100 * FLIP['THIN_TOP'])] + _flip_thin_cells(band, split))
        _say('\nA thin market\'s Buy-out (FRV-336, measured in FRV-313: an item with %d to under %d buyers a day gets the '
             'Buy-out of units up to %d%% of usual and %s in all, at any swing) with each of its constants, '
             'on the full ladders (the hourly records have no exact ladders here: FRV-313 measured those apart). The '
             'rows with a strict count, their gold in, both strict counts, the halves of the days (split at %s), the '
             'share of %d draws over the items with a gain and 90%% of the draws'
             % (FLIP['THIN_BUYERS'], FLIP['MIN_BUYERS'][False], 100 * FLIP['THIN_TOP'], money(FLIP['THIN_GOLD']),
                when(split) if split else '-', FLIP_DRAWS))
        table(t, ['variant', 'rows', 'gold in', 'strict: gold', 'strict, new listings', 'first / second half',
                  'draws with a gain', '90% of the draws'])
    # ---- the plan log: flip picks against what you did
    realm = dict(m.r)
    book = ListingsBook(realm, minutes_of(m.saved_at))
    plans = _plan_flips(m, book)
    print('\nThe plan log: %d flip picks (the strategy is logged from 1.73); what you bought of the item within 12h of '
          'the plan, listed, and what those listings sold within 8h' % len(plans))
    tot = {}
    for p in plans:
        g = tot.setdefault((p['strategy'], 'also good' if p['extra'] else 'plan'), [0, 0, 0, 0, 0, 0])
        g[0] += 1
        g[1] += p['batch']
        g[2] += 1 if p['bought'] else 0
        g[3] += p['bought']
        g[4] += p['listed']
        g[5] += p['sold']
    table([[FLIP_NAME.get(s, s), part, n, b, done, bo, li, '%.0f' % so] for (s, part), (n, b, done, bo, li, so)
           in sorted(tot.items())],
          ['strategy', 'part', 'picks', 'units planned', 'bought', 'units bought', 'units listed', 'sold in 8h'])
    # ---- the newest ladder: what the rule says on it (no item busy from the ladders before)
    if moments:
        newest = moments[-1]['t']
        now = sorted(_flip_rows(series, moments[-1:], follow=False), key=lambda r: -r['score'])
        print('\nThe newest full ladder (%s): %d rows, gold %s, Expected %s' % (
            when(newest), len(now), money(sum(r['cost'] for r in now)), money(sum(r['expected'] for r in now))))
        table([[m.name(r['key'])[:30], FLIP_NAME[r['kind']] + (' (thin)' if r.get('thin') else ''),
                '%d up to %s' % (r['units'], money(r['top'])),
                money(r['sell']), 'now, 8h' if r['kind'] != 'dip' else 'wait ~%dh' % r['hours'],
                '%.0f%%' % (100 * (r.get('p24') or r['chance'])), money(r['expected']), money(r['worst']),
                money(r['cost'])] for r in now[:args.top]],
              ['item', 'strategy', 'buy', 'list at', 'when', 'Conf.', 'profit', 'worst', 'gold'])
    if not dump:
        print('\nNot read: the feed server\'s snapshot records of the last 30 days, which fill the hours no saved '
              'record covers (--feed-dump).')


# --------------------------------------------------------------------------- room (Picks' cap against your sales)

PICKS_WINDOW = 72 * 3600  # Picks reads 3 days of deep scans and of your sales
PICKS_SHARE_OF_BUYERS = 0.5  # trade/Picks.lua SHARE_OF_BUYERS until 1.39 (FRV-103 replaced the rate with the batch)
PICKS_OWN_MIN = 3  # your own record counts from 3 units sold in the window


def picks_buyers(m, key, now):
    """Buyers per day as Picks counts them (trade/picks/PassState.lua Demand): units gone at or under the cheapest auction
    still listed (soldLow) over intervals of at most 8h in the last 3 days, relist bursts capped, records before
    soldLow at 0.3 of what vanished. Returns (per day or None below 2h of intervals, trusted)"""
    since = now - PICKS_WINDOW
    bought = cover = 0.0
    intervals = auctions = 0
    prev_qty = None
    for rec in m.records(key):
        if rec['kind'] != 'r':
            continue
        gap = rec.get('gap')
        if rec['t'] and since < rec['t'] <= now and gap and 0 < gap <= CLEAN_GAP_MIN:
            cover += gap
            if not rec.get('unchanged'):
                sold = rec.get('sold') or 0
                units = rec.get('soldLow')
                if units is None:
                    units = sold * 0.3
                # relist burst: a big share of the listings gone while about as many came back (a merged record,
                # scans > 1, FRV-436, holds its units capped scan by scan already)
                if (rec.get('scans') or 1) == 1 and prev_qty and sold > 0.3 * prev_qty \
                        and (rec.get('new') or 0) >= 0.5 * sold:
                    units = min(units, 0.15 * prev_qty)
                if units > 0:
                    bought += units
                    intervals += buy_scans(rec)
                    auctions += rec.get('soldN') or 0
        prev_qty = rec.get('qty') or 0
    if cover < MIN_COVER_H * 60:
        return None, False
    return bought / cover * 1440, intervals >= 3 and auctions >= 5


def buy_scans(rec):
    """the scans with a buy a record with buyers stands for (FM.Buyers: intervals): a merged record's field 24
    (FRV-436), else 1"""
    if (rec.get('scans') or 1) > 1:
        return rec.get('buys') or 1
    return 1


def picks_circulation(m, key, now):
    """C/24h as the market table shows it (trade/calc/CraftRows.lua SoldLatest x 2): sold plus half the ambiguous units over
    intervals of at most 8h in the last 12h, or the last 3 days when 12h has under 2h of them"""
    for window in (12 * 3600, PICKS_WINDOW):
        sold = cover = 0.0
        for rec in m.records(key):
            gap = rec.get('gap')
            if rec['kind'] == 'r' and rec['t'] and now - window < rec['t'] <= now and gap and 0 < gap <= CLEAN_GAP_MIN:
                cover += gap
                if not rec.get('unchanged'):
                    sold += (rec.get('sold') or 0) + 0.5 * (rec.get('amb') or 0)
        if cover >= MIN_COVER_H * 60:
            return sold * 1440 / cover
    return None


def own_listings(m, now):
    """Your listings per item as Picks counts them (FM.OwnListings): each character's last auction list (running
    auctions) plus the posts after it that still run. Returns {key: {'list', 'posts', 'seen'}} and the newest list"""
    out, since, in_list, newest = {}, {}, {}, None

    def add(key, qty, field, seen):
        e = out.setdefault(key, {'list': 0, 'posts': 0, 'seen': seen})
        e[field] += qty
        e['seen'] = min(e['seen'], seen)

    for char, snap in (m.r.get('owned') or {}).items():
        if not isinstance(snap, dict) or not snap.get('t'):
            continue
        since[char] = snap['t']
        newest = max(newest or 0, snap['t'])
        aids = in_list.setdefault(char, set())
        for entry in (snap.get('list') or '').split(','):
            f = entry.split(':')  # aid:key:qty:buyout:status:left
            if len(f) < 6 or not f[0]:
                continue
            aids.add(f[0])
            left = b36(f[-1]) or 0
            if f[-2] != 's' and snap['t'] + (left if left > 0 else 86400) > now:
                add(':'.join(f[1:-4]), b36(f[-4]) or 1, 'list', snap['t'])
    for post in as_list(m.r.get('posts')):
        f = post.split(',')
        t = stamp_to_epoch(f[0])
        if not t or len(f) < 6 or now - t > 86400:
            continue
        list_t = since.get(f[1])
        after = list_t is None or t >= list_t - 60
        if after and len(f) > 7 and f[7] in in_list.get(f[1], ()):
            after = False  # a post of the same minute as the list, already in it
        if after and now < t + POST_HOURS.get(f[5], 24) * 3600:
            add(f[2], b36(f[3]) or 1, 'posts', t)
    return out, newest


def listed_spans(m, since, now):
    """Per item: the time its posts ran in the window (by their duration) and whether it is a commodity"""
    spans, kinds = {}, {}
    for post in as_list(m.r.get('posts')):
        f = post.split(',')
        t = stamp_to_epoch(f[0])
        if not t or len(f) < 6:
            continue
        end = min(t + POST_HOURS.get(f[5], 24) * 3600, now)
        if end > since and t < now:
            spans.setdefault(f[2], []).append((max(t, since), end))
            kinds[f[2]] = 'commodity' if len(f) > 6 and f[6] == 'c' else 'item'
    return spans, kinds


def span_hours(spans):
    """Hours covered by overlapping (start, end) spans"""
    total, cur = 0.0, None
    for a, b in sorted(spans):
        if cur and a <= cur[1]:
            cur[1] = max(cur[1], b)
        else:
            if cur:
                total += cur[1] - cur[0]
            cur = [a, b]
    if cur:
        total += cur[1] - cur[0]
    return total / 3600


def cmd_room(m, args):
    """Picks' room on the AH (FRV-55) against your own sales: your listings as Picks counts them, C/24h, the cap,
    and how many you really sold per day while you had the item listed (FRV-56)"""
    now = m.saved_at  # the data ends when the game saved it
    since = now - args.days * 86400
    pct = args.share if args.share is not None else (m.settings.get('tableCircPct') or 25)
    share = pct / 100.0
    listings, newest = own_listings(m, now)
    spans, kinds = listed_spans(m, since, now)
    names = {n: k for k, n in m.names.items()}
    sold, sold3, first_post = {}, {}, {}
    for line in as_list(m.r.get('invoices')):
        f = line.split(',')
        if len(f) < 7 or f[2] != 'seller':
            continue
        t, key = stamp_to_epoch(f[0]), names.get(fix_text(f[3]))
        if key and t and since <= t <= now:
            sold[key] = sold.get(key, 0) + (b36(f[5]) or 1)
    for post in as_list(m.r.get('posts')):
        f = post.split(',')
        t = stamp_to_epoch(f[0])
        if t and len(f) > 2 and now - PICKS_WINDOW < t <= now and (f[2] not in first_post or t < first_post[f[2]]):
            first_post[f[2]] = t
    # Picks' own rate until 1.39 counted each sale once (OwnSales in trade/Picks.lua, FRV-109): an osold line written again (the
    # same character, auction, units, price and nth; a sold row's line with its mail time only when an earlier line's
    # mail time is within 2 minutes of its own, FRV-118, an earlier one without a mail time within 61 minutes of it;
    # a line without a mail time until the mail time of the newest earlier one, else within 61 minutes of it) counts
    # nothing, nor does one without "s" of an auction that is in the newest list after all with more units than were
    # posted (the Profit tab's rule, Repeats in scan/worth/)
    posted, listed, logged = {}, {}, {}
    for post in as_list(m.r.get('posts')):
        f = post.split(',')
        if len(f) > 7 and f[7]:
            posted[f[7]] = b36(f[3]) or 1
    for snap in (m.r.get('owned') or {}).values():
        if isinstance(snap, dict):
            for entry in (snap.get('list') or '').split(','):
                f = entry.split(':')  # aid:key:qty:buyout:status:left
                if len(f) >= 6 and f[0]:
                    listed[f[0]] = listed.get(f[0], 0) + (b36(f[-4]) or 1)
    for e in as_list(m.r.get('events')):
        f = e.split(',')
        t = stamp_to_epoch(f[0])
        if len(f) > 4 and f[2] in ('osold', 'opart'):
            qty, counts = b36(f[4]) or 1, True
            aid = f[6] if len(f) > 6 else ''
            if f[2] == 'osold' and aid:
                shown = len(f) > 8 and f[8] == 's'
                ident = (f[1], aid, f[4], f[5] if len(f) > 5 else '', f[9] if len(f) > 9 else '')
                mail = stamp_to_epoch(f[10]) if len(f) > 10 else None
                refs = logged.get(ident)
                if refs and shown and mail:
                    again = any(abs(ref[1] - mail) <= 120 if ref[1] else (t or 0) <= ref[0] + 61 * 60 for ref in refs)
                elif refs:
                    ref = refs[-1]
                    again = not (shown and t and t > (ref[1] + 60 if ref[1] else ref[0] + 61 * 60))
                else:
                    again = False
                if again:
                    counts = False
                else:
                    logged.setdefault(ident, []).append((t or 0, mail))
                there = not shown and listed.get(aid)
                if there and (aid not in posted or qty + there > posted[aid]):
                    counts = False
            if counts and t and now - PICKS_WINDOW < t <= now:
                sold3[f[3]] = sold3.get(f[3], 0) + qty
    keys = set(spans) | set(listings)
    if args.items:
        keys = {k for q in args.items for k in m.find(q)[:1]}
    print('Room on the AH as Picks plans it (%d%% of C/24h), data saved %s; your auction lists last read %s ago'
          % (pct, when(now), ago(newest, now) if newest else 'never'))
    rows, shares = [], {'item': [], 'commodity': []}
    for key in keys:
        circ = picks_circulation(m, key, now)
        buyers, trusted = picks_buyers(m, key, now)
        e = listings.get(key) or {'list': 0, 'posts': 0, 'seen': None}
        cap = int(circ * share + 0.5) if circ is not None else None
        hours = span_hours(spans.get(key, []))
        pace = sold.get(key, 0) / (hours / 24) if hours >= 6 else None
        of_circ = pace / circ if pace is not None and circ else None
        if of_circ is not None and sold.get(key, 0) >= 5:
            shares[kinds.get(key, 'item')].append(of_circ)
        units3 = sold3.get(key, 0)
        # Picks' own rate: sales of 3 days over the time since your first post in them (at least 12h)
        own_rate = (units3 / max(43200, now - first_post.get(key, now - PICKS_WINDOW)) * 86400
                    if units3 >= PICKS_OWN_MIN else None)
        rows.append([m.name(key)[:28], kinds.get(key, '?'), '%d+%d' % (e['list'], e['posts']),
                     ago(e['seen'], now) if e['seen'] else '-', '%.0f' % circ if circ is not None else '-',
                     cap if cap is not None else '-', cap - e['list'] - e['posts'] if cap is not None else '-',
                     sold.get(key, 0), '%.0f' % hours, '%.1f' % pace if pace is not None else '-',
                     '%.0f%%' % (of_circ * 100) if of_circ is not None else '-',
                     ('%.0f' % (buyers * PICKS_SHARE_OF_BUYERS) + ('' if trusted else '?')) if buyers is not None else '-',
                     '%.1f' % own_rate if own_rate is not None else '-'])
    rows.sort(key=lambda r: (-r[7], r[0]))
    table(rows, ['item', 'kind', 'listed', 'seen', 'C/24h', 'cap', 'room', 'sold', 'listed h', 'sold/day',
                 'of C/24h', 'buyers/2', 'pace 3d'])
    print('  listed = your auction lists + posts since (seen = the oldest of them); sold = sale mails of the last %d '
          'days; sold/day = per day you had it listed (posts by their duration)' % args.days)
    print('  buyers/2 = the market rate Picks planned with until 1.39 (? = too few intervals to trust it); pace 3d = '
          'your own rate as Picks read it until 1.39 (sales of 3 days over the time since your first post in them); '
          'since 1.40 Picks sizes a batch from your proven listings (FRV-103)')
    for kind, values in shares.items():
        if values:
            values.sort()
            print('  %s: you sold %.0f%% of C/24h per day listed at the median (%.0f%% - %.0f%%, %d with 5+ sold)'
                  % ({'item': 'items', 'commodity': 'commodities'}[kind], values[len(values) // 2] * 100,
                     values[0] * 100, values[-1] * 100, len(values)))


# --------------------------------------------------------------------------- your listings (FRV-125)
# `listings`: every post's outcome, the backtest in gold of the Picks batch (1.40, FRV-103) and the ranges of its
# constants, measured again on the days the saved variables hold; the plan log (R.plans) against what sold. The port
# of the analysis behind the formula (FRV-111, FRV-115; the Confluence page "ForeverFreeMarket Picks: the formula"):
# https://envelopment.atlassian.net/wiki/spaces/~712020b06cd5a60c92413493fad43098103a66/pages/24182786
# ListingsBook is trade/Listings.lua's FM.ListingsRecord, rule for rule and in its minutes since EPOCH, so
# tests/tools/test_listings.py holds both to the same fixture (tests/fixtures/listings_cases.txt)

LST_WINDOW = 72 * 60       # minutes: your posts of the last 72 hours
LST_LONGEST = 24 * 60      # a 24h listing: posts this much before the window still run inside it
LST_SLACK = 15             # the clocks of mail stamps and list reads against the post's own
LST_EXPIRY_SLACK = 25      # an expiry mail of a commodity post goes out this close to the post's end
LST_PROVEN = 8 * 60        # "proven": what your listings sold within 8 hours of a post of yours
LST_GAP = 15               # nothing of yours listed for this long inside that time: your units ran out
LST_SAME_MAIL = 2          # a sold row's line written again: its mail goes out this close to the first one's
LST_ROW_LIFE = 60          # without its mail time: a sold row stays listed this long at most
LST_MAIL_LATE = 130        # a sale's mail is sent at most this long after the sale (FRV-1010)
LST_PACE_COVER = 120       # your own pace counts at least these listed minutes (FRV-638)
# commodity posts before it were logged by older versions (no auction ID): the report leaves them out
LST_COMMODITY_FROM = time.mktime((2026, 11, 19, 12, 0, 0, 0, 0, -1))


def _split_count(name):
    """'Cured Thick Hide (23)' -> ('Cured Thick Hide', 23); 'Insignia Cap' -> ('Insignia Cap', None)"""
    m = re.match(r'^(.*?) \((\d+)\)$', name)
    return (m.group(1), int(m.group(2))) if m else (name, None)


def _by_time(x):
    return (x['t'], x['i'])


def _row_again(rows, e):
    """whether a sold row's line tells of a sale an earlier line of its auction told already (RowAgain)"""
    same = rows.setdefault((e['qty'], e['buyout'], e['nth']), [])
    for was in same:
        if was['mail'] is not None and e['mail'] is not None:
            if abs(was['mail'] - e['mail']) <= LST_SAME_MAIL:
                return True
        elif e['t'] <= was['t'] + LST_ROW_LIFE:
            return True
    same.append(e)
    return False


def _give_mails(sales, mails):
    """each sale its mails, as many units as can be with one, the first sales first (GiveMails); sales = [{from, to,
    left}], mails = [{t, left}], both changed in place"""
    def find(sale, units, tried):
        for m in mails:
            if id(m) in tried or not sale['from'] <= m['t'] <= sale['to']:
                continue
            tried.add(id(m))
            got = min(units, m['left'])
            if got > 0:
                m['left'] -= got
            else:
                for had in m['given']:
                    got = find(had['sale'], min(units, had['units']), tried) if had['units'] > 0 else 0
                    if got > 0:
                        had['units'] -= got
                        break
            if got > 0:
                m['given'].append({'sale': sale, 'units': got})
                return got
        return 0

    for m in mails:
        m['given'] = []
    for sale in sales:
        while sale['left'] > 0:
            got = find(sale, sale['left'], set())
            if not got:
                break
            sale['left'] -= got


def _gone_early(by_aid, sales, post_of, words, up, looked, short, named):
    """The auctions merely gone from a list before they could run out, judged by their sale mails (GoneEarly, FRV-1157):
    their last line gets back = the units without a mail once a complete look into the mailbox (looked) came late enough,
    waits = True while it did not"""
    groups = {}

    def sale(e, units, start, to, weak=False):
        look = looked.get(e['char'])
        groups.setdefault((e['char'], e['key'], e['buyout']), []).append(
            {'e': e, 'i': e['i'], 'left': units, 'from': start - LST_SLACK, 'to': to, 'weak': weak,
             'due': look is not None and look >= to})

    for aid, lst in by_aid.items():
        post, word, rows, last = post_of.get(aid), words.get(aid), {}, None
        stack = post is not None and post['n'] > 1 and post['kind'] == 'c'
        for e in lst:
            t, prev = e['t'], e['prev'] if e['prev'] is not None else e['t'] - LST_MAIL_LATE
            if e['kind'] == 'opart':
                last = None
                sale(e, e['qty'], prev, t + LST_MAIL_LATE)
            elif e['shown']:
                last = None
                if not _row_again(rows, e):
                    mail = e['mail']
                    sale(e, e['qty'], prev if mail is None else max(prev, mail - LST_ROW_LIFE),
                         (t + LST_ROW_LIFE if mail is None else mail) + LST_SLACK)
            elif e['kind'] != 'osold':
                last = None  # cancelled or ended after all
            elif stack and e['qty'] > 1 and e['buyout'] != post['unit']:
                sale(e, e['qty'], prev, t + LST_MAIL_LATE)  # a purchase's entry
            else:
                last = e
        if last is not None and aid not in up:
            if word is not None and not stack and last['qty'] == 1:
                sale(last, 1, word, word + LST_MAIL_LATE)
            else:
                prev = last['prev'] if last['prev'] is not None else last['t'] - LST_MAIL_LATE
                sale(last, last['qty'], prev, last['t'] + LST_MAIL_LATE, True)
    for (char, key, unit), group in groups.items():
        mails = [{'t': x['t'], 'left': x['qty']} for x in sales.get(key, [])
                 if x['char'] == char and abs(x['total'] - x['qty'] * unit) <= 0.5]
        group.sort(key=lambda x: (not x['due'], x['weak'], x['to'], x['i']))
        _give_mails(group, mails)
        for x in group:
            if x['weak'] and x['left'] > 0:
                cut = short.get(char)
                if x['due'] and key in named and not (cut is not None and abs(cut - x['e']['t']) <= 1):
                    x['e']['back'] = x['left']
                else:
                    x['e']['waits'] = True


class ListingsBook:
    """Your listings and what each sold, at minute `now` (minutes since EPOCH): trade/Listings.lua. `since` = the
    first minute of the posts read (None: the AddOn's 72h window and the 24h before it). Each listing: i, t, finish,
    key, n, unit, hours, kind, aid, char, sold, times [(minute, units)], cancelled, cancels (of an item post: the
    minute of each cancelled piece), expired, open, waits (units of it count as sold only while their mail can still
    come). came_back: the auctions gone early that no mail tells a sale of,
    {auction ID: their last line, back = the units}"""

    def __init__(self, r, now, since=None, name_of=None):
        self.now = now
        since = now - LST_WINDOW - LST_LONGEST if since is None else since
        raw_names = r.get('names') or {}
        name_of = name_of or (lambda key: raw_names.get(key) or 'item:%s' % key)
        posts, by_key, names = [], {}, {}
        for i, line in enumerate(as_list(r.get('posts')), start=1):
            f = str(line).split(',')
            t = b36(f[0]) if f else None
            kind = f[6] if len(f) > 6 else None
            if t is not None and since < t <= now and len(f) > 2 and kind in ('i', 'c'):
                hours = POST_HOURS.get(f[5] if len(f) > 5 else '', 24)
                L = {'i': i, 't': t, 'char': f[1], 'key': f[2], 'n': b36(f[3]) or 1, 'unit': b36(f[4]) or 0,
                     'hours': hours, 'kind': kind, 'aid': f[7] if len(f) > 7 and f[7] else None, 'finish': t + hours * 60,
                     'sold': 0, 'times': [], 'cancelled': 0, 'cancels': [], 'expired': 0, 'open': False, 'waits': False}
                posts.append(L)
                by_key.setdefault(L['key'], []).append(L)
                names.setdefault(L['key'], name_of(L['key']))
        posts.sort(key=_by_time)
        key_of = {name: key for key, name in names.items()}
        longest = sorted(names.values(), key=len, reverse=True)

        def key_of_name(name):
            if not isinstance(name, str):
                return None
            if name in key_of:
                return key_of[name]
            for n in longest:
                if name[:len(n) + 1] == n + ' ':
                    return key_of[n]
            return None

        sales = {}
        for i, line in enumerate(as_list(r.get('invoices')), start=1):
            f = str(line).split(',')
            t = b36(f[0]) if f else None
            if len(f) > 2 and f[2] == 'seller' and t is not None and t > since - LST_SLACK:
                key = key_of_name(f[3] if len(f) > 3 else None)
                if key:
                    sales.setdefault(key, []).append({'i': i, 't': t, 'char': f[1],
                                                      'qty': (b36(f[5]) if len(f) > 5 else None) or 1,
                                                      'total': (b36(f[6]) if len(f) > 6 else None) or 0})
        for lst in sales.values():
            lst.sort(key=_by_time)
        # the units of each auction in its character's newest list, and the units each auction was posted with
        # (running: the one unit auctions a list shows as still up, for the AH's word that one sold, FRV-638; up: all of
        # them; short: the minute of a list that came incomplete)
        in_list, posted, looked, running, up, short = {}, {}, {}, {}, set(), {}
        for char, snap in (r.get('owned') or {}).items():
            if isinstance(snap, dict) and isinstance(snap.get('list'), str):
                read = (snap['t'] - EPOCH) // 60 if isinstance(snap.get('t'), (int, float)) else 0
                if snap.get('full') == 0:
                    short[char] = read
                for entry in [x for x in snap['list'].split(',') if x]:
                    f = entry.split(':')
                    if len(f) >= 6:
                        qty = b36(f[-4]) or 1
                        if f[-2] != 's':
                            up.add(f[0])
                        in_list[f[0]] = in_list.get(f[0], 0) + qty
                        if qty == 1 and f[-2] != 's':
                            running[f[0]] = {'key': ':'.join(f[1:-4]), 'buyout': b36(f[-3]) or 0, 'read': read}
            if isinstance(snap, dict) and isinstance(snap.get('t'), (int, float)):
                looked[char] = (snap['t'] - EPOCH) / 60
        post_of = {}
        for L in posts:
            if L['aid']:
                posted[L['aid']], post_of[L['aid']] = L['n'], L
                if L['kind'] == 'i' and L['aid'] not in in_list:
                    running[L['aid']] = {'key': L['key'], 'buyout': L['unit'], 'read': L['t']}
        events, by_aid, expiries, notices = {}, {}, {}, []
        for i, line in enumerate(as_list(r.get('events')), start=1):
            f = str(line).split(',')
            t = b36(f[0]) if f else None
            kind = f[2] if len(f) > 2 else None
            if t is None or t <= since:
                continue
            if kind in ('osold', 'opart', 'ocancel', 'ogone', 'oexpire'):
                e = {'i': i, 't': t, 'char': f[1], 'kind': kind, 'key': f[3] if len(f) > 3 else None,
                     'qty': (b36(f[4]) if len(f) > 4 else None) or 1, 'buyout': (b36(f[5]) if len(f) > 5 else None) or 0,
                     'aid': f[6] if len(f) > 6 and f[6] else None, 'prev': b36(f[7]) if len(f) > 7 else None,
                     'shown': kind == 'osold' and len(f) > 8 and f[8] == 's', 'nth': f[9] if len(f) > 9 else '',
                     'mail': b36(f[10]) if len(f) > 10 else None}
                # an auction merely gone from a list that is in the newest one after all was not sold (FRV-109)
                there = kind == 'osold' and (f[8] if len(f) > 8 else None) != 's' and e['aid'] and in_list.get(e['aid'])
                if there and (e['aid'] not in posted or e['qty'] + there > posted[e['aid']]):
                    e['key'] = None
                if e['key'] and e['key'] in by_key:
                    events.setdefault(e['key'], []).append(e)
                    if e['aid']:
                        by_aid.setdefault(e['aid'], []).append(e)
            elif kind == 'mexpired' and len(f) > 3 and f[3]:
                name, count = _split_count(f[3])
                key = key_of_name(name)
                if key:
                    expiries.setdefault(key, []).append({'t': t, 'char': f[1], 'qty': count or 1})
            elif kind == 'nsold' and len(f) > 4 and f[4]:
                notices.append({'i': i, 't': t, 'char': f[1], 'aid': f[4]})
        # an auction the AH said sold that no line of a list read tells about yet: sold at that minute (FRV-638)
        words = {}
        for notice in notices:
            row = running.get(notice['aid'])
            words[notice['aid']] = notice['t']
            if row and row['key'] in by_key and notice['aid'] not in by_aid and notice['t'] >= row['read']:
                e = {'i': notice['i'], 't': notice['t'], 'char': notice['char'], 'kind': 'osold', 'key': row['key'],
                     'qty': 1, 'buyout': row['buyout'], 'aid': notice['aid'], 'prev': notice['t'], 'shown': False,
                     'nth': '', 'mail': None}
                events.setdefault(row['key'], []).append(e)
                by_aid[notice['aid']] = [e]
        for lst in list(events.values()) + list(by_aid.values()):
            lst.sort(key=_by_time)
        # each character's last complete look into the mailbox (R.mailboxFull, seconds)
        mail_read = {char: (t - EPOCH) / 60 for char, t in (r.get('mailboxFull') or {}).items()
                     if isinstance(t, (int, float))}
        named = {key for key, name in names.items() if name != 'item:%s' % key or raw_names.get(key)}
        _gone_early(by_aid, sales, post_of, words, up, mail_read, short, named)
        self.came_back = {aid: e for aid, lst in by_aid.items() for e in lst if e.get('back')}
        self._items(posts, sales, events, now)
        self.looked = looked   # the minute each character's auction list was last read
        self._commodities(posts, by_aid, expiries, looked)
        for L in posts:
            L['times'].sort(key=lambda m: m[0])
        self.listings, self.by_key = posts, by_key
        self._proven = {}

    @staticmethod
    def _mid(e):
        return ((e['prev'] if e['prev'] is not None else e['t']) + e['t']) / 2

    def _items(self, posts, sales, events, now):
        used = set()
        for L in posts:
            if L['kind'] != 'i':
                continue
            for s in sales.get(L['key'], []):
                if L['sold'] >= L['n']:
                    break
                if id(s) not in used and s['qty'] == 1 and abs(s['total'] - L['unit']) <= 0.5 \
                        and L['t'] - LST_SLACK <= s['t'] <= L['finish'] + LST_SLACK:
                    used.add(id(s))
                    L['sold'] += 1
                    L['times'].append((s['t'], 1))
        aid_used = set()
        waiting = {e['aid'] for lst in events.values() for e in lst if e.get('waits')}
        for L in posts:
            if L['kind'] != 'i':
                continue
            sold_list, cancels, seen = [], [], set()
            for e in events.get(L['key'], []):
                prev = e['prev'] if e['prev'] is not None else e['t']
                if e['aid'] and e['aid'] not in aid_used and e['buyout'] == L['unit'] and e['t'] >= L['t'] - LST_SLACK \
                        and prev <= L['finish'] + LST_SLACK:
                    if e['kind'] == 'ocancel' or e.get('back'):
                        cancels.append(e)
                    elif e['kind'] == 'osold' and e['aid'] not in self.came_back and e['aid'] not in seen \
                            and len(sold_list) < L['n']:
                        seen.add(e['aid'])
                        sold_list.append(e)
            for e in sold_list:
                aid_used.add(e['aid'])
            extra = len(sold_list) - L['sold']
            if extra > 0:
                for e in sold_list[len(sold_list) - extra:]:
                    L['times'].append((self._mid(e), 1))
                L['sold'] += extra
                L['waits'] = any(e['aid'] in waiting for e in sold_list)
            rest = L['n'] - L['sold']
            cancel_aids = set()
            for e in cancels:
                if e['aid'] not in cancel_aids and rest > 0:
                    cancel_aids.add(e['aid'])
                    aid_used.add(e['aid'])
                    L['cancelled'] += 1
                    rest -= 1
                    L['cancels'].append(self._mid(e) if e.get('back') else e['t'])
            if L['cancels'] and rest <= 0:
                # the last unit was cancelled, came back or was sold then; with units left the post runs on (FRV-1170)
                L['finish'] = min(L['finish'], max(L['cancels'] + [t for t, _ in L['times']]))
            if rest > 0:
                if now < L['finish']:
                    L['open'] = True
                else:
                    L['expired'] = rest

    @staticmethod
    def _own_lines(L, evs):
        """what a commodity post's own lines tell (OwnLines); parts: what the lists saw sell (opart and the sold rows,
        each once)"""
        own = {'parts': [], 'buys': [], 'part_sum': 0, 'buy_sum': 0, 'cancel': None, 'gone': None, 'back': None}
        rows = {}
        for e in evs:
            if e.get('back'):
                own['back'] = e
            elif e['kind'] == 'opart' or (e['shown'] and not _row_again(rows, e)):
                own['parts'].append(e)
                own['part_sum'] += e['qty']
            elif e['kind'] == 'osold' and not e['shown'] and (e['qty'] == 1 or e['buyout'] != L['unit']):
                own['buys'].append(e)
                own['buy_sum'] += e['qty']
            elif e['kind'] == 'ocancel' and own['cancel'] is None:
                own['cancel'] = e
            if e.get('waits'):
                L['waits'] = True
            if e['kind'] in ('ogone', 'oexpire'):
                own['gone'] = e
        return own

    @staticmethod
    def _expiry_mails(posts, lines, expiries):
        """the expiry mail of each commodity post's end, {the post's line number: mail}, each mail once: one of the post's
        character whose count its own lines leave unsold, the posts whose gone line has that count first (ExpiryMails,
        FRV-915)"""
        mail_of, used = {}, set()
        for same_count in (True, False):
            for L in posts:
                own = lines.get(L['i'])
                if not own or own['cancel'] or own['back'] or L['i'] in mail_of:
                    continue
                best, gap = None, None
                for mail in expiries.get(L['key'], []):
                    if (id(mail) not in used and mail['char'] == L['char'] and mail['qty'] <= L['n'] - own['part_sum']
                            and (not same_count or own['gone'] and own['gone']['qty'] == mail['qty'])):
                        d = abs(mail['t'] - L['finish'])
                        if d <= LST_EXPIRY_SLACK and (gap is None or d < gap):
                            best, gap = mail, d
                if best:
                    mail_of[L['i']] = best
                    used.add(id(best))
        return mail_of

    def _commodities(self, posts, by_aid, expiries, looked):
        lines = {L['i']: self._own_lines(L, by_aid.get(L['aid'], []) if L['aid'] else [])
                 for L in posts if L['kind'] == 'c'}
        mail_of = self._expiry_mails(posts, lines, expiries)
        for L in posts:
            if L['kind'] != 'c':
                continue
            own = lines[L['i']]
            cancel, back, gone, part_sum, buy_sum = (own[k] for k in ('cancel', 'back', 'gone', 'part_sum', 'buy_sum'))
            returned = None
            if cancel:
                returned = min(L['n'], cancel['qty'])
                L['cancelled'] = returned
                L['finish'] = cancel['t']
            elif back:
                returned = min(L['n'], back['back'])
                L['cancelled'] = returned
                L['finish'] = min(L['finish'], self._mid(back))
            elif L['i'] in mail_of:
                returned = mail_of[L['i']]['qty']
                L['expired'] = returned
            elif gone:
                returned = min(L['n'], gone['qty'])
                L['expired'] = returned
            if returned is not None:
                L['sold'] = L['n'] - returned
            elif looked.get(L['char'], -math.inf) < L['finish']:
                L['sold'] = min(L['n'], max(part_sum, buy_sum))
                L['open'] = L['sold'] < L['n']
            else:
                L['sold'] = L['n']
            left = L['sold']
            for e in (own['parts'] if part_sum >= buy_sum else own['buys']):
                q = min(e['qty'], left)
                if q > 0:
                    L['times'].append((self._mid(e), q))
                    left -= q

    # ---- the questions Picks asks (trade/Listings.lua)
    @staticmethod
    def sold_before(L, t):
        if t <= L['t']:
            return 0
        if t >= L['finish']:
            return L['sold']
        known = done = 0
        for m, q in L['times']:
            known += q
            if m <= t:
                done += q
        rest = L['sold'] - known
        if rest > 0:
            done += rest * (t - L['t']) / max(1, L['finish'] - L['t'])
        return done

    def listed(self, key, t):
        return sum(L['n'] - self.sold_before(L, t) - sum(m <= t for m in L['cancels'])
                   for L in self.by_key.get(key, []) if L['t'] < t < L['finish'])

    def listed_minutes(self, key, a, b):
        spans = []
        for L in self.by_key.get(key, []):
            s, e = max(L['t'], a), min(L['finish'], b)
            if L['sold'] >= L['n'] and L['times']:
                e = min(e, L['times'][-1][0])
            if e > s:
                spans.append((s, e))
        spans.sort()
        total, cur = 0, None
        for s, e in spans:
            if cur and s <= cur[1]:
                cur[1] = max(cur[1], e)
            else:
                if cur:
                    total += cur[1] - cur[0]
                cur = [s, e]
        if cur:
            total += cur[1] - cur[0]
        return total

    def sold_in(self, key, a, b):
        return sum(self.sold_before(L, b) - self.sold_before(L, a) for L in self.by_key.get(key, []))

    def proven(self, key, at=None):
        """{proven, ranOut, at, sold72, pace} at minute `at` (default: now): the most of your units of the key sold
        within (p.t, min(p.t + 8h, at)] over your posts p of the 72h before it; pace: the units sold in those 72h a day,
        over the minutes the item was listed, at least LST_PACE_COVER (None without a sale, FRV-638)"""
        now = self.now if at is None else at
        if at is None and key in self._proven:
            return self._proven[key]
        got = {'proven': 0, 'ranOut': False, 'at': None, 'sold72': 0, 'pace': None}
        if key in self.by_key:
            got['sold72'] = self.sold_in(key, now - LST_WINDOW, now)
            if got['sold72'] > 0:
                listed = self.listed_minutes(key, now - LST_WINDOW, now)
                got['pace'] = got['sold72'] / max(LST_PACE_COVER, listed) * 1440
            for L in self.by_key[key]:
                if now - LST_WINDOW <= L['t'] < now:
                    a, b = L['t'], min(L['t'] + LST_PROVEN, now)
                    s = self.sold_in(key, a, b)
                    if s > got['proven'] + 1e-9:
                        got['proven'], got['at'] = s, a
                        got['ranOut'] = self.listed(key, b - 1) < 0.5 or self.listed_minutes(key, a, b) < (b - a) - LST_GAP
        if at is None:
            self._proven[key] = got
        return got


def minutes_of(epoch):
    return (epoch - EPOCH) / 60


def epoch_of(minutes):
    return EPOCH + minutes * 60

class MarketAt:
    """One item's deep records up to the epoch t, as the AddOn could know the market then (FRV-111 signals.At)"""

    def __init__(self, recs, t):
        times = [x['t'] for x in recs]
        self.t = t
        self.recs = recs[:bisect.bisect_right(times, t)]
        self.last = self.recs[-1] if self.recs else None

    def window(self, hours):
        since = self.t - hours * 3600
        return [x for x in self.recs if x['t'] > since]

    def history_hours(self):
        return (self.t - self.recs[0]['t']) / 3600 if self.recs else 0

    def price(self, rec=None):
        rec = rec or self.last
        return (rec.get('minOther') or rec.get('min')) if rec else None

    def circ12(self, hours):
        sold = cover = 0.0
        for x in self.window(hours):
            gap = x.get('gap')
            if gap and 0 < gap <= CLEAN_GAP_MIN:
                cover += gap
                if not x.get('unchanged'):
                    sold += (x.get('sold') or 0) + 0.5 * (x.get('amb') or 0)
        return (sold * 720 / cover) if cover >= MIN_COVER_H * 60 else None

    def c24(self):
        rate = self.circ12(12)
        if rate is None:
            rate = self.circ12(72)
        return rate * 2 if rate is not None else None

    def demand(self, hours=72):
        """trade/picks/PassState.lua Demand: buyers per day from soldLow, relist bursts capped"""
        bought = cover = 0.0
        intervals = auctions = 0
        prev_qty = None
        since = self.t - hours * 3600
        for x in self.recs:
            if x['t'] > since:
                gap = x.get('gap')
                if gap and 0 < gap <= CLEAN_GAP_MIN:
                    cover += gap
                    if not x.get('unchanged'):
                        sold = x.get('sold') or 0
                        units = x.get('soldLow')
                        if units is None:
                            units = sold * 0.3
                        # a merged record (scans > 1, FRV-436) holds its units capped scan by scan already
                        if (x.get('scans') or 1) == 1 and prev_qty and sold > 0.3 * prev_qty \
                                and (x.get('new') or 0) >= 0.5 * sold:
                            units = min(units, 0.15 * prev_qty)
                        if units > 0:
                            bought += units
                            intervals += buy_scans(x)
                            auctions += x.get('soldN') or 0
            prev_qty = x.get('qty') or 0
        if cover < MIN_COVER_H * 60:
            return None, False
        return bought / cover * 1440, intervals >= 3 and auctions >= 5


# the Picks batch (trade/picks/PassState.lua Batch): items, commodities. An item since 1.228 (FRV-956): a first batch of its buyers
# of 8h (first), at most `most` and at least 1; one that ran out grows by `twice` while that is at most `half` of the
# buyers of 8h, else by `grow`
LST_RULE = {'i': dict(first=1.0, most=10, twice=2, half=0.5, grow=1.25, hold=0.75, lo=0.5, hi=1.0, hi_at=4.0, units=100),
            'c': dict(first=0.06, most=None, twice=None, half=None, grow=1.25, hold=0.75, lo=0.5, hi=2.0, hi_at=4.0,
                      units=200)}
LST_VIEWS = ('cut', 'none', 'mid', 'curve')
LST_AGE_EDGES = [0, 0.25, 0.5, 1, 2, 4, 8]


def _listing_rows(m, book, settings, older=(), at_post=False):
    """Every listing with the market at its post, its cost, its 8h deposit and its proven record (FRV-115 b0). The
    AddOn keeps an item's deep records 72h (FM.LIMITS.detailHours): older copies of the saved variables (`older`,
    newest first) add the records they still had from before the main file's first one, as the analysis did. A post
    without 10 hours of records before it is left out. at_post (confidence): it has a row too, and a craft made after the
    post tells no cost, only the ones before it do"""
    r = m.r
    recs_of = {}

    def recs(key):
        if key not in recs_of:
            out = [x for x in m.records(key) if x['kind'] == 'r' and x['t']]
            first = out[0]['t'] if out else math.inf
            for om in older:
                extra = [x for x in om.records(key) if x['kind'] == 'r' and x['t'] and x['t'] < first - 30]
                if extra:
                    out = extra + out
                    first = out[0]['t']
            recs_of[key] = out
        return recs_of[key]

    # the craft log: the materials' basis per unit made, a material over 2.5 times its usual basis set to it (FRV-112)
    crafts = []
    for line in as_list(r.get('crafts')):
        f = str(line).split(',')
        if len(f) < 3:
            continue
        mats = []
        for part in (f[6].split('/') if len(f) > 6 and f[6] else []):
            b = part.split(':')
            if len(b) >= 3:
                mats.append((b[0], int(b[1] or 0), int(b[2]) if b[2] else None))
        crafts.append((int(f[0]), f[1], int(f[2] or 0), mats))
    per_mat = {}
    for _, _, _, mats in crafts:
        for key, units, copper in mats:
            if copper is not None and units:
                per_mat.setdefault(key, []).append(copper / units)
    med = {k: statistics.median(v) for k, v in per_mat.items()}
    craft_lines = {}
    for t, key, units, mats in crafts:
        if not units or any(c is None or not u for _, u, c in mats):
            continue
        total = 0.0
        for k, u, c in mats:
            per = c / u
            total += (med[k] if per > 2.5 * med[k] else per) * u
        craft_lines.setdefault(key, []).append((t, total / units, units))
    buys = []
    for line in as_list(r.get('buys')):
        f = str(line).split(',')
        if len(f) >= 4:
            buys.append((int(f[0]), f[1], int(f[2]), int(f[3])))
    vendor = _vendor_prices(r)
    recipes = _recipes(m)

    def mat_price(key, t):
        v = vendor.get(key)
        ah = MarketAt(recs(key), t).price()
        return v if v is not None and (ah is None or v <= ah) else ah

    def cost_of(key, t):
        lines = craft_lines.get(key)
        if lines:
            near = [(c, u) for ct, c, u in lines if t - 48 * 3600 <= ct <= t + 900]
            if not near and at_post:
                near = [(c, u) for _, c, u in sorted(line for line in lines if line[0] <= t)[-1:]]
            elif not near:
                near = [(c, u) for _, c, u in lines]
        if lines and near:
            return sum(c * u for c, u in near) / sum(u for _, u in near), 'craft'
        mine = [b for b in buys if b[1] == key and b[0] <= t + 900]
        if mine:
            near = [b for b in mine if b[0] >= t - 72 * 3600] or mine
            return sum(b[3] for b in near) / sum(b[2] for b in near), 'bought'
        if key in vendor:
            return vendor[key], 'vendor'
        rc = recipes.get(key)
        if rc:
            total = 0.0
            for mk, n in rc['mats']:
                p = mat_price(mk, t)
                if p is None:
                    return None, 'none'
                total += p * n
            return total / rc['makes'], 'recipe'
        return None, 'none'

    # the 8h deposit of a unit: your sale mails' median, the measured one, else the median share of the price
    dep_mail = {}
    names = r.get('names') or {}
    key_of = {v: k for k, v in names.items()}
    for line in as_list(r.get('invoices')):
        f = str(line).split(',')
        if len(f) > 8 and f[2] == 'seller' and f[3] in key_of:
            qty, dep = b36(f[5]) or 1, b36(f[8]) or 0
            if dep:
                dep_mail.setdefault(key_of[f[3]], []).append(dep / qty)
    dep_mail = {k: statistics.median(v) for k, v in dep_mail.items()}
    dep_meas = {}
    for k, e in (r.get('deposits') or {}).items():
        d2 = e.get(2) if isinstance(e, dict) else (e[1] if isinstance(e, list) and len(e) > 1 else None)
        v = d2.get(1) if isinstance(d2, dict) else (d2[0] if isinstance(d2, list) and d2 else None)
        if isinstance(v, (int, float)) and v > 0:
            dep_meas[str(k)] = v

    rows = []
    for L in book.listings:
        t = epoch_of(L['t'])
        if L['kind'] == 'c' and t < LST_COMMODITY_FROM:
            continue
        at = MarketAt(recs(L['key']), t - 60)
        if not at_post and (not at.last or at.history_hours() < 10):
            continue
        last = at.last or {}
        buyers, trusted = at.demand()
        p = book.proven(L['key'], at=L['t'])
        row = dict(L)
        row.update({'name': m.name(L['key']), 'tE': t, 'buyers': buyers, 'trusted': trusted, 'c24': at.c24(),
                    'others': (last.get('qty') or 0) - (last.get('own') or 0),
                    'listed': book.listed(L['key'], L['t'] - 1), 'depth': p['proven'], 'depth_out': p['ranOut'],
                    'h_times': [((mm - L['t']) / 60, q) for mm, q in L['times']]})
        row['cost'], row['cost_src'] = cost_of(L['key'], t)
        rows.append(row)
    shares = {'i': [], 'c': []}
    for row in rows:
        if row['key'] in dep_mail and row['unit']:
            shares[row['kind']].append(dep_mail[row['key']] / row['unit'])
    kind_share = {k: (statistics.median(v) if v else 0.04) for k, v in shares.items()}
    for row in rows:
        if row['key'] in dep_mail:
            row['dep8'], row['dep_src'] = dep_mail[row['key']], 'mail'
        elif row['key'] in dep_meas:
            row['dep8'], row['dep_src'] = dep_meas[row['key']], 'measured'
        else:
            row['dep8'], row['dep_src'] = kind_share[row['kind']] * row['unit'], 'share'
        row['net'] = row['unit'] * (1 - AH_CUT)
        row['margin'] = row['net'] - row['cost'] if row['cost'] is not None else None
        known = sum(q for _, q in row['h_times'])
        row['tau'] = (max(h for h, _ in row['h_times']) if row['sold'] >= row['n'] and row['h_times']
                      and known >= 0.9 * row['sold'] else None)
    return rows


def _hours_of_buyers(tau, curve):
    tot, prev = 0.0, 0.0
    for edge, share in curve:
        if tau <= prev:
            break
        tot += (min(tau, edge) - prev) * share
        prev = edge
    return tot


def _age_curve(rs):
    """the share of the average buyer rate a listing gets, by its age (FRV-111 a2b)"""
    out = []
    for a, b in zip(LST_AGE_EDGES, LST_AGE_EDGES[1:]):
        num = den = 0.0
        for x in rs:
            times = sorted(h for h, q in x['h_times'] for _ in range(int(q)))
            sold_out = x['sold'] >= x['n']
            last = times[-1] if sold_out and times else 8
            if sold_out and times:
                times = times[:-1]
            hi = min(b, last)
            if hi > a:
                den += x['buyers'] / 24 * (hi - a)
            num += sum(1 for h in times if a < h <= b)
        out.append((b, num / den if den else 0.0))
    return out


def _episodes(rows):
    """your posts of one item within 8h of the first of them, 8h listings (FRV-115 b1): N listed, S sold, the margin and
    the deposit by units, and the demand D under four views (cut, none, curve, mid)"""
    def timed(x):
        return x['sold'] == 0 or sum(q for _, q in x['h_times']) >= 0.9 * x['sold']
    closed = [x for x in rows if not x['open'] and not x['cancelled'] and x['hours'] == 8]
    curve = {'i': _age_curve([x for x in closed if x['kind'] == 'i' and x['buyers']]),
             'c': _age_curve([x for x in closed if x['kind'] == 'c' and x['buyers'] and timed(x)])}
    h8 = {k: _hours_of_buyers(8, curve[k]) for k in curve}
    eight = sorted([x for x in rows if x['hours'] == 8], key=lambda x: (x['key'], x['t']))
    eps = []
    i = 0
    while i < len(eight):
        first = eight[i]
        group = [first]
        j = i + 1
        while j < len(eight) and eight[j]['key'] == first['key'] and eight[j]['t'] <= first['t'] + 8 * 60:
            group.append(eight[j])
            j += 1
        i = j
        if any(x['open'] or x['cancelled'] for x in group):
            continue
        N, S = sum(x['n'] for x in group), sum(x['sold'] for x in group)
        e = {'key': first['key'], 'name': first['name'], 'kind': first['kind'], 't': first['tE'], 'posts': group,
             'N': N, 'S': S, 'first': first, 'listed0': first['listed'], 'exact': any(x['sold'] < x['n'] for x in group)}
        e['unit'] = sum(x['unit'] * x['n'] for x in group) / N
        e['dep'] = sum(x['dep8'] * x['n'] for x in group) / N
        costs = [x for x in group if x['margin'] is not None]
        e['margin'] = sum(x['margin'] * x['n'] for x in costs) / sum(x['n'] for x in costs) if costs else None
        if e['margin'] is not None and abs(e['margin']) > 3 * e['unit']:
            e['margin'] = None  # a recipe that does not fit the item
        if e['exact']:
            e['D'] = {v: S for v in LST_VIEWS}
        else:
            k = first['kind']
            cur = None
            if all(x['tau'] is not None for x in group):
                expo = sum(_hours_of_buyers(max(x['tau'], 5 / 60), curve[k]) for x in group)
                cur = max(N, N * h8[k] / expo) if expo > 0 else N
            e['D'] = {'cut': N, 'none': N, 'curve': cur if cur is not None else N,
                      'mid': math.sqrt(N * cur) if cur is not None else N}
        eps.append(e)
    return eps, curve, h8


def _cost(e):
    return e['unit'] * (1 - AH_CUT) - e['margin']


def _profit_rule(settings):
    """the Picks row's Profit (trade/picks/Base.lua FM.PicksProfit, FRV-126): the % of a unit's cost and / or the amount
    of the whole pick (FRV-635; per unit until 1.171), with both checked 'either' (the lower minimum, the default) or 'both' (the higher); 10% alone by default"""
    settings = settings or {}
    amount_on = settings.get('tableProfitManual') is True
    pct_on = settings.get('tableProfitPctOn') is not False or not amount_on
    pct = min(999, max(0, int(settings.get('tableProfitPct', 10) or 0))) if pct_on else None
    amount = max(0, int(settings.get('tableProfitAmount', 10000) or 0)) if amount_on else None
    logic = ('both' if settings.get('tableProfitLogic') == 'both' else 'either') if pct_on and amount_on else None
    return {'pct': pct, 'amount': amount, 'logic': logic}


def _min_profit(e, profit, units=None):
    """whether `units` of the episode's item earn the Profit of the Picks row (trade/picks/Base.lua FM.PickEarns, FRV-635):
    the % per unit, the amount on all of them; units None: not sized yet, the amount then needs a profit only"""
    by_pct = profit['pct'] is None or e['margin'] >= profit['pct'] / 100 * max(0, _cost(e))
    by_amount = True
    if profit['amount'] is not None:
        by_amount = e['margin'] > 0 if units is None else e['margin'] * units >= profit['amount'] - 1e-6
    if profit['pct'] is not None and profit['amount'] is not None and profit['logic'] != 'both':
        return by_pct or by_amount
    return by_pct and by_amount


def _rule(params, room, first_share, profit):
    """the batch limit at the episode's first post (trade/picks/PassState.lua Batch, before what you list), 0 = no pick"""
    def rule(e):
        x = e['first']
        k = LST_RULE[x['kind']] if params is None else params[x['kind']]
        if not _min_profit(e, profit):
            return 0.0
        rho = e['margin'] / e['dep'] if e['dep'] > 0 else 99.0
        b8 = x['buyers'] * 8 / 24 if x['buyers'] and x['trusted'] else None
        first = False
        if x['depth'] > 0:
            base = (k['grow'] if x['depth_out'] else k['hold']) * x['depth']
            if x['depth_out'] and b8 and k['twice']:
                base = max(base, min(k['twice'] * x['depth'], k['half'] * b8))
        elif b8:
            base = k['first'] * b8
            if k['most']:
                base = max(1.0, min(base, k['most']))
            first = True
        else:
            return 0.0
        eco = k['lo'] if rho < 1 else (k['hi'] if rho >= k['hi_at'] else 1.0)
        lim = base * eco
        if x['c24']:
            lim = min(lim, int(room * x['c24'] + 0.5))
            if first and x['kind'] == 'c':
                lim = min(lim, first_share * x['c24'])
        if k.get('units'):
            lim = min(lim, k['units'])
        # the amount is of the pick's units (FRV-635): the ones it lists next to yours, as _gold counts them
        if not _min_profit(e, profit, max(0.0, math.floor(lim - e['listed0'] + 1e-9))):
            return 0.0
        return lim
    return rule


def _as_listed(e):
    return e['N'] + e['listed0']


def _gold(es, rule, view):
    t = {'L': 0.0, 'S': 0.0, 'U': 0.0, 'profit': 0.0, 'dep': 0.0}
    for e in es:
        L = max(0.0, math.floor(rule(e) - e['listed0'] + 1e-9))
        if view == 'cut':
            L = min(e['N'], L)
        S = min(e['D'][view], L)
        t['L'] += L
        t['S'] += S
        t['U'] += L - S
        t['profit'] += S * e['margin']
        t['dep'] += (L - S) * e['dep']
    t['net'] = t['profit'] - t['dep']
    return t


def _plans(m, book, last):
    """the plan log (R.plans) against what was listed and sold of each pick's item after its plan"""
    plans = {}
    for line in as_list(m.r.get('plans')):
        f = str(line).split(',')
        # a line marked "e" is a pick whose amount you set in the table (1.47, FRV-154): your number, not the
        # formula's, so it is left out; the plan's own line of that pick is in the log too. "r" (1.57, FRV-188): a pick
        # planned around your amounts (a plan made again after an edit, or one keeping your set picks), also left out
        if len(f) > 9 and ('e' in f[9] or 'r' in f[9]):
            continue
        if len(f) >= 9:
            plans.setdefault(b36(f[0]), []).append({'char': f[1], 'key': f[2], 'kind': f[3], 'batch': int(f[4] or 0),
                                                    'invest': int(f[5] or 0), 'expected': int(f[6] or 0),
                                                    'conf': int(f[7] or 0), 'rank': int(f[8] or 0),
                                                    'extra': len(f) > 9 and f[9] == 'x', 'formula': plan_formula(f),
                                                    'hours': plan_hours(f), 'price': plan_price(f)[0],
                                                    'listing': plan_price(f)[1]})
    if not plans:
        print('\nThe plan log is empty: Picks logs every plan since 1.40 (FRV-103).')
        return
    rows, tot = [], {}
    for t in sorted(plans):
        for p in sorted(plans[t], key=lambda p: p['rank']):
            # your posts of its item within 12h after the plan, and what each sold within the pick's length, 2h or 8h
            posts = [L for L in book.by_key.get(p['key'], []) if t <= L['t'] < t + 12 * 60]
            listed = sum(L['n'] for L in posts)
            sold = sum(book.sold_before(L, L['t'] + p['hours'] * 60) for L in posts)
            value = sum(book.sold_before(L, L['t'] + p['hours'] * 60) * L['unit'] for L in posts)
            p.update({'t': t, 'listed': listed, 'sold': sold, 'value': value})
            g = tot.setdefault((p['formula'], p['kind'], p['hours'], 'also good' if p['extra'] else 'plan'),
                               [0, 0, 0, 0.0, 0.0])
            g[0] += 1
            g[1] += 1 if listed else 0
            g[2] += p['batch']
            g[3] += listed
            g[4] += sold
            rows.append(p)
    print('\nThe plan log (%d plans, %d picks): what you listed of each pick\'s item within 12h of its plan, and what '
          'those listings sold within the length the pick lists for (2h or 8h; before 1.220 8h), by the Picks formula '
          'each plan was made with (a plan before 1.103: ppg)'
          % (len(plans), len(rows)))
    table([[fo, k, '%dh' % h, part, n, done, b, '%.0f' % li, '%.0f' % so, '%.0f%%' % (100 * so / li) if li else '-']
           for (fo, k, h, part), (n, done, b, li, so) in sorted(tot.items())],
          ['formula', 'kind', 'for', 'part', 'picks', 'listed', 'batches', 'units listed', 'sold in time',
           'sold of listed'])
    shown = [p for p in rows if p['t'] in sorted(plans)[-last:]]
    print('  the last %d plans (list at and its Confidence: the listing as planned, from 1.259 on; conf of a plan before '
          'it: how far its numbers could be trusted):' % min(last, len(plans)))
    table([[when(epoch_of(p['t'])), p['formula'], p['rank'], ('(also) ' if p['extra'] else '') + m.name(p['key'])[:26],
            p['kind'], '%dh' % p['hours'], p['batch'], money(p['invest']), money(p['expected']), '%d%%' % p['conf'],
            money(p['price']) if p['price'] else '-', '%d%%' % p['listing'] if p['price'] else '-', p['listed'],
            '%.0f' % p['sold'], money(p['value'])]
           for p in shown],
          ['planned', 'formula', '#', 'item', 'kind', 'for', 'batch', 'invest', 'expected', 'conf', 'list at', 'at it', 'listed',
           'sold in time', 'sold value'])


# --------------------------------------------------------------------------- the share that sells (FRV-445)

# Picks' share of one 8h listing that sells (FM.SellShare in trade/calc/SellShare.lua: FRV-441's rule, as FRV-371 measured it on
# his batches), ported so `listings` puts it next to what your batches sold and the constants can be measured again
# (FRV-372). tests/fixtures/sell_share_cases.txt holds the port and the Lua function to the same shares
# (tests/tools/test_sell_share.py, tests/foreverfreemarket/sellshare_test.lua). FRV-444's correction by an item's own
# listings is left out: the report measures the rule itself
SELL_SHARE = {'ITEM': 0.90, 'LOAD_HALF': 2.5, 'PRICE_POWER': 2, 'PRICE_MOST': 1.25, 'MOST': 0.95, 'NO_BUYERS': 0.50,
              'SMALL_LOT': 0.05, 'SMALL_LOT_SELLS': 0.90, 'COMMODITY': 0.40, 'HOURS': 8}
SELL_2H = {'i': 0.80, 'c': 0.75}      # FM.SELL_2H (FRV-803): what a 2h listing sells of an 8h one's share
FLAT_SHARE = {'i': 0.75, 'c': 0.40}   # Picks' flat share until 1.123, the error's yardstick
SHARE_GAP = 60                        # a batch: your posts of one item and length within 60 minutes of the first (FRV-371)
SHARE_HOURS = (8, 2)                  # the lengths of a batch's posts, each on its own (FRV-829); 24h posts are left out
SHARE_LOADS = (0, 0.05, 0.25, 0.5, 1, 2, 3, 5, 10, math.inf)       # FRV-371's bands of the load (0.05: the commodity step)
SHARE_PRICES = (0, 0.80, 0.95, 1.05, 1.15, 1.25, 1.50, 2, math.inf)  # FRV-371's bands of the price against usual


def sell_share(n, listed, per_day, commodity, price=None, usual=None):
    """FM.SellShare (FRV-441): the share of one 8h listing of n units that sells, and how it came about. listed = your
    units of the item already listed, per_day = its buyers a day (None or 0: not known), price = the list price, usual
    = the usual price (None: no price factor; a commodity never has one). The load = (n + listed) / the buyers of 8h;
    an item sells min(0.95, 0.90 / (1 + load / 2.5) x min(1.25, (usual / price)^2)), 0.50 without buyers; a commodity
    0.90 up to a load of 0.05, else 0.40, and 0.40 without buyers"""
    S = SELL_SHARE
    listed = max(0.0, float(listed or 0))
    info = {'units': max(0.0, float(n or 0)) + listed, 'listed': listed, 'commodity': bool(commodity)}
    if isinstance(per_day, bool) or not isinstance(per_day, (int, float)) or per_day <= 0:
        info['noBuyers'] = True
        return (S['COMMODITY'] if commodity else S['NO_BUYERS']), info
    info['b8'] = per_day * S['HOURS'] / 24
    info['load'] = info['units'] / info['b8']
    if commodity:
        return (S['SMALL_LOT_SELLS'] if info['load'] <= S['SMALL_LOT'] + 1e-9 else S['COMMODITY']), info
    factor = 1.0
    if usual and usual > 0 and price and price > 0:
        factor = min(S['PRICE_MOST'], (usual / price) ** S['PRICE_POWER'])
        info['over'] = price / usual - 1
    return min(S['MOST'], S['ITEM'] / (1 + info['load'] / S['LOAD_HALF']) * factor), info


def length_share(q, hours, kind):
    """FM.LengthShare (FRV-829): the share of a listing of that many hours that sells, from the share q of an 8h one"""
    return q * SELL_2H[kind] if hours == 2 else q


def _upper_median(vals):
    """the Median of trade/calc/Usual.lua: the upper middle value of an even list"""
    v = sorted(vals)
    return v[len(v) // 2] if v else None


def usual_price(recs, rolls, t):
    """FM.UsualPrice at the moment t (epoch seconds): per local day of the USUAL_DAYS (7) before t's day, the median of
    its records' minimums for the last RECORD_DAYS (2), else the day's average cheapest price: its rollup's, without one
    that of its records; the median of those days (the lower one of an even number), None under USUAL_MIN_DAYS (3) of
    them. recs: [{'t' (epoch seconds), 'min', 'scans'}] (Market.records), rolls: [{'day', 'avgMin'}] (each copy's
    whole_rolls: a day half folded has the rest of its scans in the records)"""
    today = _day_index(t)
    ours, sums = {}, {}
    for x in recs:
        if x.get('t') and x.get('min'):
            d = _day_index(x['t'])
            if today - RECORD_DAYS <= d < today:
                ours.setdefault(d, []).append(x['min'])
            elif d < today:
                e, n = sums.setdefault(_utc_day(x['t']), [0, 0]), x.get('scans') or 1
                e[0], e[1] = e[0] + n * x['min'], e[1] + n
    averages = {_roll_day(day): s / n for day, (s, n) in sums.items()}
    for z in rolls:
        if z.get('day') is not None and z.get('avgMin') is not None:
            averages[_roll_day(z['day'])] = z['avgMin']
    vals = []
    for d in range(today - USUAL_DAYS, today):
        v = _upper_median(ours[d]) if d in ours else averages.get(d)
        if v is not None:
            vals.append(v)
    # an even number of days takes the lower of the two in the middle (FRV-781)
    return sorted(vals)[(len(vals) - 1) // 2] if len(vals) >= USUAL_MIN_DAYS else None


def share_batches(rows, now):
    """Your batches as FRV-371 measured them, from the listing rows (_listing_rows: posts with 10h of records before
    them): your posts of one item and one length, 8h or 2h (FRV-829: an hour with both gives two), within 60 minutes of
    the first of them, all characters; only a closed batch (every post over and its hours past, now in minutes) without
    a cancel. Each {key, kind, hours, t (minutes), tE (epoch), N (units), S (sold), listed (your units of the item listed just before its first post), buyers (a day at its first
    post, None when not known), unit (the mean price of its units)}, oldest first"""
    by = {}
    for x in sorted(rows, key=lambda x: (x['key'], x['t'], x.get('i', 0))):
        if x.get('hours') in SHARE_HOURS:
            by.setdefault((x['key'], x['hours']), []).append(x)
    out = []
    for (key, hours), ls in by.items():
        i = 0
        while i < len(ls):
            first, j = ls[i], i + 1
            while j < len(ls) and ls[j]['t'] <= first['t'] + SHARE_GAP:
                j += 1
            group, i = ls[i:j], j
            n = sum(x['n'] for x in group)
            if n <= 0 or any(x['open'] or x['t'] + hours * 60 > now or x['cancelled'] for x in group):
                continue
            out.append({'key': key, 'kind': first['kind'], 'hours': hours, 't': first['t'], 'tE': first['tE'], 'N': n,
                        'S': min(n, sum(x['sold'] for x in group)), 'listed': first.get('listed') or 0,
                        'buyers': first.get('buyers'), 'unit': sum(x['unit'] * x['n'] for x in group) / n})
    out.sort(key=lambda b: (b['t'], b['key'], -b['hours']))
    return out


def _share_band(x, edges, pct=False):
    for lo, hi in zip(edges, edges[1:]):
        if lo <= x < hi:
            if pct:
                return '%.0f%% - %s' % (100 * lo, 'more' if hi == math.inf else '%.0f%%' % (100 * hi))
            return '%g - %s' % (lo, 'more' if hi == math.inf else '%g' % hi)
    return None


def share_tables(batches):
    """The tables of the report from batches that carry 'q8' (Picks' share of an 8h listing), 'q' (the share for the
    batch's length, length_share) and, for items, 'usual': per kind the units
    sold by the load, for items by the price against usual, each band [band, batches, items, units, sold share,
    Picks' share (by units), sold / Picks' share]; per kind the same by the length (FRV-829), each row with the 8h share
    (by units) and sold / that share behind it; 'factor', per kind the 2h factor these batches show (sold / the 8h share
    of the 2h ones over that of the 8h ones; None without batches of both lengths, or while the 8h ones sold nothing); and
    per kind the squared error per unit of Picks' share and of the
    flat share against what each batch sold, [units, Picks', flat], both for the batch's length"""
    def rows_of(groups, order):
        out = []
        for band in order:
            part = groups.get(band)
            if not part:
                continue
            n = sum(b['N'] for b in part)
            s = sum(b['S'] for b in part)
            q = sum(b['N'] * b['q'] for b in part)
            out.append([band, len(part), len({b['key'] for b in part}), n, s / n, q / n, s / q if q else None])
        return out

    load_order = [_share_band(lo, SHARE_LOADS) for lo in SHARE_LOADS[:-1]] + ['buyers not known']
    price_order = [_share_band(lo, SHARE_PRICES, True) for lo in SHARE_PRICES[:-1]] + ['no usual price']
    tables = {'load': {}, 'price': [], 'length': {}, 'factor': {}, 'error': {}}
    for kind in ('i', 'c'):
        ks = [b for b in batches if b['kind'] == kind]
        groups = {}
        for b in ks:
            band = _share_band(b['info']['load'], SHARE_LOADS) if b['info'].get('load') is not None else 'buyers not known'
            groups.setdefault(band, []).append(b)
        tables['load'][kind] = rows_of(groups, load_order)
        if kind == 'i':
            groups = {}
            for b in ks:
                band = _share_band(b['unit'] / b['usual'], SHARE_PRICES, True) if b.get('usual') else 'no usual price'
                groups.setdefault(band, []).append(b)
            tables['price'] = rows_of(groups, price_order)
        groups = {}
        for b in ks:
            groups.setdefault('%dh' % b['hours'], []).append(b)
        tables['length'][kind] = rows_of(groups, ['%dh' % h for h in SHARE_HOURS])
        ratio = {}
        for r in tables['length'][kind]:
            q8 = sum(b['N'] * b['q8'] for b in groups[r[0]]) / r[3]
            ratio[r[0]] = r[4] / q8 if q8 else None
            r += [q8, ratio[r[0]]]
        tables['factor'][kind] = ratio['2h'] / ratio['8h'] if ratio.get('2h') is not None and ratio.get('8h') else None
        n = sum(b['N'] for b in ks)
        if n:
            tables['error'][kind] = [n, sum(b['N'] * (b['q'] - b['S'] / b['N']) ** 2 for b in ks) / n,
                                     sum(b['N'] * (length_share(FLAT_SHARE[kind], b['hours'], kind) - b['S'] / b['N']) ** 2
                                         for b in ks) / n]
    return tables


def _share_report(m, rows, now, older=()):
    """FRV-445: your batches by the load and, for items, by the price against usual, what they sold next to Picks'
    share (FM.SellShare at each batch's first post, of a 2h batch times the 2h factor), the same by the length of the
    posts with the 2h factor they show (FRV-829), and the share's squared error against the flat 75% / 40%"""
    batches = share_batches(rows, now)
    recs_of = {}
    for b in batches:
        k = b['key']
        if k not in recs_of:
            # the item's records and rollups, older copies adding what the file no longer has (72h of deep records)
            recs = [x for x in m.records(k) if x.get('t') and x.get('min')]
            rolls = whole_rolls(m.rollups(k), recs)
            for om in older:
                first = recs[0]['t'] if recs else math.inf
                own = [x for x in om.records(k) if x.get('t') and x.get('min')]
                recs = [x for x in own if x['t'] < first - 30] + recs
                days = {z['day'] for z in rolls}
                rolls += [z for z in whole_rolls(om.rollups(k), own) if z['day'] not in days]
            recs_of[k] = (recs, rolls)
        b['usual'] = usual_price(recs_of[k][0], recs_of[k][1], b['tE']) if b['kind'] == 'i' else None
        b['q8'], b['info'] = sell_share(b['N'], b['listed'], b['buyers'], b['kind'] == 'c', b['unit'], b['usual'])
        b['q'] = length_share(b['q8'], b['hours'], b['kind'])
    print('\nYour batches (FRV-445; your posts of one item and one length, 8h or 2h, within 60 minutes of the first, '
          'closed, without a cancel, as FRV-371 measured them): %d of items (%d items), %d of commodities (%d items)%s' % (
              sum(1 for b in batches if b['kind'] == 'i'), len({b['key'] for b in batches if b['kind'] == 'i'}),
              sum(1 for b in batches if b['kind'] == 'c'), len({b['key'] for b in batches if b['kind'] == 'c'}),
              (', %s to %s' % (when(batches[0]['tE']), when(batches[-1]['tE']))) if batches else ''))
    if not batches:
        return
    print("  the load = (the batch's units + yours of the item listed before it) / its buyers of 8h (Picks' buyers a "
          "day at its first post / 3); Picks' share = FM.SellShare then (FRV-441's rule, without FRV-444's correction "
          'by the item\'s own listings), of a 2h batch times the 2h factor (%.2f, a commodity %.2f)' % (
              SELL_2H['i'], SELL_2H['c']))
    tables = share_tables(batches)
    head = ['batches', 'items', 'units', 'sold', "Picks' share", "sold / Picks'"]

    def show(rows_, first):
        table([[r[0], r[1], r[2], r[3], '%.0f%%' % (100 * r[4]), '%.0f%%' % (100 * r[5]),
                '%.2f' % r[6] if r[6] is not None else '-'] for r in rows_], [first] + head)

    for kind, label in (('i', 'Items'), ('c', 'Commodities')):
        if tables['load'][kind]:
            print('\n%s by the load:' % label)
            show(tables['load'][kind], 'load')
    if tables['price']:
        print('\nItems by the price against the usual price (FM.UsualPrice at the first post):')
        show(tables['price'], 'price / usual')
    for kind, label in (('i', 'Items'), ('c', 'Commodities')):
        rows_ = tables['length'][kind]
        if not rows_:
            continue
        print("\n%s by the length of the posts (FRV-829), next to the share Picks counts for that length and for 8h:" % label)
        table([[r[0], r[1], r[2], r[3], '%.0f%%' % (100 * r[4]), '%.0f%%' % (100 * r[5]),
                '%.2f' % r[6] if r[6] is not None else '-', '%.0f%%' % (100 * r[7]),
                '%.2f' % r[8] if r[8] is not None else '-'] for r in rows_], ['length'] + head + ['8h share', 'sold / 8h'])
        factor, n2 = tables['factor'][kind], sum(r[1] for r in rows_ if r[0] == '2h')
        if factor is None:
            print('  the 2h factor cannot be measured yet: %s' % (
                'no batch of 2h posts' if not n2 else 'no 8h batch that sold to hold them against'))
        else:
            print('  the 2h factor these batches show (sold / 8h of the 2h ones over that of the 8h ones): %.2f, from %d '
                  'batch%s of 2h; the rule counts %.2f (FM.SELL_2H)' % (factor, n2, '' if n2 == 1 else 'es', SELL_2H[kind]))
    print("\nThe squared error per unit of the share against what each batch sold (lower is better):")
    table([[label, e[0], '%.4f' % e[1], '%.4f' % e[2]] for kind, label in (('i', 'items'), ('c', 'commodities'))
           for e in [tables['error'].get(kind)] if e],
          ['', 'units', "Picks' share", 'the flat 75% / 40%'])


def listings_book(m):
    """the ListingsBook of the saved file, from where its logs tell each post's outcome"""
    now = minutes_of(m.saved_at)
    # commodity posts before LST_COMMODITY_FROM have no auction ID: their outcome cannot be read, so they stay out of
    # the book itself (as in the reference), not only out of the tables; ListingsBook's rules stay the AddOn's
    cutoff = minutes_of(LST_COMMODITY_FROM)
    realm = dict(m.r)
    realm['posts'] = [line for line in as_list(m.r.get('posts'))
                      if not (len(str(line).split(',')) > 6 and str(line).split(',')[6] == 'c'
                              and (b36(str(line).split(',')[0]) or 0) < cutoff)]
    # the events log keeps its newest lines only (FM.LIMITS.eventsMax): a post before its first line of your auctions
    # (stamped when it was logged) can have lost its cancels, parts and sales, so the book starts there
    start = -math.inf
    for line in as_list(m.r.get('events')):
        f = str(line).split(',')
        if len(f) > 2 and f[2] in ('osold', 'opart', 'ocancel', 'ogone', 'oexpire') and b36(f[0]) is not None:
            start = b36(f[0])
            break
    return ListingsBook(realm, now, since=start)


def cmd_listings(m, args):
    book = listings_book(m)
    now = book.now
    older = []
    for path in sorted(args.older or [], key=os.path.getmtime, reverse=True):
        # only their deep records are read: no character is asked of an older copy (it may hold settings of
        # other characters only, and an unknown character ends the run)
        older.append(Market(path, m.realm_key))
    settings = m.settings or {}
    room = (settings.get('tableCircPct') or 25) / 100
    first_share = (settings.get('tableFirstPct') or 2) / 100
    profit = _profit_rule(settings)
    # ---- every post's outcome
    by = {}
    for L in book.listings:
        if L['kind'] == 'c' and epoch_of(L['t']) < LST_COMMODITY_FROM:
            continue
        by.setdefault((L['kind'], L['key']), []).append(L)
    print('Your listings (posts since %s, where the log of your auctions starts; commodity posts from %s on):' % (
        when(epoch_of(min(L['t'] for L in book.listings))) if book.listings else '-', when(LST_COMMODITY_FROM)))
    for kind, label in (('i', 'items'), ('c', 'commodities')):
        ls = [L for (k, _), lst in by.items() if k == kind for L in lst]
        print('  %s: %d posts, %d units, sold %d, expired %d, cancelled %d, running %d' % (
            label, len(ls), sum(L['n'] for L in ls), round(sum(L['sold'] for L in ls)), sum(L['expired'] for L in ls),
            sum(L['cancelled'] for L in ls), round(sum(L['n'] - L['sold'] for L in ls if L['open']))))
    out = []
    for (kind, key), ls in sorted(by.items(), key=lambda kv: -sum(L['n'] for L in kv[1])):
        closed = [L for L in ls if not L['open']]
        p = book.proven(key)
        out.append([m.name(key)[:28], kind, len(ls), sum(L['n'] for L in ls), round(sum(L['sold'] for L in ls)),
                    sum(L['expired'] for L in ls), sum(L['cancelled'] for L in ls),
                    round(sum(L['n'] - L['sold'] for L in ls if L['open'])),
                    '%.0f%%' % (100 * sum(L['sold'] for L in closed) / sum(L['n'] for L in closed)) if closed else '-',
                    ('%.0f %s' % (p['proven'], 'ran out' if p['ranOut'] else 'left')) if p['proven'] else '-'])
    table(out[:args.rows], ['item', 'k', 'posts', 'units', 'sold', 'exp', 'can', 'running', 'sold of closed', 'proven now'])

    # ---- the backtest in gold
    rows = _listing_rows(m, book, settings, older)
    eps, curve, h8 = _episodes(rows)
    if eps:
        print('\nThe backtest covers your 8h posts from %s to %s: an item\'s deep records are kept 72h, so a post needs '
              '10h of them before it%s' % (when(min(e['t'] for e in eps)), when(max(e['t'] for e in eps)),
                                         '; %d older copies add theirs' % len(older) if older else
                                         ' (--older <copy of ForeverFreeMarket.lua> adds the records of older copies)'))
    priced = [e for e in eps if e['margin'] is not None]
    print('\nEpisodes (your 8h posts of one item within 8h of the first, with 10h+ of records before): %d, items %d, '
          'commodities %d; with a cost %d (%s); units left %d, sold out %d' % (
              len(eps), sum(1 for e in eps if e['kind'] == 'i'), sum(1 for e in eps if e['kind'] == 'c'), len(priced),
              ', '.join('%s %d' % (s, sum(1 for x in rows if x['cost_src'] == s)) for s in ('craft', 'bought', 'vendor', 'recipe', 'none')),
              sum(1 for e in eps if e['exact']), sum(1 for e in eps if not e['exact'])))
    for k in ('i', 'c'):
        print('  age curve %s: %s -> %.2f hours of buyers in 8h' % (k, ' '.join('%sh:%.2f' % (a, s) for a, s in curve[k]), h8[k]))
    if not priced:
        print('  no episode with a known cost yet: the gold table needs your 8h listings with records before them')
    else:
        formula = _rule(None, room, first_share, profit)
        rules = (('as listed', _as_listed), ('the formula', formula))
        print('\nThe gold table (Picks\' batch against what you listed; a rule lists its limit less what you list, of the '
              'demand it sells what it can, every unsold unit pays its 8h deposit):')
        for v, title in (('cut', 'cut only (a rule may only shorten what you listed)'),
                         ('none', 'nothing more (a sold-out episode had no further demand)'),
                         ('mid', 'middle (between nothing more and the speed of the sell-out)'),
                         ('curve', 'speed (demand from how fast it sold out)')):
            print('  ' + title)
            tab = []
            for kind, label in (('i', 'Items'), ('c', 'Commodities'), (None, 'Together')):
                es = [e for e in priced if kind is None or e['kind'] == kind]
                for name, rule in rules:
                    t = _gold(es, rule, v)
                    tab.append([label, name, '%.0f' % t['L'], '%.0f' % t['S'], '%.0f' % t['U'], money(t['profit']),
                                money(t['dep']), money(t['net'])])
            table(tab, ['', 'rule', 'listed', 'sold', 'unsold', 'profit of sold', 'deposits lost', 'net'])
        rnd = random.Random(21)
        keys = sorted({e['key'] for e in priced})
        byk = {k: [e for e in priced if e['key'] == k] for k in keys}
        samples = [[e for k in (rnd.choice(keys) for _ in keys) for e in byk[k]] for _ in range(args.resamples)]
        n = len(samples)
        print('\nThe formula against what you listed, net gold (90%% of %d resamples of the %d items; share above 0):' % (n, len(keys)))
        for v in LST_VIEWS:
            diffs = sorted(_gold(s, formula, v)['net'] - _gold(s, _as_listed, v)['net'] for s in samples)
            print('  %-5s %12s  (%s .. %s; above 0 in %.0f%%)' % (v, money(_gold(priced, formula, v)['net'] - _gold(priced, _as_listed, v)['net']),
                                                               money(diffs[int(0.05 * n)]), money(diffs[int(0.95 * n)]), 100 * sum(1 for x in diffs if x > 0) / n))
        print('\nThe share of the listed units that sells under the formula (Expected counts FM.SellShare\'s since 1.124, FRV-441: '
              'an item\'s by its load and its price against usual, 75% of a batch of half its buyers of 8h at usual; a commodity\'s small lot 90%, '
              'else 40%):')
        for kind in ('i', 'c'):
            for v in LST_VIEWS:
                t = _gold([e for e in priced if e['kind'] == kind], formula, v)
                qs = sorted(tt['S'] / tt['L'] for tt in (_gold([e for e in s if e['kind'] == kind], formula, v) for s in samples) if tt['L'])
                if t['L'] and qs:
                    print('  %s %-5s %.0f%%  (%.0f%% .. %.0f%%)' % (kind, v, 100 * t['S'] / t['L'], 100 * qs[int(0.05 * len(qs))], 100 * qs[int(0.95 * len(qs))]))
        # ---- the batch constants: the value that earns the most per resample
        print('\nThe batch constants: the value that earns the most per resample (share of resamples), views none and mid:')
        grids = [('i', 'first', (0.25, 0.5, 1.0, 2.0)), ('i', 'most', (5, 10, 15, 20, 30, None)),
                 ('i', 'twice', (None, 1.5, 2, 3)), ('i', 'half', (0.25, 0.5, 1.0)), ('i', 'grow', (1.0, 1.25, 1.5, 2.0)),
                 ('i', 'hold', (0.5, 0.75, 1.0, 1.25)), ('i', 'lo', (0.25, 0.5, 0.75, 1.0)),
                 ('c', 'first', (0.03, 0.06, 0.09, 0.12)), ('c', 'grow', (1.0, 1.25, 1.5, 2.0)), ('c', 'hold', (0.5, 0.75, 1.0, 1.25)),
                 ('c', 'lo', (0.25, 0.5, 0.75, 1.0)), ('c', 'hi', (1.0, 1.5, 2.0, 3.0)), ('c', 'units', (100, 200, 400, None))]
        for kind, name, vals in grids:
            es_all = [e for e in priced if e['kind'] == kind]
            if not es_all:
                continue
            rules_v = []
            for val in vals:
                params = {k: dict(LST_RULE[k]) for k in LST_RULE}
                params[kind][name] = val
                rules_v.append(_rule(params, room, first_share, profit))
            parts = []
            for v in ('none', 'mid'):
                wins = {val: 0 for val in vals}
                for s in samples:
                    ss = [e for e in s if e['kind'] == kind]
                    nets = [_gold(ss, rl, v)['net'] for rl in rules_v]
                    wins[vals[max(range(len(vals)), key=lambda i: nets[i])]] += 1
                parts.append('%s: %s' % (v, ' '.join('%s:%.0f%%' % (val, 100 * wins[val] / n) for val in vals)))
            print('  %s %-5s (now %s)  %s' % (kind, name, LST_RULE[kind][name], ' | '.join(parts)))
        # ---- measured shares, resampled by item
        print('\nMeasured shares (5th .. 95th percentile over resamples of the items):')
        closed = [x for x in rows if not x['open'] and not x['cancelled'] and x['hours'] == 8]

        def boot(rs, label):
            ks = sorted({x['key'] for x in rs})
            if not ks:
                return
            byr = {k: [x for x in rs if x['key'] == k] for k in ks}
            vals = []
            for _ in range(n):
                s = [x for k in (rnd.choice(ks) for _ in ks) for x in byr[k]]
                den = sum(x['n'] for x in s)
                if den:
                    vals.append(sum(x['sold'] for x in s) / den)
            vals.sort()
            full = sum(x['sold'] for x in rs) / max(1, sum(x['n'] for x in rs))
            print('  %-56s %4.0f%%  (%.0f%% .. %.0f%%)  %d listings, %d items' % (
                label, 100 * full, 100 * vals[int(0.05 * len(vals))], 100 * vals[int(0.95 * len(vals)) - 1], len(rs), len(ks)))
        it = [x for x in closed if x['kind'] == 'i']
        co = [x for x in closed if x['kind'] == 'c']
        boot(it, 'items, every 8h listing: units sold')
        boot(co, 'commodities, every 8h listing: units sold')
        boot([x for x in it if x['depth'] > 0 and x['depth_out'] and (x['n'] + x['listed']) <= x['depth'] * 1.25],
             'items, up to 1.25 x the proven (ran out): units sold')
        boot([x for x in it if x['depth'] > 0 and not x['depth_out'] and (x['n'] + x['listed']) <= x['depth'] * 0.75],
             'items, up to 0.75 x the proven (units left): units sold')
        boot([x for x in it if x['buyers'] and x['others'] / x['buyers'] > 4], 'items, over 4 days of stock of others: units sold')
        boot([x for x in it if x['buyers'] and x['others'] / x['buyers'] <= 4], 'items, up to 4 days of stock of others: units sold')
        print('  (the wait table and the materials threshold are measured on the price dips, not on your listings: '
              'fm_analyze.py waits)')
    _share_report(m, rows, now, older)
    _plans(m, book, args.plans)


# --------------------------------------------------------------------------- Craft and wait (FRV-127)

# Picks' wait table and its materials threshold (FRV-103's Craft and wait, trade/picks/Candidates.lua WaitInfo) rest on the price
# dips of the whole market, not on your listings: FRV-111 (untracked/frv-111 a9_prices.py, a11_wait.py) found the
# dips and how fast they came back, FRV-115 (untracked/frv-115 b4_waitmats.py, b5_ranges.py, b6_final.py) the
# materials at the dips and the ranges. `waits` is that analysis, so it can be run again on later days
WAIT_START = 0.90          # a dip starts at a record at or under 90% of usual right after one above it
WAIT_BACK = 0.95           # and is back at a record at 95% of usual or more (Picks' TARGET)
WAIT_HOURS = 48            # the wait table's chance: back within 2 days
WAIT_SERIES = (25, 48, 5)  # an item whose dips count: 25+ records over 48h+ with 5+ units listed on average
WAIT_BEFORE = 12           # a flood: the units listed against the mean of the 12 records before the dip...
WAIT_FLOOD = 1.5           # ...1.5 times or more (Picks' FLOOD)
WAIT_SHARES = (0.05, 0.25)  # the bands of the units at the dip price (within 5% of the cheapest) among all listed
WAIT_MIN_CELL = 10         # a cell of fewer dips prints no chance
WAIT_DEPTHS = ((0.10, 0.15), (0.15, 0.25), (0.25, 0.40), (0.40, 1.01))
WAIT_MAT_DEPTH = 0.15      # the materials: the dips of 15%+ of a product with a known recipe
WAIT_MAT_CRAFTS = 5        # a material's price counts when 5 crafts' units are within 5% of it, else its usual price
WAIT_MAT_STALE = 6 * 3600  # a material's last record older than this before the moment gives no price
WAIT_MAT_PAYS = 1.03       # crafting pays at the target: the target after the cut over 1.03 x the cost at the dip
WAIT_MAT_BINS = ((0, 0.90, '10%+ under usual'), (0.90, 0.97, '3 to 10% under'), (0.97, 1.03, 'at usual'),
                 (1.03, 1.15, '3 to 15% over'), (1.15, math.inf, '15%+ over'))
# the threshold's sweep, up to no threshold at all (math.inf): crafting now whenever crafting pays at the target
WAIT_THRESHOLDS = (0.80, 0.85, 0.90, 0.95, 1.00, 1.05, 1.10, 1.15, 1.20, 1.30, 1.50, math.inf)
WAIT_CELLS = [('under 5%', 'as usual'), ('under 5%', 'flood'), ('5 to 25%', 'as usual'), ('5 to 25%', 'flood'),
              ('25%+', 'as usual'), ('25%+', 'flood')]   # WaitInfo's order: band * 2 + (flood and 2 or 1)


def picks_wait_constants(addon):
    """Picks' wait table and Craft and wait constants as trade/picks/Base.lua has them, so the report sets its measure next
    to the values in use: {'item': [(P48, hours) x 6], 'commodity': [...], 'CHEAP_MATERIALS': 0.9, ...}, the cells in
    WAIT_CELLS' order. None when the file or its WAIT_TABLE cannot be read"""
    try:
        with open(os.path.join(addon, 'trade', 'picks', 'Base.lua'), encoding='utf-8') as fh:
            text = fh.read()
    except OSError:
        return None
    block = re.search(r'^local WAIT_TABLE = \{\n(.*?)^\}', text, re.M | re.S)
    if not block:
        return None
    out = {}
    for kind, cells in re.findall(r'(\w+)\s*=\s*\{(.*?)\},?\s*$', block.group(1), re.M):
        out[kind] = [(float(p), float(h)) for p, h in re.findall(r'\{\s*([\d.]+)\s*,\s*([\d.]+)\s*\}', cells)]
    if len(out.get('item') or ()) != len(WAIT_CELLS) or len(out.get('commodity') or ()) != len(WAIT_CELLS):
        return None
    for name in ('DIP', 'TARGET', 'MIN_GAIN', 'MISS_LOSS', 'CHEAP_MATERIALS', 'FLOOD'):
        found = re.search(r'^local %s = ([\d.]+)' % name, text, re.M)
        if found:
            out[name] = float(found.group(1))
    return out


def _vendor_prices(r):
    """the vendor prices you have seen (R.vendorSeen): key -> copper per unit"""
    out = {}
    for k, line in (r.get('vendorSeen') or {}).items():
        try:
            out[str(k)] = float(str(line).split(',')[0])
        except ValueError:
            pass
    return out


def _recipes(m):
    """product key -> {'makes': n, 'mats': [(key, n)]} from ForeverArtisan's saved recipes next to the saved variables"""
    out = {}
    for _, _, _, rs in load_reagent_dbs(m.sv_dir, None):
        for rc in (rs or {}).values():
            if isinstance(rc, dict) and rc.get('itemId'):
                mats = [(str(g.get('id')), g.get('n') or 1) for g in as_list(rc.get('reagents'))
                        if isinstance(g, dict) and g.get('id')]
                if mats:
                    out.setdefault(str(rc['itemId']), {'makes': rc.get('makes') or 1, 'mats': mats})
    return out


def _wait_take(m, raw):
    """adds one copy's deep records and daily lows to raw, newest copy first (a record or a day already there stays):
    {key: [{t: (price, units listed, units within 5% of the cheapest)}, {day: average low}, commodity]}. Only these
    numbers are kept, so many copies fit in memory"""
    for key in m.items:
        e = raw.get(key)
        if e is None:
            e = raw[key] = [{}, {}, False]
        recs, days = e[0], e[1]
        for rec in m.records(key):
            t = rec['t']
            if rec['kind'] != 'r' or not t or t in recs:
                continue
            p = rec.get('minOther') or rec.get('min')
            if not p:
                continue
            qty = rec.get('qty') or 0
            recs[t] = (p, qty, rec.get('q5') or 0)
            if qty > (rec.get('n') or 0):
                e[2] = True   # more units than auctions: stacks, a commodity (as flips reads it)
        for roll in m.rollups(key):
            if roll['avgMin'] and roll['day'] not in days:
                days[roll['day']] = roll['avgMin']


class WaitSeries:
    """one item's records over the copies (oldest first) and its daily average lows (FRV-111's series). A day without a
    rollup has the price of its own records, as in usual_price: the AddOn rolls a day up once its records are over 72
    hours old, so the newest 3 days of a file are records only (FRV-795)"""

    def __init__(self, key, recs, days, commodity):
        self.key, self.days, self.commodity = key, dict(days), commodity
        self.T = sorted(recs)
        self.P = [recs[t][0] for t in self.T]
        self.Q = [recs[t][1] for t in self.T]
        self.Q5 = [recs[t][2] for t in self.T]
        self._usual = {}
        ours = {}
        for t, p in zip(self.T, self.P):
            ours.setdefault(self.day(t), []).append(p)
        for day, prices in ours.items():
            self.days.setdefault(day, _upper_median(prices))

    @staticmethod
    def day(t):
        """the day of a moment, counted as the rollups count theirs"""
        return int((t - EPOCH) // 86400)

    def full_week(self, t):
        """whether every one of the USUAL_DAYS (7) days before t's day has a price: only then Picks waits for a dip
        (FM.UsualFullWeek, FRV-781)"""
        day = self.day(t)
        return all(d in self.days for d in range(day - USUAL_DAYS, day))

    def usual(self, t):
        """the usual price before t: the median of the daily average lows of up to USUAL_DAYS (7) days before t's day,
        at least USUAL_MIN_DAYS (3)"""
        day = self.day(t)
        if day not in self._usual:
            vals = [self.days[d] for d in range(day - USUAL_DAYS, day) if d in self.days]
            self._usual[day] = statistics.median(vals) if len(vals) >= USUAL_MIN_DAYS else None
        return self._usual[day]

    def at(self, t):
        """the index of the last record at or before t, -1 before the first"""
        return bisect.bisect_right(self.T, t) - 1

    def counts(self):
        """whether its dips count (WAIT_SERIES)"""
        need, span, listed = WAIT_SERIES
        return (len(self.T) >= need and (self.T[-1] - self.T[0]) / 3600 >= span
                and statistics.mean(self.Q) >= listed)


def wait_dips(s):
    """FRV-111's dips of one series: a record at or under WAIT_START of usual right after one above it starts a dip (one
    at a time: the next starts after a record back at WAIT_BACK), followed with the usual price of its start to the
    first record back at WAIT_BACK of it, else to the end of the records (censored). Only a dip with a price on all 7
    days before it counts, as Picks waits for no other (FRV-795). Each dip: its depth (1 - price /
    usual), back, hours (to back), follow (hours of records after it), the units listed, those within 5% of the
    cheapest and the units against the mean of the WAIT_BEFORE records before"""
    out, in_dip = [], False
    T, P, Q = s.T, s.P, s.Q
    for i in range(len(T)):
        u = s.usual(T[i])
        if not u or not s.full_week(T[i]):
            continue
        ratio = P[i] / u
        if not in_dip and i > 0 and ratio <= WAIT_START and P[i - 1] / u > WAIT_START:
            back, hours = False, None
            for j in range(i + 1, len(T)):
                if P[j] / u >= WAIT_BACK:
                    back, hours = True, (T[j] - T[i]) / 3600
                    break
            before = Q[max(0, i - WAIT_BEFORE):i]
            out.append({'key': s.key, 'kind': 'c' if s.commodity else 'i', 't': T[i], 'u': u, 'depth': 1 - ratio,
                        'back': back, 'hours': hours, 'follow': (T[-1] - T[i]) / 3600, 'qty': Q[i], 'q5': s.Q5[i],
                        'qty_ratio': Q[i] / max(1.0, statistics.mean(before))})
            in_dip = True
        elif in_dip and ratio >= WAIT_BACK:
            in_dip = False
    return out


def wait_cell(dip):
    """the dip's cell of WAIT_TABLE (0 to 5, WAIT_CELLS): the band of its units at the dip price, as usual or a flood"""
    share = dip['q5'] / max(1, dip['qty'])
    band = 0 if share < WAIT_SHARES[0] else (1 if share < WAIT_SHARES[1] else 2)
    return band * 2 + (1 if dip['qty_ratio'] >= WAIT_FLOOD else 0)


def wait_km(dips):
    """Kaplan-Meier of the hours until a dip is back: one not back is censored where its records end. Returns the steps
    [(hours, share still under WAIT_BACK)]"""
    obs = sorted((x['hours'], True) if x['back'] else (x['follow'], False) for x in dips)
    s, at_risk, steps, i = 1.0, len(obs), [], 0
    while i < len(obs):
        h, j, back = obs[i][0], i, 0
        while j < len(obs) and obs[j][0] == h:
            back += obs[j][1]
            j += 1
        if back:
            s *= 1 - back / at_risk
            steps.append((h, s))
        at_risk -= j - i
        i = j
    return steps


def wait_back(steps, hours):
    """the chance to be back within `hours` from wait_km's steps"""
    s = 1.0
    for h, v in steps:
        if h > hours:
            break
        s = v
    return 1 - s


def wait_median(steps):
    """the hours by which half the dips are back, None when fewer are back by the end of the records"""
    return next((h for h, v in steps if v <= 0.5), None)


def _wait_boot(dips, stat, draws, rnd):
    """the 5th and 95th percentile of stat(dips) over `draws` resamples of the items (an item's dips stay together)"""
    by = {}
    for x in dips:
        by.setdefault(x['key'], []).append(x)
    keys = sorted(by)
    if not keys or draws < 2:
        return None, None
    vals = sorted(stat([x for k in (rnd.choice(keys) for _ in keys) for x in by[k]]) for _ in range(draws))
    return vals[int(0.05 * draws)], vals[int(0.95 * draws) - 1]


class WaitCosts:
    """FRV-115 b4: what a product's materials cost at a moment and usually"""

    def __init__(self, series, vendor, recipes):
        self.series, self.vendor, self.recipes = series, vendor, recipes

    def price(self, key, t, need=1):
        """the cheapest of others at t (its last record within WAIT_MAT_STALE), its usual price when that is higher and
        fewer than WAIT_MAT_CRAFTS crafts' units are within 5% of the cheapest; the vendor's price when cheaper"""
        v = self.vendor.get(key)
        s = self.series.get(key)
        ah = None
        if s:
            i = s.at(t)
            if i >= 0 and t - s.T[i] <= WAIT_MAT_STALE:
                ah = s.P[i]
                if s.Q5[i] < WAIT_MAT_CRAFTS * need:
                    u = s.usual(t)
                    if u and u > ah:
                        ah = u
        return v if v is not None and (ah is None or v <= ah) else ah

    def usual(self, key, t):
        """its usual price before t, the vendor's when cheaper"""
        v = self.vendor.get(key)
        s = self.series.get(key)
        u = s.usual(t) if s else None
        return v if v is not None and (u is None or v <= u) else u

    def cost(self, key, t, now=True):
        """one unit of the product: its materials at t (now) or at their usual price, None when one has no price"""
        rc = self.recipes[key]
        total = 0.0
        for mk, n in rc['mats']:
            p = self.price(mk, t, n) if now else self.usual(mk, t)
            if p is None:
                return None
            total += p * n
        return total / rc['makes']


def wait_material_rows(dips, series, costs):
    """FRV-115 b4: every dip of WAIT_MAT_DEPTH or more of a product with a known recipe and every material priced: the
    materials at the dip against their usual cost (ratio), when the price was back (c_back) and 48h on (p_48)"""
    rows = []
    for x in dips:
        if x['depth'] < WAIT_MAT_DEPTH or x['key'] not in costs.recipes:
            continue
        t = x['t']
        c0, cu = costs.cost(x['key'], t), costs.cost(x['key'], t, now=False)
        if not c0 or not cu:
            continue
        row = {'key': x['key'], 'kind': x['kind'], 'u': x['u'], 'p0': (1 - x['depth']) * x['u'], 'T': WAIT_BACK * x['u'],
               'c0': c0, 'ratio': c0 / cu, 'back': x['back'], 'hours': x['hours'], 'follow': x['follow']}
        if x['back']:
            row['c_back'] = costs.cost(x['key'], t + x['hours'] * 3600)
        if x['follow'] >= WAIT_HOURS:
            s = series[x['key']]
            row['p_48'] = s.P[s.at(t + WAIT_HOURS * 3600)]
        rows.append(row)
    return rows


def wait_ways(r):
    """what each way earned per unit, as a share of the usual price (FRV-115 b4): craft at the dip and wait, wait and
    craft when the price is back, craft and sell at the dip; and whether it was back within 48h. Back within 48h: sold
    at the target, the later craft at the materials' price then; not back: sold at the price 48h on, nothing crafted
    later. None when the records do not tell: under 48h of them after the dip (FRV-115 b6: such a dip could only count
    when it came back, which would lean the ways toward the dips that came back), or a price missing"""
    if r['follow'] < WAIT_HOURS:
        return None
    back = r['back'] and r['hours'] <= WAIT_HOURS
    net = 1 - AH_CUT
    if back:
        if not r.get('c_back'):
            return None
        now_wait, later = r['T'] * net - r['c0'], r['T'] * net - r['c_back']
    else:
        if r.get('p_48') is None:
            return None
        now_wait, later = r['p_48'] * net - r['c0'], 0.0
    return now_wait / r['u'], later / r['u'], (r['p0'] * net - r['c0']) / r['u'], back


def wait_pays(r):
    """crafting pays at the target (the formula's own condition for a craft that waits)"""
    return r['T'] * (1 - AH_CUT) > r['c0'] * WAIT_MAT_PAYS


def _wait_threshold_gain(rows, x):
    """crafting now only with materials at x of their usual cost or less, else waiting and crafting later: the mean of
    what it earned over always waiting, per dip, as a share of the usual price"""
    return statistics.mean((w[0] - w[1]) if r['ratio'] <= x else 0.0 for r, w in rows) if rows else 0.0


def cmd_waits(m, args):
    picks = picks_wait_constants(args.addon)
    n = max(2, args.resamples)
    raw = {}
    _wait_take(m, raw)
    older = sorted(args.older or [], key=os.path.getmtime, reverse=True)
    for path in older:
        om = Market(path, m.realm_key)
        _wait_take(om, raw)
        del om
    series = {}
    for key in list(raw):
        recs, days, commodity = raw.pop(key)
        if recs or days:
            series[key] = WaitSeries(key, recs, days, commodity)
    counted = [s for s in series.values() if s.counts()]
    print('The price dips behind Picks\' Craft and wait: its wait table and its materials threshold (FRV-103, measured '
          'in FRV-111 and FRV-115)')
    if not counted:
        print('  no item has enough deep records yet')
        return
    # an item's records end where the AddOn last pruned it (72h before its newest record), so the span of the items
    # says more than the oldest record of any of them
    spans = sorted((s.T[-1] - s.T[0]) / 86400 for s in counted)
    print('Records from %s to %s, an item\'s span %.1f days on the median (%.1f to %.1f for the middle half): the '
          'file%s' % (when(min(s.T[0] for s in counted)), when(max(s.T[-1] for s in counted)), statistics.median(spans),
                      spans[len(spans) // 4], spans[3 * len(spans) // 4],
                      ' and %d older copies' % len(older) if older else
                      ' alone (it keeps an item\'s deep records 72h; --older <copy of ForeverFreeMarket.lua> adds the days of '
                      'older copies)'))
    print('Items whose dips count (%d+ records over %dh+, %d+ units listed on average): %d, %d commodities, %d sold per '
          'auction' % (WAIT_SERIES + (len(counted), sum(1 for s in counted if s.commodity),
                                      sum(1 for s in counted if not s.commodity))))
    if picks is None:
        print('  (trade/picks/Base.lua\'s WAIT_TABLE was not found next to the tool: its values are left out)')
    dips = [x for s in counted for x in wait_dips(s)]
    print('Dips (a record at or under %d%% of usual right after one above it; usual = the median of the daily average '
          'lows of the %d days before, all of them, a day not rolled up yet by its records; back = a record at %d%% of '
          'usual or more, else followed to the end of the records): %d of %d items' % (
              100 * WAIT_START, USUAL_DAYS, 100 * WAIT_BACK, len(dips), len({x['key'] for x in dips})))
    rnd = random.Random(4)

    def p48(ds):
        return wait_back(wait_km(ds), WAIT_HOURS)

    # ---- the wait table
    print('\nThe wait table (trade/picks/Base.lua WAIT_TABLE): back at %d%% of usual within 8h / 24h / 48h (Kaplan-Meier), '
          'the 48h chance\'s range (5th to 95th percentile of %d resamples of the items), the median hours; Picks\' '
          'cell next to it' % (100 * WAIT_BACK, n))
    out = []
    for kind, label in (('i', 'item'), ('c', 'commodity')):
        for cell, (band, supply) in enumerate(WAIT_CELLS):
            g = [x for x in dips if x['kind'] == kind and wait_cell(x) == cell]
            now = picks[label][cell] if picks else None
            row = [label, band, supply, len(g), len({x['key'] for x in g})]
            if len(g) >= WAIT_MIN_CELL:
                steps = wait_km(g)
                lo, hi = _wait_boot(g, p48, n, rnd)
                med = wait_median(steps)
                row += ['%.0f%%' % (100 * wait_back(steps, h)) for h in (8, 24, 48)]
                row += ['%.0f%% .. %.0f%%' % (100 * lo, 100 * hi) if lo is not None else '-',
                        '%.0fh' % med if med is not None else 'not half']
            else:
                row += ['-'] * 5
            row.append('%.0f%%, %.0fh' % (100 * now[0], now[1]) if now else '-')
            out.append(row)
    table(out, ['kind', 'units at the dip price', 'supply', 'dips', 'items', '8h', '24h', '48h', '48h range', 'median',
                'Picks'])
    print('  units at the dip price: within 5%% of the cheapest, of all listed; flood: %.1f times the mean units listed '
          'of the %d records before or more' % (WAIT_FLOOD, WAIT_BEFORE))

    # ---- by depth
    print('\nBy the depth of the dip at its first record (Picks waits from %s under usual):' % (
        '%d%%' % round(100 * (1 - picks['DIP'])) if picks and 'DIP' in picks else '15%'))
    out = []
    for kind, label in (('i', 'item'), ('c', 'commodity')):
        for lo, hi in WAIT_DEPTHS:
            g = [x for x in dips if x['kind'] == kind and lo <= x['depth'] < hi]
            if len(g) < WAIT_MIN_CELL:
                continue
            steps = wait_km(g)
            med = wait_median(steps)
            out.append([label, '%d to %d%%' % (100 * lo, min(100, 100 * hi)), len(g), len({x['key'] for x in g})]
                       + ['%.0f%%' % (100 * wait_back(steps, h)) for h in (8, 24, 48)]
                       + ['%.0fh' % med if med is not None else 'not half'])
    table(out, ['kind', 'under usual', 'dips', 'items', '8h', '24h', '48h', 'median'])

    # ---- what waiting 48h earns, and a price that does not come back
    print('\nWaiting %dh against selling at the dip (dips with %dh of records after them: at the target when back '
          'within them, else at the price %dh on), mean, with its range over the items:' % ((WAIT_HOURS,) * 3))
    gains, misses = {}, {'i': [], 'c': []}
    for x in dips:
        if x['follow'] < WAIT_HOURS:
            continue   # FRV-115 b6: a dip whose records end sooner could only count when it came back
        back = x['back'] and x['hours'] <= WAIT_HOURS
        p0 = (1 - x['depth']) * x['u']
        if back:
            ratio = WAIT_BACK * x['u'] / p0
        else:
            s = series[x['key']]
            ratio = s.P[s.at(x['t'] + WAIT_HOURS * 3600)] / p0
            misses[x['kind']].append(dict(x, v=ratio - 1))
        for lo, hi in WAIT_DEPTHS[:3]:
            if lo <= x['depth'] < hi:
                gains.setdefault((lo, hi), []).append(dict(x, v=ratio - 1))
    for lo, hi in WAIT_DEPTHS[:3]:
        g = gains.get((lo, hi)) or []
        if len(g) < WAIT_MIN_CELL:
            continue
        a, b = _wait_boot(g, lambda ds: statistics.mean(x['v'] for x in ds), n, rnd)
        print('  dips of %d to %d%%: %+.1f%% (%+.1f%% .. %+.1f%%), %d dips of %d items' % (
            100 * lo, 100 * hi, 100 * statistics.mean(x['v'] for x in g), 100 * a, 100 * b, len(g),
            len({x['key'] for x in g})))
    miss = ' (Picks counts a price that does not come back as %d%% lost: MISS_LOSS)' % round(100 * picks['MISS_LOSS']) \
        if picks and 'MISS_LOSS' in picks else ''
    print('Not back within %dh: the price then against the dip price, median%s:' % (WAIT_HOURS, miss))
    for kind, label in (('i', 'items'), ('c', 'commodities')):
        g = misses[kind]
        if len(g) < WAIT_MIN_CELL:
            print('  %s: %d dips, too few' % (label, len(g)))
            continue
        a, b = _wait_boot(g, lambda ds: statistics.median(x['v'] for x in ds), n, rnd)
        print('  %s: %+.0f%% (%+.0f%% .. %+.0f%%), %d dips' % (
            label, 100 * statistics.median(x['v'] for x in g), 100 * a, 100 * b, len(g)))

    # ---- the materials threshold
    recipes = _recipes(m)
    costs = WaitCosts(series, _vendor_prices(m.r), recipes)
    mat = wait_material_rows(dips, series, costs)
    cheap = picks.get('CHEAP_MATERIALS') if picks else None
    print('\nThe materials threshold (Picks crafts a wait now only with materials at %s of their usual cost or less): '
          'the dips of %d%%+ of a product with a recipe in ForeverArtisan\'s saved data (%d recipes) and every material '
          'priced: %d dips of %d products' % ('%d%%' % round(100 * cheap) if cheap else '90%', 100 * WAIT_MAT_DEPTH,
                                               len(recipes), len(mat), len({r['key'] for r in mat})))
    if not mat:
        print('  none: no recipe, or no dip of a product you can craft in these records')
        return
    rat = sorted(r['ratio'] for r in mat)
    print('  materials at the dip against their usual cost: median %.2f, quartiles %.2f .. %.2f' % (
        statistics.median(rat), rat[len(rat) // 4], rat[3 * len(rat) // 4]))
    print('What each way earned per unit, in %% of the product\'s usual price (dips with %dh of records after them; '
          'sold at the target when back within them, else at the price %dh on; 5%% cut): craft at the dip and wait / wait '
          'and craft when the price is back / craft and sell at the dip; "pays" = dips where crafting pays at the '
          'target, the ones Picks may craft for' % ((WAIT_HOURS,) * 2))
    ways = [(r, wait_ways(r)) for r in mat]
    ways = [(r, w) for r, w in ways if w]
    out = []
    for lo, hi, label in WAIT_MAT_BINS + ((0, 1.0, 'under usual (all)'), (1.0, math.inf, 'usual or over (all)'),
                                          (0, math.inf, 'all')):
        g = [(r, w) for r, w in ways if lo <= r['ratio'] < hi]
        if not g:
            continue
        pays = [(r, w) for r, w in g if wait_pays(r)]
        a, b, c = (statistics.mean(w[k] for _, w in g) for k in (0, 1, 2))
        row = [label, len(g), '%.0f%%' % (100 * sum(1 for _, w in g if w[3]) / len(g)), '%+.1f%%' % (100 * a),
               '%+.1f%%' % (100 * b), '%+.1f%%' % (100 * c), '%+.1f%%' % (100 * (a - b)), len(pays)]
        if len(pays) >= WAIT_MIN_CELL:
            d = [dict(r, v=w[0] - w[1]) for r, w in pays]
            lo_d, hi_d = _wait_boot(d, lambda ds: statistics.mean(x['v'] for x in ds), n, rnd)
            row += ['%+.1f%%' % (100 * statistics.mean(x['v'] for x in d)), '%+.1f%% .. %+.1f%%' % (100 * lo_d, 100 * hi_d)]
        else:
            row += ['%+.1f%%' % (100 * statistics.mean(w[0] - w[1] for _, w in pays)) if pays else '-', '-']
        out.append(row)
    table(out, ['materials at the dip', 'dips', 'back in 48h', 'craft now, wait', 'wait, craft later',
                'craft, sell now', 'now - later', 'pays', 'now - later', 'range'])
    pays = [(r, w) for r, w in ways if wait_pays(r)]
    if len(pays) < WAIT_MIN_CELL:
        print('  too few dips where crafting pays at the target for the threshold (%d)' % len(pays))
        return
    print('The threshold: craft now only with materials at x of their usual cost or less, else wait and craft later; '
          'what it earned over always waiting, per dip where crafting pays (%d dips of %d products), in %% of the usual '
          'price, with its range and the share of resamples where x earns the most:' % (
              len(pays), len({r['key'] for r, _ in pays})))
    by = {}
    for r, w in pays:
        by.setdefault(r['key'], []).append((r, w))
    keys = sorted(by)
    wins = {x: 0 for x in WAIT_THRESHOLDS}
    samples = []
    for _ in range(n):
        s = [p for k in (rnd.choice(keys) for _ in keys) for p in by[k]]
        vals = [_wait_threshold_gain(s, x) for x in WAIT_THRESHOLDS]
        wins[WAIT_THRESHOLDS[max(range(len(vals)), key=lambda i: vals[i])]] += 1
        samples.append(vals)
    out = []
    for i, x in enumerate(WAIT_THRESHOLDS):
        vals = sorted(v[i] for v in samples)
        out.append(['%s%s' % ('any' if x == math.inf else '%.2f' % x,
                              ' (Picks)' if cheap is not None and abs(cheap - x) < 1e-9 else ''),
                    sum(1 for r, _ in pays if r['ratio'] <= x), '%+.2f%%' % (100 * _wait_threshold_gain(pays, x)),
                    '%+.2f%% .. %+.2f%%' % (100 * vals[int(0.05 * n)], 100 * vals[int(0.95 * n) - 1]),
                    '%.0f%%' % (100 * wins[x] / n)])
    table(out, ['x', 'crafted now', 'over always waiting', 'range', 'earns the most'])


# --------------------------------------------------------------------------- holds and levels (FRV-314, FRV-316)
# The analysis FRV-285 (docs/invest-holds.md) asked whether buying and holding for more than 24h earns on the realm, and
# how the players' level spread moves. holds is its hold backtest as a command, by the strict count of flips and with
# the gate a row kind passes before the Invest tab may show it; levels is its table of the market's level brackets.
# Both read every copy given with --older, merged as flips merges them (a record of a newer copy wins) but kept lean
# (HoldData): a measurement on two months of hourly records needs 60+ copies of the saved data.

HOLD_FIELDS = SERIES_FIELDS
HOLD = {'TARGET': 0.95,        # back: the robust price at 95% of usual or more (the Flip's TARGET)
        'MARGIN': 0.10,        # a dip hold buys every unit at or under TARGET x usual x the cut / (1 + MARGIN)
        'DIP': 0.87,           # a dip hold starts at a robust price at 87% of usual or under
        'TREND': 0.02,         # a trend hold: the days before rose by 2% a day or more, ...
        'TREND_LO': 0.95, 'TREND_HI': 1.20,   # ... the price is at 95 to 120% of usual, ...
        'TREND_STOCK': 2,      # ... others list at most 2 days of buyers ...
        'TREND_OVER': 1.02,    # ... and it buys up to 2% over the robust price, 5 x the Flip's MIN_PROFIT at least
        'TREND_GOLD': 5,
        'SLIDE': -0.02,        # a slide: the days before fell by more than 2% a day
        'NEW_DIP': 0.87,       # a new dip: yesterday's price at 87% of usual or more
        'DAYS': 7, 'MIN_DAYS': 4,   # usual: the median price of the 7 days before, 4 of them priced
        'DAY_PRICES': 4,       # a day's price: the median robust price of its 4+ records with one, else its rollup
        # liquid: this many buyers a day (the Flip's until 1.264; its commodity gate is 50 since, FRV-1287, and the holds
        # stay comparable with docs/invest-holds.md)
        'MIN_BUYERS': {False: 10, True: 100},
        'THIN': 5,             # rows down to a fifth of MIN_BUYERS, thin under MIN_BUYERS
        'RECORDS': 60, 'START': 24,   # an item with 60+ records, entries from its 25th
        'CHEAP': 0.85,         # materials: a day at 85% of usual or under without a slide is a day to stock up
        'STOCK_UP': 3}         # ... with the use of the next 3 days, at most once in 3 days
HOLD_WAITS = (2, 3, 5, 7)      # the dip hold's deadline in days (FRV-285 measured 2, 3, 5; 7 is a week, FRV-320)
HOLD_TRENDS = (3, 5)           # the trend hold's days
HOLD_STOCK = (1, 2, 3, 5)      # held stock: the strict sale in h days against the strict sale now
HOLD_MATS = (2, 3, 5, 7)       # materials: bought today against the mean price of the next h days
HOLD_FOLLOW = 24.5             # hours of records by the clock a hold needs after its sale begins (a quick first check;
                               # hold_dump and hold_sell ask for FLIP_ROUNDS x 8 covered hours, FRV-355)
HOLD_GATE_DAYS, HOLD_PASS = 45, 0.95   # the gate: 45+ days of hourly records of the whole market, a gain in 95% of draws
HOLD_DRAWS = 2000              # bootstrap draws of the items (seed 7)
HOLD_USE_DAYS = 14             # materials: the craft log's use of its last 14 days
HOLD_MIN_CELL = 20             # held stock: a cell of fewer rows prints no number
HOLD_MAT_CELL = 15             # materials: a cell of fewer days prints no number
HOLD_HEAD = ['rows', 'items', 'gold put in', 'on paper', 'rest at the price then', 'strict gold', 'strict',
             'rows with a gain', 'median row', 'worst tenth']


def _key_order(key):
    s = str(key)
    return len(s), s


_DAY_OF_QUARTER = {}


def _day_of(t):
    """_day_index of t through its quarter hour (every time zone starts a day on one): millions of records"""
    q = int(t // 900)
    d = _DAY_OF_QUARTER.get(q)
    if d is None:
        d = _DAY_OF_QUARTER[q] = _day_index(q * 900)
    return d


def day_name(d):
    """a local day of _day_index as '19.11.'"""
    lt = time.localtime(d * 86400 + 43200)
    return '%d.%d.' % (lt.tm_mday, lt.tm_mon)


def _ratio(x):
    return '%+.0f%%' % (100 * x) if x is not None else '-'


def _quantile(vals, p):
    """vals sorted: the value at p (FRV-285's rule, rounded to the nearest place)"""
    return vals[min(len(vals) - 1, int(p * (len(vals) - 1) + 0.5))] if vals else None


def saved_copies(m, older=()):
    """the file and its older copies as Markets, newest first, each read when it is asked for; a copy is read once: the
    same size and saved time is the same copy (FRV-308's rule)"""
    seen = set()
    for path in [m.sv_path] + sorted(older or [], key=os.path.getmtime, reverse=True):
        ident = (os.path.getsize(path), int(os.path.getmtime(path)))
        if ident not in seen:
            seen.add(ident)
            yield m if path == m.sv_path else Market(path, m.realm_key)


class HoldData:
    """every item's deep records and daily rollups over the file and its older copies, newest first (a record or a
    rollup a newer copy has wins, as _flip_data merges them), a record kept as a tuple of HOLD_FIELDS so that 60+
    copies fit in memory. series() builds each item's FlipSeries in turn, once. keys: only these items (None: all)"""

    def __init__(self, m, older=(), feed=None, keys=None):
        self.recs, self.rolls, self.copies, self.skipped, self.keys = {}, {}, 0, 0, keys
        for c in saved_copies(m, older):
            self._take(c)
            self.copies += 1
            del c   # before the next copy is read
        self.deposits = m.r.get('deposits') or {}
        self.variants = _flip_variants(m, feed)

    def _take(self, c):
        for key, item in c.items.items():
            if self.keys is not None and key not in self.keys:
                continue
            got, own, had = self.recs.setdefault(key, {}), c.records(key), []
            for rec in own:
                t = rec['t']
                if rec['kind'] == 'r' and t and t not in got:
                    got[t] = tuple(rec.get(f) for f in HOLD_FIELDS)
            days = self.rolls.setdefault(key, {})
            for raw in ((item.get('r') if isinstance(item, dict) else None) or '').split(';'):
                f = raw.split(',')
                if len(f) < 5 or not f[0][1:]:
                    continue
                day = b36(f[0][1:])
                if day in days:
                    continue
                roll = {'day': day, 'nMin': b36(f[2]) or 0, 'sumMin': b36(f[4])}
                if len(f) > 12 and f[10]:
                    roll.update({'nOth': b36(f[10]) or 0, 'sumOth': b36(f[12])})
                had.append(roll)
            days.update((roll['day'], roll) for roll in whole_rolls(had, own))

    def series(self):
        """each item's FlipSeries (random suffix items left out, never a commodity), its records dropped as it is
        built: the data can be walked once"""
        for key in sorted(self.recs, key=_key_order):
            got, rolls = self.recs.pop(key), self.rolls.pop(key, {})
            if not got:
                continue
            recs = []
            for t in sorted(got):
                rec = dict(zip(HOLD_FIELDS, got[t]))
                rec['kind'] = 'r'
                if not rec['unchanged']:
                    del rec['unchanged']
                recs.append(rec)
            commodity = any((r.get('qty') or 0) > (r.get('n') or 0) for r in recs)
            if str(key) in self.variants and not commodity:
                self.skipped += 1
                continue
            yield FlipSeries(key, recs, [rolls[d] for d in sorted(rolls)], commodity,
                             _flip_deposit(self.deposits.get(str(key)), commodity))


def hold_days(s):
    """an item's local days (FM's DayOf): {day: {'rp': its robust prices, 'bought': FM.Buyers' units of its clean
    intervals (8h or shorter), 'cover': their minutes}}"""
    out = {}
    for i, t in enumerate(s.T):
        d = _day_of(t)
        e = out.get(d)
        if e is None:
            e = out[d] = {'rp': [], 'bought': 0.0, 'cover': 0.0}
        if s.RP[i]:
            e['rp'].append(s.RP[i])
        g = s.GAP[i]
        if g and 0 < g <= CLEAN_GAP_MIN:
            e['cover'] += g
            e['bought'] += s.B[i]   # 0 for an unchanged record
    return out


def whole_market_days(counts):
    """{day: items with records} -> (the days with hourly records of the whole market, the days left out): a day with
    under half the items of the fullest day is left out"""
    if not counts:
        return [], []
    top = max(counts.values())
    return (sorted(d for d, n in counts.items() if n >= 0.5 * top),
            sorted(d for d, n in counts.items() if n < 0.5 * top))


def hold_prices(s, days, c=HOLD):
    """an item's price of each day: the median robust price of a day with DAY_PRICES+ of them, else the daily rollup's
    (the cheapest of others' average, as FlipSeries reads it)"""
    out = {d: statistics.median(e['rp']) for d, e in days.items() if len(e['rp']) >= c['DAY_PRICES']}
    for d, p in s.rolls.items():
        if d not in out and p:
            out[d] = p
    return out


def hold_usual(prices, d, c=HOLD):
    """day d's usual price (the median price of the DAYS days before it, MIN_DAYS of them priced), the log-linear
    slope per day over those days, and yesterday's price against usual (None unknown); None without enough days"""
    prior = [(x, prices[x]) for x in range(d - c['DAYS'], d) if x in prices]
    if len(prior) < c['MIN_DAYS']:
        return None
    U = statistics.median([p for _, p in prior])
    xs, ys = [x - d for x, _ in prior], [math.log(p) for _, p in prior]
    mx, my = sum(xs) / len(xs), sum(ys) / len(ys)
    den = sum((x - mx) ** 2 for x in xs)
    slope = sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / den if den else 0.0
    y1 = prices.get(d - 1)
    return U, slope, (y1 / U if y1 else None)


def _hold_dep(s, units, price, t):
    """the 8h deposit of one unit of a listing of `units` at t (the AddOn's), DEPOSIT_SHARE of the price unknown"""
    d = s.deposit_of(units, price, t)
    return FLIP['DEPOSIT_SHARE'] * price if d is None else d


def hold_dump(s, t, units, price=None):
    """the strict sale of `units` from t (the count of flips, on covered hours since FRV-355): FLIP_ROUNDS listings
    of 8 covered hours, each at the first covered moment after the one before ended, 1c under the robust price then
    and never above the one before, a unit left after a listing losing its 8h deposit, what is left after them at
    FLIP_HAIRCUT of the last price; all after the cut: (gold, the last price, the units sold). None without
    FLIP_ROUNDS x 8 covered hours of records after t, as the strict count of flips leaves such a row out"""
    if s.covered_hours(t, FLIP_ROUNDS * 8) < FLIP_ROUNDS * 8 - 1e-6:
        return None
    gold = sold = 0.0
    left = float(units)
    for _ in range(FLIP_ROUNDS):
        if left <= 1e-6:
            break
        # on covered hours (FRV-355): at the first moment after t inside a clean record interval
        start = s.next_covered(t)
        if start is None:
            break
        t = start
        j = s.idx(t)
        rp = s.RP[j] if j >= 0 else None
        if rp:
            price = max(1, int(rp) - 1) if price is None else max(1, min(price, int(rp) - 1))
        if price is None:
            break
        sd, t_end, _ = s.listing(t, left, price)
        gold += sd * price * (1 - AH_CUT)
        left -= sd
        sold += sd
        if left > 1e-6:
            gold -= _hold_dep(s, left, price, t) * left
        t = t_end
    if left > 1e-6 and price:
        gold += left * FLIP_HAIRCUT * price * (1 - AH_CUT)
    return gold, price, sold


def hold_sell(s, t0, units, U, batch, deadline, c=HOLD):
    """the dip hold's sale (FRV-285): every 8h from 8h after the buy until the deadline, while the robust price is at
    TARGET of usual or more, one 8h listing of up to `batch` units at the lower of (the robust price - 1c) and usual, a
    unit it did not sell losing its deposit; at the deadline the strict sale of the rest (hold_dump). {'gold': all of
    it after the cut and the deposits, 'first': hours to the first listing (None: none), 'sold': units sold before the
    deadline, 'lost': their listings' deposits, 'left': units left at the deadline, 'market': the gold with those
    valued at the robust price of the deadline after the cut, no haircut}. None without FLIP_ROUNDS x 8 covered hours
    of records after the deadline (or after the last listing, when it ran past the deadline), whatever sold before:
    the row is left out, as flips leaves a row out (FRV-355)"""
    left, gold, lost, sold, first = float(units), 0.0, 0.0, 0.0, None
    t = t0 + 8 * 3600
    while left > 1e-6 and t < deadline:
        j = s.idx(t)
        rp = s.RP[j] if j >= 0 else None
        if rp and rp >= c['TARGET'] * U:
            if first is None:
                first = (t - t0) / 3600
            price = max(1, min(int(rp) - 1, int(U)))
            lot = min(left, batch)
            # 8 covered hours (FRV-355): a listing that runs through a night without scans ends after it, and the next
            # one waits for it
            sd, t_end, _ = s.listing(t, lot, price)
            dep = _hold_dep(s, lot, price, t) * (lot - sd)
            gold += sd * price * (1 - AH_CUT) - dep
            lost += dep
            left -= sd
            sold += sd
            t = max(t + 8 * 3600, t_end)
        else:
            t += 8 * 3600
    end = max(t, deadline)
    if s.covered_hours(end, FLIP_ROUNDS * 8) < FLIP_ROUNDS * 8 - 1e-6:
        return None
    rest = hold_dump(s, end, left)[0] if left > 1e-6 else 0.0
    j = s.idx(end)
    market = left * (s.RP[j] or 0) * (1 - AH_CUT) if left > 1e-6 and j >= 0 else 0.0
    return {'gold': gold + rest, 'first': first, 'sold': sold, 'lost': lost, 'left': max(0.0, left),
            'market': gold + market}


def hold_back(s, i0, U, hours, c=HOLD):
    """the hours until the robust price is first back at TARGET of usual after record i0, None when not within `hours`"""
    for j in range(i0 + 1, len(s.T)):
        h = (s.T[j] - s.T[i0]) / 3600
        if h > hours:
            return None
        if s.RP[j] and s.RP[j] >= c['TARGET'] * U:
            return h
    return None


def _hold_buy(ladder, limit, most):
    """every unit of the ladder at or under limit, at most `most` of them: (units, cost)"""
    units = cost = 0
    for u, q in ladder:
        if u > limit or units >= most:
            break
        take = min(q, most - units)
        units, cost = units + take, cost + take * u
    return units, cost


def _hold_item(s):
    """an item a hold reads: RECORDS+ records and a median robust price of the Flip's MIN_USUAL or more"""
    if len(s.T) < HOLD['RECORDS']:
        return False
    ps = [p for p in s.RP if p]
    return bool(ps) and statistics.median(ps) >= FLIP['MIN_USUAL']


def hold_rows(s, prices, c=HOLD, waits=HOLD_WAITS, trends=HOLD_TRENDS, skipped=None):
    """the dip and trend holds of one item (FRV-285's h1_hold.py) on its hourly records, the ladder estimated as flips
    estimates it, one hold of the item at a time per strategy (busy until a day after its deadline):
    {('dip', days) or ('trend', days): [row]}. A row's gold is the strict count less the cost; a hold whose strict sale
    has no FLIP_ROUNDS x 8 covered hours of records is left out and counted in `skipped` ({kind: rows}, FRV-355)"""
    out = {('dip', w): [] for w in waits}
    out.update({('trend', d): [] for d in trends})
    if not _hold_item(s):
        return out
    com = bool(s.commodity)
    busy, usual, last_t = dict.fromkeys(out, 0), {}, s.T[-1]
    cut = 1 - AH_CUT
    for i in range(c['START'], len(s.T)):
        t0, rp0 = s.T[i], s.RP[i]
        if not rp0:
            continue
        d = _day_of(t0)
        if d not in usual:
            usual[d] = hold_usual(prices, d, c)
        if not usual[d]:
            continue
        U, slope, y1 = usual[d]
        dev = rp0 / U
        dip = dev <= c['DIP']
        trend = slope >= c['TREND'] and c['TREND_LO'] <= dev <= c['TREND_HI']
        if not (dip or trend):
            continue
        todo = [v for v in out if busy[v] <= t0 and (dip if v[0] == 'dip' else trend)
                and (last_t - t0) / 3600 >= v[1] * 24 + HOLD_FOLLOW]
        if not todo:
            continue
        st = s.signals(i)
        buyers = st.get('buyers') or 0
        if buyers < c['MIN_BUYERS'][com] / c['THIN']:
            continue
        lad = s.ladder(i)
        if not lad:
            continue
        listed = sum(q for _, q in lad)
        batch = max(1, int(math.floor(FLIP['BATCH'][com] * buyers * 8 / 24)))   # one 8h listing's units
        st['floor'] = 1 if com else 100
        flip, why = flip_rule(lad, st, strategies=('dip',))[:2]
        base = {'key': s.key, 't': t0, 'c': com, 'U': U, 'rp': rp0, 'dev': dev, 'slope': slope, 'y1': y1,
                'stock': listed / buyers, 'flip': bool(flip), 'why': None if flip else why,
                'thin': buyers < c['MIN_BUYERS'][com]}
        for v in todo:
            kind, days = v
            if kind == 'dip':
                units, cost = _hold_buy(lad, c['TARGET'] * U * cut / (1 + c['MARGIN']), batch)
                if units < 1:
                    continue
                paper = units * int(c['TARGET'] * U) * cut - cost
                if paper < FLIP['MIN_PROFIT']:
                    continue
                deadline = t0 + days * 86400
                sale = hold_sell(s, t0, units, U, batch, deadline, c)
                if sale is None:   # bought, so the item is busy; only its sale has no count
                    busy[v] = deadline + 86400
                    if skipped is not None:
                        skipped[v] = skipped.get(v, 0) + 1
                    continue
                r = dict(base, units=units, cost=cost, paper=paper, gold=sale['gold'] - cost,
                         market=sale['market'] - cost, back=hold_back(s, i, U, days * 24, c))
                busy[v] = deadline + 86400
            else:
                if listed > c['TREND_STOCK'] * buyers:
                    continue
                units, cost = _hold_buy(lad, rp0 * c['TREND_OVER'], batch)
                if units < 1 or cost < FLIP['MIN_PROFIT'] * c['TREND_GOLD']:
                    continue
                t1 = t0 + days * 86400
                rp1 = s.RP[s.idx(t1)]
                dump = hold_dump(s, t1, units)
                if dump is None:
                    busy[v] = t1 + 86400
                    if skipped is not None:
                        skipped[v] = skipped.get(v, 0) + 1
                    continue
                r = dict(base, units=units, cost=cost, gold=dump[0] - cost, rp1=rp1,
                         paper=units * (rp1 or rp0) * cut - cost)
                busy[v] = t1 + 86400
            out[v].append(r)
    return out


def hold_stock(s, prices, c=HOLD, hours=HOLD_STOCK, skipped=None):
    """stock you hold already (FRV-285's s1_sellwait.py): one listing's units of a liquid item at its first record of a
    day from 12:00 on, sold now or in h days by the strict sale, nothing bought: [{'now': gold, 'later': {h: gold}}].
    A sale without FLIP_ROUNDS x 8 covered hours of records after it is left out (a row without 'now', an h without
    'later') and counted in `skipped` ({'now' or h: rows}, FRV-355)"""
    rows = []
    if not _hold_item(s):
        return rows
    com = bool(s.commodity)
    firsts = {}
    for i, t in enumerate(s.T):
        if s.RP[i]:
            d = _day_of(t)
            if d not in firsts and time.localtime(t).tm_hour >= 12:
                firsts[d] = i
    last_t = s.T[-1]
    for d, i in sorted(firsts.items()):
        if i < c['START']:
            continue
        u = hold_usual(prices, d, c)
        t0 = s.T[i]
        if not u or (last_t - t0) / 3600 < 24 + HOLD_FOLLOW:
            continue
        buyers = s.signals(i).get('buyers') or 0
        if buyers < c['MIN_BUYERS'][com]:
            continue
        U, slope, y1 = u
        n = max(1, int(math.floor(FLIP['BATCH'][com] * buyers * 8 / 24)))
        now = hold_dump(s, t0, n)
        if now is None:
            if skipped is not None:
                skipped['now'] = skipped.get('now', 0) + 1
            continue
        r = {'key': s.key, 't': t0, 'c': com, 'dev': s.RP[i] / U, 'slope': slope, 'y1': y1, 'n': n,
             'value': n * s.RP[i] * (1 - AH_CUT), 'now': now[0], 'later': {}}
        for h in hours:
            if (last_t - t0) / 3600 >= h * 24 + HOLD_FOLLOW:
                later = hold_dump(s, t0 + h * 86400, n)
                if later is None:
                    if skipped is not None:
                        skipped[h] = skipped.get(h, 0) + 1
                else:
                    r['later'][h] = later[0]
        rows.append(r)
    return rows


def hold_material_days(s, days, prices, c=HOLD, ahead=max(HOLD_MATS)):
    """a material's days (FRV-285's d2_panel.py): each day with a price and a usual one, its price against usual, the
    trend and the prices of the next `ahead` days; none for an item with under 8 priced days, no day with 12h of clean
    intervals, a median price under the Flip's MIN_USUAL or under 2 buyers a day (20 for a commodity)"""
    if len(prices) < 8:
        return []
    bd = [e['bought'] / e['cover'] * 1440 for e in days.values() if e['cover'] >= 12 * 60]
    if not bd or statistics.median(list(prices.values())) < FLIP['MIN_USUAL']:
        return []
    if statistics.median(bd) < (20 if s.commodity else 2):
        return []
    out = []
    for d in sorted(prices):
        u = hold_usual(prices, d, c)
        if u:
            out.append({'key': str(s.key), 'd': d, 'p': prices[d], 'dev': prices[d] / u[0], 'slope': u[1],
                        'path': [prices.get(d + h) for h in range(1, ahead + 1)]})
    return out


def craft_use(m, days=HOLD_USE_DAYS):
    """the craft log (R.crafts): ({material key: units your crafts used a day over the log's last `days` days}, its
    lines, its first and last time)"""
    used, first, last, lines = {}, None, None, 0
    for line in as_list(m.r.get('crafts')):
        f = str(line).split(',')
        if len(f) < 7:
            continue
        try:
            t = int(f[0])
        except ValueError:
            continue
        lines += 1
        first = t if first is None else min(first, t)
        last = t if last is None else max(last, t)
        for part in f[6].split('/'):
            b = part.split(':')
            if len(b) >= 2 and b[0]:
                try:
                    used.setdefault(b[0], []).append((t, float(b[1])))
                except ValueError:
                    pass
    if not lines:
        return {}, 0, None, None
    span = min(float(days), max(1.0, (last - first) / 86400))
    return ({k: sum(u for t, u in v if t >= last - days * 86400) / span for k, v in used.items()}, lines, first,
            last)


def material_saving(o, h):
    """bought on the day against buying as needed over the next h days: the mean of their prices / the day's - 1"""
    path = [p for p in o['path'][:h] if p]
    return sum(path) / len(path) / o['p'] - 1 if path else None


def hold_boot(rows, draws=HOLD_DRAWS, seed=7, num=lambda r: r['gold'], den=lambda r: r['cost']):
    """the bootstrap over the items (an item drawn with all its rows): the 5% and 95% points of sum(num) / sum(den)
    and the share of the draws above zero; None for fewer than 8 items"""
    by = {}
    for r in rows:
        e = by.setdefault(r['key'], [0.0, 0.0])
        e[0] += num(r)
        e[1] += den(r)
    if len(by) < 8 or draws < 1:
        return None
    vals = [by[k] for k in sorted(by, key=_key_order)]
    rng, out = random.Random(seed), []
    for _ in range(draws):
        g = c = 0.0
        for v in rng.choices(vals, k=len(vals)):
            g += v[0]
            c += v[1]
        out.append(g / c if c else 0.0)
    out.sort()
    return out[int(0.05 * draws)], out[min(draws - 1, int(0.95 * draws))], sum(1 for x in out if x > 0) / draws


def _boot_text(b):
    return '%s to %s, a gain in %.0f%% of draws' % (_ratio(b[0]), _ratio(b[1]), 100 * b[2]) if b else '-'


def hold_line(rows):
    """a table line of hold rows: rows, items, gold put in, on paper (every unit sold at the target, a trend at the
    robust price of its sale day), the rest at the price then (what sold, the rest at the robust price of the
    deadline after the cut), the strict gold and its share of the gold in, the rows with a gain, the median row and the
    worst tenth (strict gold / cost)"""
    if not rows:
        return [0, 0] + ['-'] * 8
    cost = sum(r['cost'] for r in rows)
    gold = sum(r['gold'] for r in rows)
    roi = sorted(r['gold'] / r['cost'] for r in rows)
    return [len(rows), len({r['key'] for r in rows}), money(cost), _pct(sum(r['paper'] for r in rows), cost),
            _pct(sum(r.get('market', r['paper']) for r in rows), cost), money(gold), _pct(gold, cost),
            '%.0f%%' % (100 * sum(1 for r in rows if r['gold'] > 0) / len(rows)), _ratio(statistics.median(roi)),
            _ratio(_quantile(roi, 0.1))]


def _back24(r):
    return r.get('back') is not None and r['back'] <= 24


def _hold_table(title, rows, cuts, draws, boot=True, back=False):
    """one table of hold rows: a line per cut, with the share back within 24h (a dip) and the range over the items"""
    print('\n%s (%d rows)' % (title, len(rows)))
    out = []
    for name, f in cuts:
        sel = [r for r in rows if f(r)]
        line = [name] + hold_line(sel)
        if back:
            line.append('%.0f%%' % (100 * sum(1 for r in sel if _back24(r)) / len(sel)) if sel else '-')
        if boot:
            line.append(_boot_text(hold_boot(sel, draws)))
        out.append(line)
    table(out, [''] + HOLD_HEAD + (['back within 24h'] if back else []) + (['90% range over items'] if boot else []))


def hold_gate(rows, mid, days, draws=HOLD_DRAWS, seed=7):
    """the gate of a row kind (docs/invest-holds.md, Measuring again) on its rows: it passes when their strict gold is
    above zero in both halves (split at mid, the median entry of the strategy's rows) and in HOLD_PASS of the bootstrap
    draws, on HOLD_GATE_DAYS+ days of hourly records of the whole market. 'gold' says the gold alone passes"""
    half = [[r for r in rows if r['t'] < mid], [r for r in rows if r['t'] >= mid]]
    b = hold_boot(rows, draws, seed)
    g = {'rows': len(rows), 'cost': sum(r['cost'] for r in rows), 'gold': sum(r['gold'] for r in rows),
         'halves': [(sum(r['gold'] for r in h), sum(r['cost'] for r in h)) for h in half],
         'share': b[2] if b else None, 'days': days}
    g['gold_ok'] = bool(rows) and all(x[0] > 0 for x in g['halves']) and (b is not None and b[2] >= HOLD_PASS)
    g['pass'] = g['gold_ok'] and days >= HOLD_GATE_DAYS
    return g


def hold_gate_line(name, g, draws=HOLD_DRAWS):
    """the gate's line of a row kind: PASSES, NOT YET (the gold passes, too few days) or FAILS, with its numbers"""
    verdict = 'PASSES' if g['pass'] else 'NOT YET (the gold passes, the days do not)' if g['gold_ok'] else 'FAILS'
    halves = ', '.join('%s %s' % (n, _pct(x[0], x[1]) if x[1] else '-') for n, x in zip(('first half', 'second half'),
                                                                                      g['halves']))
    share = '%.0f%%' % (100 * g['share']) if g['share'] is not None else '- (under 8 items)'
    return ('%s: %s. %d rows, strict gold %s on %s (%s), %s, a gain in %s of %d draws; %d days of hourly records of '
            'the whole market (%d+ asked for a pass)' % (name, verdict, g['rows'], money(g['gold']), money(g['cost']),
                                                         _pct(g['gold'], g['cost']), halves, share, draws, g['days'],
                                                         HOLD_GATE_DAYS))


def _stock_cell(rows, h, draws=0):
    """held stock: the gold of the strict sale in h days against now (+ = waiting pays), the median row, the share of
    rows better, with draws the range over the items"""
    rows = [r for r in rows if h in r['later'] and r['now'] > 0]
    if len(rows) < HOLD_MIN_CELL:
        return '-'
    a, b = sum(r['later'][h] for r in rows), sum(r['now'] for r in rows)
    x = sorted(r['later'][h] / r['now'] - 1 for r in rows)
    out = '%d: %s (median %s, better in %.0f%%)' % (len(rows), _ratio(a / b - 1), _ratio(statistics.median(x)),
                                                     100 * sum(1 for v in x if v > 0) / len(x))
    if draws:
        bt = hold_boot(rows, draws, num=lambda r: r['later'][h] - r['now'], den=lambda r: r['now'])
        out += ' [%s to %s]' % (_ratio(bt[0]), _ratio(bt[1])) if bt else ''
    return out


def _material_cell(rows, h):
    x = [v for v in (material_saving(o, h) for o in rows) if v is not None]
    if len(x) < HOLD_MAT_CELL:
        return '-'
    return '%d: %s (median %s, saves in %.0f%%)' % (len(x), _ratio(sum(max(-0.9, min(3, v)) for v in x) / len(x)),
                                                    _ratio(statistics.median(x)), 100 * sum(1 for v in x if v > 0) / len(x))


def _hold_left_out(rows, later=''):
    """the rows a hold left out for want of 24 covered hours of records after its sale (FRV-355), as a clause"""
    parts = (['%d rows' % rows] if rows else []) + ([later] if later else [])
    return ', left out without 24 covered hours of records after the sale: %s' % '; '.join(parts) if parts else ''


def cmd_holds(m, args):
    feed = args.feed or os.path.join(os.path.dirname(args.addon), 'ForeverFreeMarket_DataFeed', 'Feed.lua')
    draws = max(0, args.draws)
    data = HoldData(m, args.older, feed)
    holds = {('dip', w): [] for w in HOLD_WAITS}
    holds.update({('trend', d): [] for d in HOLD_TRENDS})
    use, log_lines, log_first, log_last = craft_use(m)
    stock, mats, counts = [], [], {}
    skipped, stock_skipped = {}, {}   # the sales without 24 covered hours of records after them (FRV-355)
    items = 0
    first = last = None
    for s in data.series():
        items += 1
        first = s.T[0] if first is None else min(first, s.T[0])
        last = s.T[-1] if last is None else max(last, s.T[-1])
        days = hold_days(s)
        for d in days:
            counts[d] = counts.get(d, 0) + 1
        prices = hold_prices(s, days)
        for v, rows in hold_rows(s, prices, skipped=skipped).items():
            holds[v].extend(rows)
        stock.extend(hold_stock(s, prices, skipped=stock_skipped))
        if str(s.key) in use:
            mats.extend(hold_material_days(s, days, prices))
    if not items:
        print('No deep records yet: a hold needs the per-scan records of a few days.')
        return
    whole, left_out = whole_market_days(counts)
    _say('Holds longer than 24h (FRV-285, as a command FRV-314): records from %s to %s (%.1f days, %d items, %d random '
         'suffix items left out), the file and %d older copies. Hourly records of the whole market on %d days (%s to '
         '%s); %d days have under half the items of the fullest day: no days of the whole market for the gate, their '
         'records still count for the holds'
         % (when(first), when(last), (last - first) / 86400, items, data.skipped, data.copies - 1, len(whole),
            day_name(whole[0]), day_name(whole[-1]), len(left_out)))
    _say('\nA hold buys at the listed prices (the ladder estimated from the hourly record, as flips does there) at most '
         'one 8h listing\'s units (the Flip\'s batch) and sells through the sale simulator of flips. Usual = the median '
         'price of the 7 days before (a day\'s price: the median robust price of its 4+ records, else its daily rollup; '
         '4 of the 7 days needed), the trend = the log-linear slope per day over them, a slide = under -2%% a day. '
         'On paper = every unit sold at the target (a trend: at the robust price of its sale day); rest at the price '
         'then = what sold, the rest at the robust price of the deadline after the cut; strict = the count of flips: '
         'three listings of 8 covered hours (the clock runs only inside record intervals of at most 8h, FRV-355; a hold\'s '
         'own listings the same) 1c under the robust price then (never above the one before), a unit not sold losing '
         'its deposit each time, what is left at half its last price; a sale without 24 covered hours of records '
         'after it is left out and its rows counted ("left out"), as flips does. Liquid = at least MIN_BUYERS (10 '
         'buyers a day, a commodity 100), thin = a fifth of that up to it. The range: the 5%% and 95%% points of strict gold / cost over '
         '%d draws of the items (an item with all its rows, seed 7)' % draws)
    _say('\nDip hold: at a robust price at %d%% of usual or under, every unit at or under %d%% of usual x %.2f / %.2f '
         '(10%% over the cost after the cut), paper profit 1s or more; then every 8h from 8h after the buy, while the '
         'robust price is at %d%% of usual or more, one 8h listing of up to a batch at the lower of the robust price - 1c '
         'and usual (a unit not sold loses its deposit); at the deadline the strict sale of the rest. One hold of an '
         'item at a time (busy until a day after its deadline). The Flip\'s Dip: the rule (flip_rule, the Dip alone) on '
         'the same record and ladder'
         % (100 * HOLD['DIP'], 100 * HOLD['TARGET'], 1 - AH_CUT, 1 + HOLD['MARGIN'], 100 * HOLD['TARGET']))
    mids = {}
    for v, rows in holds.items():
        mids[v] = statistics.median([r['t'] for r in rows]) if rows else 0
    for w in HOLD_WAITS:
        rows, mid = holds[('dip', w)], mids[('dip', w)]
        print('\n\n######## Dip hold, wait up to %d days: %d rows%s%s' % (
            w, len(rows), _hold_left_out(skipped.get(('dip', w))), ', entries %s to %s, halves split at %s' % (
                when(min(r['t'] for r in rows)), when(max(r['t'] for r in rows)), when(mid)) if rows else ''))
        if not rows:
            continue
        _hold_table('== all', rows, [('all', lambda r: True), ('commodities', lambda r: r['c']),
                                     ('items', lambda r: not r['c']), ('liquid', lambda r: not r['thin']),
                                     ('thin', lambda r: r['thin']), ('first half', lambda r: r['t'] < mid),
                                     ('second half', lambda r: r['t'] >= mid)], draws, back=True)
        liquid = [r for r in rows if not r['thin']]
        _hold_table('== liquid: the Flip\'s Dip takes it at the same record, or refuses it', liquid,
                    [('the Flip\'s Dip takes it', lambda r: r['flip']), ('the Dip refuses it', lambda r: not r['flip'])],
                    draws, back=True)
        refused = [r for r in liquid if not r['flip']]
        why = {}
        for r in refused:
            why.setdefault(r['why'] or '?', 0)
            why[r['why'] or '?'] += 1
        _hold_table('== liquid rows the Dip refuses, by its reason', refused,
                    [(k, (lambda k: lambda r: (r['why'] or '?') == k)(k)) for k in sorted(why, key=lambda k: -why[k])],
                    draws, boot=False, back=True)
        slide, new = HOLD['SLIDE'], HOLD['NEW_DIP']
        _hold_table('== liquid rows the Dip refuses, split', refused, [
            ('commodities', lambda r: r['c']), ('items', lambda r: not r['c']),
            ('the trend before: falling over 2% a day (a slide)', lambda r: r['slope'] < slide),
            ('  -2 to +2% a day', lambda r: slide <= r['slope'] < HOLD['TREND']),
            ('  rising 2% a day or more', lambda r: r['slope'] >= HOLD['TREND']),
            ('a new dip (yesterday at 87% of usual or more)', lambda r: r['y1'] is not None and r['y1'] >= new),
            ('  an older one (yesterday under 87%)', lambda r: r['y1'] is not None and r['y1'] < new),
            ('cost up to 1g', lambda r: r['cost'] <= 10000), ('  1 to 5g', lambda r: 10000 < r['cost'] <= 50000),
            ('  over 5g', lambda r: r['cost'] > 50000),
            ('back at 95% of usual within 8h', lambda r: r['back'] is not None and r['back'] <= 8),
            ('  8 to 24h', lambda r: r['back'] is not None and 8 < r['back'] <= 24),
            ('  24 to 48h', lambda r: r['back'] is not None and 24 < r['back'] <= 48),
            ('  later, within the wait', lambda r: r['back'] is not None and r['back'] > 48),
            ('  not within the wait', lambda r: r['back'] is None),
            ('without a slide: commodities', lambda r: r['c'] and r['slope'] >= slide),
            ('  items', lambda r: not r['c'] and r['slope'] >= slide)], draws, back=True)
    _say('\n\nTrend hold: the 7 days before rose by %d%% a day or more, the robust price at %d to %d%% of usual, others '
         'list at most %d days of buyers; every unit up to %d%% over the robust price (a batch at most, 5s or more), '
         'held the days, then the strict sale' % (100 * HOLD['TREND'], 100 * HOLD['TREND_LO'], 100 * HOLD['TREND_HI'],
                                                  HOLD['TREND_STOCK'], round(100 * (HOLD['TREND_OVER'] - 1))))
    for d in HOLD_TRENDS:
        rows, mid = holds[('trend', d)], mids[('trend', d)]
        print('\n######## Trend hold, %d days: %d rows%s%s' % (
            d, len(rows), _hold_left_out(skipped.get(('trend', d))), ', entries %s to %s, halves split at %s' % (
                when(min(r['t'] for r in rows)), when(max(r['t'] for r in rows)), when(mid)) if rows else ''))
        if not rows:
            continue
        _hold_table('== all', rows, [('all', lambda r: True), ('commodities', lambda r: r['c']),
                                     ('items', lambda r: not r['c']), ('liquid', lambda r: not r['thin']),
                                     ('thin', lambda r: r['thin']), ('first half', lambda r: r['t'] < mid),
                                     ('second half', lambda r: r['t'] >= mid)], draws)
        _hold_table('== liquid, by the trend and by the stock listed', [r for r in rows if not r['thin']], [
            ('rising 2 to 5% a day', lambda r: r['slope'] < 0.05), ('  5% a day or more', lambda r: r['slope'] >= 0.05),
            ('stock under half a day of buyers', lambda r: r['stock'] < 0.5),
            ('  half a day to a day', lambda r: 0.5 <= r['stock'] < 1), ('  1 to 2 days', lambda r: r['stock'] >= 1)],
            draws)
    # ---- held stock
    _say('\n\n######## Stock you hold already: one listing\'s units (the Flip\'s batch) of a liquid item at its first '
         'record of a day from 12:00 on, nothing bought: the strict sale in h days against the strict sale now (the '
         'gold of all rows; + = waiting pays), the median row, the share of rows better, for 2 and 3 days the range '
         'over the items. %d rows of %d items%s; the strict sale now brings %s against the robust price after the cut'
         % (len(stock), len({r['key'] for r in stock}), _hold_left_out(stock_skipped.get('now'), ', '.join(
             '%d sales in %d day%s' % (stock_skipped[h], h, '' if h == 1 else 's') for h in HOLD_STOCK
             if stock_skipped.get(h))),
            _pct(sum(r['now'] for r in stock) - sum(r['value'] for r in stock), sum(r['value'] for r in stock))))
    cases = [('all', lambda r: True),
             ('under 85% of usual, no slide, a new dip (yesterday at 87%+)',
              lambda r: r['dev'] < 0.85 and r['slope'] >= HOLD['SLIDE'] and r['y1'] is not None
              and r['y1'] >= HOLD['NEW_DIP']),
             ('  no slide, under 87% since yesterday or longer', lambda r: r['dev'] < 0.85 and r['slope'] >= HOLD['SLIDE']
              and r['y1'] is not None and r['y1'] < HOLD['NEW_DIP']),
             ('  after a slide', lambda r: r['dev'] < 0.85 and r['slope'] < HOLD['SLIDE']),
             ('95 to 105% of usual, a flat trend (the drift)',
              lambda r: 0.95 <= r['dev'] < 1.05 and HOLD['SLIDE'] <= r['slope'] < HOLD['TREND']),
             ('over 120% of usual', lambda r: r['dev'] >= 1.2)]
    for name, sel in (('commodities', [r for r in stock if r['c']]), ('items', [r for r in stock if not r['c']])):
        print()
        table([[n] + [_stock_cell([r for r in sel if f(r)], h, draws if h in (2, 3) else 0) for h in HOLD_STOCK]
               for n, f in cases], [name] + ['in %d day%s' % (h, '' if h == 1 else 's') for h in HOLD_STOCK])
    # ---- materials
    _say('\n\n######## Materials for your own crafts (no sale: no cut, no deposit): a material of the craft log bought on '
         'a day against buying it as needed over the next days (the mean of their prices; + = the day is cheaper): '
         'days, the mean saving, the median, the share of days it saved. The craft log: %d lines%s, %d materials'
         % (log_lines, ' from %s to %s' % (when(log_first), when(log_last)) if log_lines else '', len(use)))
    if mats:
        cuts = [('under 75% of usual', lambda o: o['dev'] < 0.75)]
        for lo, hi in ((0.75, 0.85), (0.85, 0.92)):
            band = '%d to %d%%' % (100 * lo, 100 * hi)
            cuts += [(band, (lambda lo, hi: lambda o: lo <= o['dev'] < hi)(lo, hi)),
                     ('  no slide', (lambda lo, hi: lambda o: lo <= o['dev'] < hi and o['slope'] >= HOLD['SLIDE'])(lo, hi)),
                     ('  after a slide', (lambda lo, hi: lambda o: lo <= o['dev'] < hi and o['slope'] < HOLD['SLIDE'])(lo, hi))]
        cuts += [('92 to 108%', lambda o: 0.92 <= o['dev'] < 1.08), ('over 108%', lambda o: o['dev'] >= 1.08)]
        table([[n] + [_material_cell([o for o in mats if f(o)], h) for h in HOLD_MATS] for n, f in cuts],
              ['the price of the day'] + ['next %d days' % h for h in HOLD_MATS])
        # in gold, on your own use: a cheap day without a slide buys the next days' use, at most once in those days
        out, buys, put, saved = [], 0, 0.0, 0.0
        for k, u in sorted(use.items(), key=lambda x: -x[1]):
            if u <= 0:
                continue
            last_d, cost, save, n = None, 0.0, 0.0, 0
            for o in sorted((o for o in mats if o['key'] == k and o['dev'] <= HOLD['CHEAP']
                             and o['slope'] >= HOLD['SLIDE']), key=lambda o: o['d']):
                x = material_saving(o, HOLD['STOCK_UP'])
                if (last_d is not None and o['d'] - last_d < HOLD['STOCK_UP']) or x is None:
                    continue
                last_d = o['d']
                cost += HOLD['STOCK_UP'] * u * o['p']
                save += HOLD['STOCK_UP'] * u * o['p'] * x
                n += 1
            if n:
                out.append([m.name(k), n, '%.0f' % (HOLD['STOCK_UP'] * u), money(cost), money(save), _pct(save, cost)])
                buys, put, saved = buys + n, put + cost, saved + save
        _say('\nIn gold on your use of the last %d days of the log: on a day at %d%% of usual or under without a slide '
             'buy what the next %d days use, at most once in %d days' % (HOLD_USE_DAYS, 100 * HOLD['CHEAP'],
                                                                         HOLD['STOCK_UP'], HOLD['STOCK_UP']))
        if out:
            table(sorted(out, key=lambda x: -x[1])[:15], ['material', 'buys', 'units a buy', 'gold put in', 'saved', ''])
        print('all: %d buys, %s put in, %s saved (%s)' % (buys, money(put), money(saved), _pct(saved, put)))
    else:
        print('  no material of the craft log has the days a price needs')
    # ---- the gate
    _say('\n\n######## The gate (docs/invest-holds.md, Measuring again): a row kind passes when its strict gold is above '
         'zero in both halves of its entries and in %d%% of the draws, on %d+ days of hourly records of the whole '
         'market. Its rows: liquid rows the Flip\'s Dip refuses (the Invest tab never shows a row the Dip takes), of a '
         'dip hold only those whose price was not back at 95%% of usual within 24h (one back within 24h is a Dip, not a '
         'hold); the halves split at the median entry of all the strategy\'s rows' % (100 * HOLD_PASS, HOLD_GATE_DAYS))
    for v, rows in holds.items():
        gate = [r for r in rows if not r['thin'] and not r['flip'] and not (v[0] == 'dip' and _back24(r))]
        name = 'Dip hold, wait up to %d days' % v[1] if v[0] == 'dip' else 'Trend hold, %d days' % v[1]
        print(hold_gate_line(name, hold_gate(gate, mids[v], len(whole), draws), draws))


LEVEL_BRACKETS = ((1, 19), (20, 29), (30, 39), (40, 49), (50, 60))
LEVEL_COVER = 6 * 60   # an item's day counts with 6h+ of clean intervals (its buyers a day)
LEVEL_INDEX_MIN = 5    # a price index of fewer items is not printed
LEVEL_TREND_DAYS = 9   # the last third of the days against the first needs 9+ days
LEVEL_TABLES = (('every item with a level', lambda e: True),
                ('gear a player wears (armor and weapons with a required level)',
                 lambda e: e.get('class') in (2, 4) and (e.get('req') or 0) > 0),
                ('consumables with a required level (potions, food, scrolls, bandages)',
                 lambda e: e.get('class') == 0 and (e.get('req') or 0) > 0),
                ('trade goods and reagents (by their item level)', lambda e: e.get('class') in (5, 7)))


def read_item_tables(paths):
    """the client's item tables (wago.tools, product wowf, as CSV), each file by its header: ItemSparse.csv's ID,
    RequiredLevel and ItemLevel, Item.csv's ID and ClassID -> {item ID: {'req', 'ilvl', 'class'}}"""
    out = {}
    for path in paths:
        with open(path, newline='', encoding='utf-8') as fh:
            rows = csv.DictReader(fh)
            cols = set(rows.fieldnames or [])
            if 'ID' not in cols or not cols & {'RequiredLevel', 'ItemLevel', 'ClassID'}:
                sys.exit('%s: no ID column with RequiredLevel and ItemLevel (ItemSparse.csv) or ClassID (Item.csv)'
                         % path)
            for row in rows:
                try:
                    e = out.setdefault(str(int(row['ID'])), {})
                except (TypeError, ValueError):
                    continue
                for col, name in (('RequiredLevel', 'req'), ('ItemLevel', 'ilvl'), ('ClassID', 'class')):
                    if row.get(col) not in (None, ''):
                        try:
                            e[name] = int(row[col])
                        except ValueError:
                            pass
    return out


def item_level(e):
    """an item's level: its required level, else its item level (trade goods and reagents have none: the level of the
    zone they come from); None without either"""
    if not e:
        return None
    if (e.get('req') or 0) > 0:
        return e['req']
    return e.get('ilvl') or None


def level_bracket(level):
    """'1-19' to '50-60'; None for no level or one over 60"""
    for a, b in LEVEL_BRACKETS:
        if level and a <= level <= b:
            return '%d-%d' % (a, b)
    return None


def level_days(days):
    """an item's days for levels: {day: (the day's median robust price, FM.Buyers' units a day)} of the days with
    LEVEL_COVER minutes of clean intervals or more"""
    return {d: (statistics.median(e['rp']), e['bought'] / e['cover'] * 1440) for d, e in days.items()
            if e['rp'] and e['cover'] >= LEVEL_COVER}


def level_table(rows, info, keep, select=lambda e: True):
    """the brackets of the items select() takes (FRV-316), per day of keep: the buyers' gold (units a day x the day's
    price), its share of the day, the units and the price index (the median over the bracket's items with a price on
    every day of keep of the day's price against the item's median over those days). rows = {key: level_days(...)}"""
    names = ['%d-%d' % b for b in LEVEL_BRACKETS]
    n = len(keep)
    gold, units = {b: [0.0] * n for b in names}, {b: [0.0] * n for b in names}
    idx, items = {b: [[] for _ in keep] for b in names}, dict.fromkeys(names, 0)
    for key, by_day in rows.items():
        e = info.get(str(key))
        b = level_bracket(item_level(e))
        if b is None or not select(e) or not any(d in by_day for d in keep):
            continue
        items[b] += 1
        own = statistics.median([by_day[d][0] for d in keep]) if all(d in by_day for d in keep) else None
        for i, d in enumerate(keep):
            x = by_day.get(d)
            if x:
                gold[b][i] += x[0] * x[1]
                units[b][i] += x[1]
                if own:
                    idx[b][i].append(x[0] / own)
    total = [sum(gold[b][i] for b in names) for i in range(n)]
    return {'names': names, 'items': items, 'gold': gold, 'units': units, 'total': total,
            'share': {b: [gold[b][i] / total[i] if total[i] else None for i in range(n)] for b in names},
            'index': {b: [statistics.median(x) if len(x) >= LEVEL_INDEX_MIN else None for x in idx[b]] for b in names}}


def level_trend(values):
    """the mean of the last third of the days against the first third's (LEVEL_TREND_DAYS+ days with a value)"""
    xs = [x for x in values if x is not None]
    if len(xs) < LEVEL_TREND_DAYS:
        return None
    k = len(xs) // 3
    a, b = sum(xs[:k]) / k, sum(xs[-k:]) / k
    return b / a - 1 if a else None


def cmd_levels(m, args):
    info = read_item_tables(args.items)
    feed = args.feed or os.path.join(os.path.dirname(args.addon), 'ForeverFreeMarket_DataFeed', 'Feed.lua')
    data = HoldData(m, args.older, feed)
    rows, counts = {}, {}
    for s in data.series():
        days = hold_days(s)
        for d in days:
            counts[d] = counts.get(d, 0) + 1
        rows[str(s.key)] = level_days(days)
    keep, left_out = whole_market_days(counts)
    if not keep:
        print('No deep records yet.')
        return
    with_days = [k for k, v in rows.items() if any(d in v for d in keep)]
    levels = {k: item_level(info.get(k)) for k in with_days}
    no_row = sum(1 for k in with_days if k not in info)
    no_level = sum(1 for k in with_days if k in info and not levels[k])
    over = sum(1 for k in with_days if levels[k] and not level_bracket(levels[k]))
    _say('The market\'s level mix by day (FRV-285\'s proxy of the players\' level spread, a command since FRV-316): '
         'what buyers spend on goods of each level bracket. The level of an item: its required level, else its item '
         'level (trade goods and reagents have none: the level of the zone they come from), from the client\'s item '
         'tables (--items). Days with hourly records of the whole market: %s to %s (%d)%s'
         % (day_name(keep[0]), day_name(keep[-1]), len(keep),
            '; left out (under half the items of the fullest day): ' + ', '.join(
                '%s (%d items)' % (day_name(d), counts[d]) for d in left_out) if left_out else ''))
    _say('Items with a day of %dh+ of clean records: %d; with a level %d; no row in the item tables %d (random suffix '
         'items have none under their saved key; %d of them left out before), no level in their row %d, over level 60 '
         '%d. A day\'s gold: FM.Buyers\' units a day (the units gone at or under the cheapest price that stayed, over '
         'the day\'s clean intervals) x the day\'s median robust price. Price index: the median over the bracket\'s '
         'items with a price on every day of the day\'s price against the item\'s own median of those days. The proxy '
         'cannot tell more buyers from more goods: read the units and the price index together'
         % (LEVEL_COVER // 60, len(with_days), sum(1 for k in with_days if level_bracket(levels[k])), no_row,
            data.skipped, no_level, over))
    for title, select in LEVEL_TABLES:
        t = level_table(rows, info, keep, select)
        names = t['names']
        print('\n== %s: %s items' % (title, ', '.join('%s %d' % (b, t['items'][b]) for b in names)))
        out = []
        for i, d in enumerate(keep):
            out.append([day_name(d), money(t['total'][i])] + [
                '%s  %s  %s' % ('%.0f%%' % (100 * t['share'][b][i]) if t['share'][b][i] is not None else '-',
                                '%.0f' % t['units'][b][i],
                                '%.2f' % t['index'][b][i] if t['index'][b][i] is not None else '-') for b in names])
        table(out, ['day', 'gold of buyers'] + ['%s: share, units, index' % b for b in names])
        print()
        table([[b, t['items'][b], _ratio(level_trend(t['gold'][b])), _ratio(level_trend(t['units'][b])),
                _ratio(level_trend(t['index'][b])), _ratio(level_trend(t['share'][b]))] for b in names],
              ['bracket', 'items', 'gold of buyers, last third against first', 'units', 'price index',
               'share of the gold'])


# --------------------------------------------------------------------------- weeks (FRV-753) and rises (FRV-785)
# weeks is the analysis FRV-724 (a recipe's weighted week against today's price, how a crafted item's price comes back
# after a fall, how fast your crafted gear sells) and rises FRV-776 (what a craft brings while its cheapest listing
# stands over its usual price) as commands, so the constants of FM.WEEK can be measured again on more days. Both read
# those constants from the AddOn's trade/Week.lua.

WEEK_CONSTANTS = ('DAYS', 'RECENT_DAYS', 'RECENT', 'OLDER', 'MIN_DAYS', 'SHARE', 'DAY_CLIP', 'DAY_FLOOR', 'NOW', 'CAP',
                  'PAID_MIN', 'PAID_ODD', 'PAID_OUT')


def week_constants(addon):
    """FM.WEEK as trade/Week.lua has it: {'DAYS': 7, ..., 'GUARD': [(30.0, 1.0), ...]}; None when the file or one of
    the constants the reports use cannot be read"""
    try:
        with open(os.path.join(addon, 'trade', 'Week.lua'), encoding='utf-8') as fh:
            text = fh.read()
    except OSError:
        return None
    block = re.search(r'^FM\.WEEK = \{\n(.*?)^\}', text, re.M | re.S)
    if not block:
        return None
    body = re.sub(r'--[^\n]*', '', block.group(1))
    out = {name: float(v) for name, v in re.findall(r'\b([A-Z_]+)\s*=\s*([\d.]+)', body)}
    guard = re.search(r'\bGUARD\s*=\s*\{((?:\s*\{[^{}]*\}\s*,?)*)\s*\}', body)
    out['GUARD'] = [(float(a), float(b)) for a, b in
                    re.findall(r'\{\s*([\d.]+)\s*,\s*([\d.]+)\s*\}', guard.group(1))] if guard else []
    if not out['GUARD'] or any(name not in out for name in WEEK_CONSTANTS):
        return None
    for name in ('DAYS', 'RECENT_DAYS', 'MIN_DAYS'):
        out[name] = int(out[name])
    return out


def _week_or_exit(args):
    week = week_constants(args.addon)
    if not week:
        sys.exit('The constants of FM.WEEK were not found in trade/Week.lua (pass --addon <AddOns/ForeverFreeMarket folder>)')
    return week


# ---- weeks
WEEKS_MIN_PROFIT = 5000        # a piece's profit a recipe-day needs, copper (--min-profit)
WEEKS_SALES = 3                # sales seen in the days before a recipe-day
WEEKS_AHEAD, WEEKS_WAIT = 3, 5   # sold at the prices of the next 3 days; listed at the week's price for 5 days
WEEKS_WAIT_SOLD = 0.97         # listed at the week's price: sold on the first day at 97% of it or more
WEEKS_DEAR = 100000            # 10g: the split by cost and by usual price
FALL_LINE = 0.95               # a fall: under 95% of usual; back: at 95% or more
FALL_STOOD_H = 24              # ... after it stood at 95%+ at most this long before
FALL_DEPTH_H = 3               # its depth: the lowest price of its first 3 hours
FALL_HOURS = (8, 24, 48)       # back within; an item's falls count once in the last of them
FALL_COVER_H, FALL_GAP_H = 40, 6   # ... with records for 40 of those 48 hours and no gap over 6 hours
FALL_RECORDS = 50              # an item with fewer records is left out
FALL_BANDS = (('90-95%', 0.90, 0.95), ('85-90%', 0.85, 0.90), ('70-85%', 0.70, 0.85), ('under 70%', 0, 0.70))
WEEKS_SCANS = 2                # what buyers paid: scan by scan on the newest days before a day, the older ones by day
WEEKS_UNITS = ((5, 20), (20, 50), (50, 200), (200, 1000), (1000, math.inf))   # the week's price against the next sales,
WEEKS_COSTS = ((0, 1), (1, 5), (5, 10), (10, 30), (30, math.inf))   # ... by the units sold in the week and by cost, gold
PACE_SHARE = 0.375             # Learn's pace: this share of an item's buyers a day buy from you
PACE_POSTS, PACE_DAYS = 3, 3   # items posted 3+ times over 3+ days


class CraftDays:
    """What an item cost on a day, from the daily rollups: days = {key: {day: (average cheapest listing, sold[, what they
    paid in all])}}, the vendor prices {key: copper}, the recipes of _recipes and the sales by scan of the products,
    scans = {key: {day: [(units, copper)]}}"""

    def __init__(self, days, vendor, recipes, scans=None):
        self.days, self.vendor, self.recipes, self._material = days, vendor, recipes, {}
        self.scans = scans or {}

    def price(self, key, day):
        got = self.days.get(key, {}).get(day)
        return got[0] if got else None

    def sold(self, key, day):
        got = self.days.get(key, {}).get(day)
        return got[1] if got else 0

    def sales(self, key, day, by_scan):
        """what buyers took on a day, [(units, copper)]: scan by scan where every sale of the day is known so, else its sum"""
        got = self.days.get(key, {}).get(day) or (None, 0, 0)
        units, copper = got[1] or 0, (got[2] if len(got) > 2 else 0) or 0
        scans = self.scans.get(key, {}).get(day) or []
        if by_scan and scans and sum(n for n, _ in scans) >= units:
            return scans
        return [(units, copper)] if units > 0 and copper > 0 else []

    def week_prices(self, key, day, week):
        """what a product counts at on each of the days before a day, as Learn's week reads them: ({day: copper} by what
        buyers paid, None with too few sales, the units sold, {day: copper} by the listings)"""
        before = range(day - week['DAYS'], day)
        listed = {d: self.price(key, d) for d in before if self.price(key, d) is not None}
        sales = [(d, n, copper) for d in before for n, copper in self.sales(key, d, day - d <= WEEKS_SCANS)]
        prices, units = paid_prices(listed, sales, week)
        return prices, units, listed

    def next_sales(self, key, day):
        """the median sale of the WEEKS_AHEAD days after a day, by units; None without one"""
        return units_median([(copper / n, n) for d in range(day + 1, day + 1 + WEEKS_AHEAD)
                             for n, copper in self.sales(key, d, True)])

    def buy(self, key, day):
        """a unit bought: the cheaper of the vendor and the day's average cheapest listing"""
        known = [p for p in (self.vendor.get(key), self.price(key, day)) if p]
        return min(known) if known else None

    def _craft(self, key, day, unit):
        total = 0.0
        for mat, n in self.recipes[key]['mats']:
            p = unit(mat, day)
            if p is None:
                return None
            total += n * p
        return total / self.recipes[key]['makes']

    def material(self, key, day):
        """a unit of a material: bought, or crafted from bought materials (one level down) where that is cheaper"""
        if (key, day) not in self._material:
            known = [self.buy(key, day), self._craft(key, day, self.buy) if key in self.recipes else None]
            known = [p for p in known if p is not None]
            self._material[(key, day)] = min(known) if known else None
        return self._material[(key, day)]

    def cost(self, key, day):
        """the materials of one piece of a recipe; None when one has no price that day"""
        return self._craft(key, day, self.material)


def units_median(pairs):
    """the median of [(price, units)] by units, the lower of two; None without any"""
    total, seen = sum(n for _, n in pairs), 0
    for price, n in sorted(pairs):
        seen += n
        if seen >= total / 2:
            return price
    return None


def paid_prices(listed, sales, week):
    """FM.PaidPrices of trade/Week.lua (FRV-1291): listed = {day: average cheapest listing}, sales = [(day, units,
    copper)] -> ({day: what it counts at}, None with under PAID_MIN units sold, the units sold)"""
    units = sum(n for _, n, _ in sales)
    if units < week['PAID_MIN']:
        return None, units
    median, odd = units_median([(copper / n, n) for _, n, copper in sales]), week['PAID_ODD']
    most = median * odd
    hold = sum(n for _, n, copper in sales if copper / n > most) > week['PAID_OUT'] * units
    by, total, count = {}, 0.0, 0
    for day, n, copper in sales:
        if hold or copper / n <= most:
            value = n * max(min(copper / n, most), median / odd)
            was = by.get(day, (0.0, 0))
            by[day] = (was[0] + value, was[1] + n)
            total, count = total + value, count + n
    return {day: min(price, by[day][0] / by[day][1] if day in by else total / count)
            for day, price in listed.items()}, units


def weighted_week(days, week):
    """the weighted week of a recipe: days = [(days ago, price, cost)] of the days that count -> (the sale price, the
    profit after the cut, the share of the weight in profit); None under MIN_DAYS of them"""
    if len(days) < week['MIN_DAYS']:
        return None
    weight = [week['RECENT'] if ago <= week['RECENT_DAYS'] else week['OLDER'] for ago, _, _ in days]
    total = sum(weight)
    if total <= 0:
        return None
    profit = [p * (1 - AH_CUT) - c for _, p, c in days]
    return (sum(w * p for w, (_, p, _) in zip(weight, days)) / total,
            sum(w * x for w, x in zip(weight, profit)) / total,
            sum(w for w, x in zip(weight, profit) if x > 0) / total)


def recipe_days(book, week, min_profit=WEEKS_MIN_PROFIT):
    """one row per recipe and day with a price now, MIN_DAYS of the week before it, 3+ prices of the WEEKS_WAIT days
    after it and WEEKS_SALES sales seen in the week before: the verdicts today (the profit at the day's price reaches
    the minimum and the lower of the day's and the usual price covers the cost) and week (SHARE of the weighted days in
    profit, their average profit and the week's sale price over the day's cost both reaching the minimum; its prices are
    what buyers paid, FRV-1291), and what a piece earned: ahead (sold at the mean of the next days' prices) and wait
    (listed at the week's price). For the week against the next sales: units (sold in the week), listedSell (the week by
    its listings alone) and next (the median sale of the next days, None without one)"""
    every = [d for v in book.days.values() for d in v]
    if not every:
        return []
    first, last = min(every), max(every)
    cut, rows = 1 - AH_CUT, []
    for key in sorted(book.recipes, key=_key_order):
        if key not in book.days:
            continue
        price = {d: book.price(key, d) for d in range(first, last + 1)}
        cost = {d: book.cost(key, d) if price[d] else None for d in price}
        # the last day may be half recorded: 3 whole days follow every row
        for day in range(first + week['DAYS'], last - WEEKS_AHEAD):
            if price[day] is None or cost[day] is None:
                continue
            before = range(1, week['DAYS'] + 1)
            paid, units, listed = book.week_prices(key, day, week)

            def week_of(prices):
                return weighted_week([(b, prices[day - b], cost[day - b]) for b in before if cost[day - b] is not None], week)
            wk = week_of(paid or listed)
            usual = [price[day - b] for b in before if price[day - b] is not None]
            after = [price[day + f] for f in range(1, WEEKS_WAIT + 1) if price.get(day + f) is not None]
            if not wk or len(usual) < USUAL_MIN_DAYS or len(after) < 3 \
                    or sum(book.sold(key, day - b) for b in before) < WEEKS_SALES:
                continue
            usual = sorted(usual)[(len(usual) - 1) // 2]   # FM.UsualPrice's middle
            p, c = price[day], cost[day]
            sell, profit, share = wk
            back = next((x for x in after if x >= WEEKS_WAIT_SOLD * sell), None)
            rows.append({'key': key, 'day': day, 'price': p, 'cost': c, 'usual': usual, 'weekSell': sell,
                         'weekProfit': profit, 'weekShare': share,
                         'units': units, 'listedSell': week_of(listed)[0], 'next': book.next_sales(key, day),
                         'today': p * cut - c >= min_profit and min(p, usual) * cut - c > 0,
                         'week': share >= week['SHARE'] - 1e-9 and profit >= min_profit and sell * cut - c >= min_profit,
                         'ahead': statistics.mean(after[:WEEKS_AHEAD]) * cut - c,
                         'wait': (after[-1] if back is None else sell) * cut - c})
    return rows


def _week_line(name, rows):
    if not rows:
        return [name, 0, 0, '-', '-', '-', '-']

    def under(k):
        return '%.0f%%' % (100 * sum(1 for x in rows if x[k] < 0) / len(rows))
    return [name, len(rows), len({x['key'] for x in rows}), under('ahead'),
            money(statistics.median(x['ahead'] for x in rows)), under('wait'),
            money(statistics.median(x['wait'] for x in rows))]


def week_tables(rows):
    """[(title, lines)] of the rules' table: every recipe-day, then split at a cost of 10g"""
    out = []
    for title, rs in (('every cost', rows), ('cost 10g or more', [x for x in rows if x['cost'] >= WEEKS_DEAR]),
                      ('cost under 10g', [x for x in rows if x['cost'] < WEEKS_DEAR])):
        adds = [x for x in rs if x['week'] and not x['today']]

        def at(lo, hi):
            return [x for x in adds if lo * x['weekSell'] <= x['price'] < hi * x['weekSell']]
        out.append((title, [
            _week_line('today yes, week yes', [x for x in rs if x['today'] and x['week']]),
            _week_line('today yes, week no', [x for x in rs if x['today'] and not x['week']]),
            _week_line('today no, week yes', adds),
            _week_line("  price 95%+ of the week's", at(0.95, math.inf)),
            _week_line('  price 85-95%', at(0.85, 0.95)),
            _week_line('  price 70-85%', at(0.70, 0.85)),
            _week_line('  price under 70%', at(0, 0.70)),
            _week_line('  in profit on the whole week', [x for x in adds if x['weekShare'] >= 1 - 1e-9]),
            _week_line('  in profit on part of it', [x for x in adds if x['weekShare'] < 1 - 1e-9]),
            _week_line('today no, week no', [x for x in rs if not x['today'] and not x['week']])]))
    return out


def paid_tables(rows, least):
    """[(title, lines)]: how far the week by its listings and by what buyers paid stood from the median sale of the next
    days, by the units sold in the week and by cost; least = PAID_MIN, under it both are the listings"""
    def line(name, rs):
        if not rs:
            return [name, 0, 0] + ['-'] * 5
        off = [[x[k] / x['next'] - 1 for x in rs] for k in ('listedSell', 'weekSell')]
        moved = [x for x in rs if abs(x['weekSell'] - x['listedSell']) > 0.005 * x['next']]
        nearer = sum(1 for x in moved if abs(x['weekSell'] - x['next']) < abs(x['listedSell'] - x['next']))
        return [name, len(rs), len({x['key'] for x in rs})] + ['%.1f%%' % (100 * statistics.median(map(abs, e))) for e in off] \
            + ['%+.1f%%' % (100 * statistics.median(e)) for e in off] \
            + ['%.0f%% of %d' % (100 * nearer / len(moved), len(moved)) if moved else '-']

    def span(lo, hi, unit=''):
        return '%g%s and more' % (lo, unit) if hi == math.inf else '%g to %g%s' % (lo, hi, unit)
    known = [x for x in rows if x['next'] and x['units'] >= least]
    return [('sold in the week', [line(span(lo, hi), [x for x in known if lo <= x['units'] < hi]) for lo, hi in WEEKS_UNITS]),
            ('cost of a piece', [line(span(lo, hi, 'g'), [x for x in known if lo * 10000 <= x['cost'] < hi * 10000])
                                 for lo, hi in WEEKS_COSTS])]


def price_falls(s):
    """the falls of one item (a WaitSeries): [{'usual', 'depth' (the lowest of its first hours against usual), 'back'
    (hours until 95% of usual again, None: not within 48)}]. A fall starts at a record under 95% of usual whose record
    before stood at 95%+ at most FALL_STOOD_H earlier; one fall in 48 hours, and only where the records follow it"""
    out, busy = [], -math.inf
    for i in range(1, len(s.T)):
        t = s.T[i]
        usual = s.usual(t)
        if not usual or t < busy or s.P[i] >= FALL_LINE * usual or s.P[i - 1] < FALL_LINE * usual \
                or t - s.T[i - 1] > FALL_STOOD_H * 3600:
            continue
        end = s.at(t + FALL_HOURS[-1] * 3600)
        if s.T[end] - t < FALL_COVER_H * 3600 \
                or max(s.T[k + 1] - s.T[k] for k in range(i, end)) > FALL_GAP_H * 3600:
            continue
        busy = t + FALL_HOURS[-1] * 3600
        low = min(s.P[i:s.at(t + FALL_DEPTH_H * 3600) + 1])
        back = next((s.T[k] - t for k in range(i + 1, end + 1) if s.P[k] >= FALL_LINE * usual), None)
        out.append({'usual': usual, 'depth': low / usual, 'back': None if back is None else back / 3600})
    return out


def craft_pace(rows):
    """your crafted items against Learn's pace, from the closed listings of _listing_rows: one line per item posted
    PACE_POSTS times over PACE_DAYS days, {'name', 'posts', 'days', 'sold', 'rule' (PACE_SHARE x buyers a day x the
    days), 'listed' (the share of the time a unit of yours was up), 'price'}, the dearest first"""
    by = {}
    for x in rows:
        if x['kind'] == 'i' and not x['open'] and x['cost_src'] in ('craft', 'recipe'):
            by.setdefault(x['key'], []).append(x)
    out = []
    for ls in by.values():
        ls = sorted(ls, key=lambda x: x['t'])
        start, end = ls[0]['t'], max(x['finish'] for x in ls)
        buyers = [x['buyers'] for x in ls if x['buyers'] is not None]
        buyers = statistics.mean(buyers) if buyers else 0
        if len(ls) < PACE_POSTS or end - start < PACE_DAYS * 1440 or buyers <= 0:
            continue
        up, until = 0, start
        for x in ls:
            # a listing that sold out was up until its last sale
            gone = x['finish']
            if x['sold'] >= x['n'] and x['times']:
                gone = min(max(x['times'][-1][0], x['t'] + 1), gone)
            up += max(0, gone - max(until, x['t']))
            until = max(until, gone)
        days = (end - start) / 1440
        out.append({'name': ls[0]['name'], 'posts': len(ls), 'days': days, 'sold': sum(x['sold'] for x in ls),
                    'rule': PACE_SHARE * buyers * days, 'listed': up / (end - start),
                    'price': statistics.mean(x['unit'] for x in ls)})
    return sorted(out, key=lambda x: -x['price'])


class WeekData:
    """what weeks reads of the file and its older copies, joined as waits joins them (a day or a record of a newer copy
    wins): the daily rollups of the recipes' products and materials, the products' cheapest prices and sales, and the whole
    records of the items you posted with their materials (the market at a post)"""

    def __init__(self, m, older=()):
        self.recipes = _recipes(m)
        self.days, self.prices, self.stacks, self.posted, self.copies = {}, {}, set(), {}, 0
        sales = {}
        wanted = set(self.recipes) | {k for e in self.recipes.values() for k, _ in e['mats']}
        posts = {f[2] for f in (str(line).split(',') for line in as_list(m.r.get('posts'))) if len(f) > 6 and f[6] == 'i'}
        posts |= {k for p in posts if p in self.recipes for k, _ in self.recipes[p]['mats']}
        for c in saved_copies(m, older):
            self.copies += 1
            for key in wanted:
                days = self.days.setdefault(key, {})
                for roll in c.rollups(key):
                    if (roll['avgMin'] or roll['sold']) and roll['day'] not in days:
                        days[roll['day']] = (roll['avgMin'] or None, roll['sold'], roll['soldVal'])
            for key in set(self.recipes) | posts:
                for rec in c.records(key):
                    if rec['kind'] != 'r' or not rec['t']:
                        continue
                    if key in posts:
                        self.posted.setdefault(key, {}).setdefault(rec['t'], rec)
                    if key in self.recipes:
                        if (rec.get('qty') or 0) > (rec.get('n') or 0):
                            self.stacks.add(key)
                        price = rec.get('minOther') or rec.get('min')
                        if price:
                            self.prices.setdefault(key, {}).setdefault(rec['t'], (price, 0, 0))
                        if (rec.get('sold') or 0) > 0 and (rec.get('soldVal') or 0) > 0:
                            sales.setdefault(key, {}).setdefault(rec['t'], (rec['sold'], rec['soldVal']))
            del c   # before the next copy is read
        self.days = {k: v for k, v in self.days.items() if v}
        self.scans = {}   # {key: {day: [(units, copper)]}}, for CraftDays
        for key, by in sales.items():
            for t in sorted(by):
                self.scans.setdefault(key, {}).setdefault(int((t - EPOCH) // 86400), []).append(by[t])

    def records(self, key):
        """as Market.records: _listing_rows reads the joined records as those of one older copy"""
        got = self.posted.get(str(key)) or {}
        return [got[t] for t in sorted(got)]

    def series(self):
        """the WaitSeries of each crafted item that is no stack and has FALL_RECORDS records"""
        for key in sorted(self.prices, key=_key_order):
            if key not in self.stacks and len(self.prices[key]) >= FALL_RECORDS:
                yield WaitSeries(key, self.prices[key], {d: v[0] for d, v in self.days.get(key, {}).items() if v[0]}, False)


def cmd_weeks(m, args):
    week = _week_or_exit(args)
    if args.weights:
        week['RECENT'], week['OLDER'] = args.weights
    if args.share is not None:
        week['SHARE'] = args.share
    if args.listed:
        week['PAID_MIN'] = math.inf
    if min(week['RECENT'], week['OLDER']) < 0 or week['RECENT'] + week['OLDER'] <= 0 or not 0 <= week['SHARE'] <= 1:
        sys.exit('--weights takes two weights of 0 or more, not both 0, and --share a share from 0 to 1')
    least = WEEKS_MIN_PROFIT
    if args.min_profit is not None:
        if not re.fullmatch(r'\d+|(\d+[gsc])+', args.min_profit.replace(' ', '').lower()):
            sys.exit('--min-profit takes an amount such as 50s or 1g20s')
        least = parse_money(args.min_profit)
    data = WeekData(m, args.older)
    if not data.recipes:
        sys.exit('No recipes found: ForeverArtisan_*.lua must lie next to %s.' % m.sv_path)
    rows = recipe_days(CraftDays(data.days, _vendor_prices(m.r), data.recipes, data.scans), week, least)
    print('%d saved cop%s, %d recipes' % (data.copies, 'y' if data.copies == 1 else 'ies', len(data.recipes)))

    def day(d):
        return time.strftime('%Y-%m-%d', time.gmtime(EPOCH + d * 86400))
    print('\n== The rules: %d recipe-days of %d recipes%s' % (
        len(rows), len({x['key'] for x in rows}),
        ', %s to %s' % (day(min(x['day'] for x in rows)), day(max(x['day'] for x in rows))) if rows else ''))
    _say('A recipe on a day with %d+ sales seen in the %d days before. Its price is the day\'s average cheapest listing, '
         'each material the cheapest of the vendor, that price and crafting it one level down. Today: %s a piece at the '
         'day\'s price, and no loss at the lower of it and the usual price. Week: the %d days before, the last %d '
         'weighing %g and the others %g, in profit on %.0f%% of the weight, %s a piece on average and at the week\'s '
         'sale price against the day\'s cost; its price of the product is what buyers paid where it was lower.'
         % (WEEKS_SALES, week['DAYS'], money(least), week['DAYS'], week['RECENT_DAYS'], week['RECENT'], week['OLDER'],
            100 * week['SHARE'], money(least)))
    for title, lines in week_tables(rows):
        print('\n%s' % title)
        table(lines, ['verdict', 'recipe-days', 'recipes', 'under cost', 'median a piece',
                      "at the week's price: under cost", 'median'])
    print()
    _say('Under cost, median: sold at the mean price of the next %d days with one. At the week\'s price: listed there '
         'for %d days, sold on the first day at %.0f%% of it or more, else at the last day\'s price.'
         % (WEEKS_AHEAD, WEEKS_WAIT, 100 * WEEKS_WAIT_SOLD))

    if not args.listed:
        print('\n== What buyers paid: the week\'s sale price against the median sale of the next %d days' % WEEKS_AHEAD)
        _say('Listed: the week of the day\'s average cheapest listings. Paid: each day at the lower of its listing and what '
             'its buyers paid, a day without a sale at what the week\'s paid; sales over %g x the week\'s median sale left out, '
             'with %g+ units sold. Off: the median distance; high or low: the median difference; nearer: of those the two '
             'weeks put apart, how many the paid one was nearer to.' % (week['PAID_ODD'], week['PAID_MIN']))
        for title, lines in paid_tables(rows, week['PAID_MIN']):
            print()
            table(lines, [title, 'recipe-days', 'recipes', 'listed: off', 'paid: off', 'listed: high or low',
                          'paid: high or low', 'paid nearer'])

    items = falls = 0
    cells = {}
    for s in data.series():
        items += 1
        for f in price_falls(s):
            falls += 1
            band = next(name for name, lo, hi in FALL_BANDS if lo <= f['depth'] < hi)
            cells.setdefault((band, f['usual'] >= WEEKS_DEAR), []).append(f['back'])
    print('\n== Falls: %d of %d crafted items that are no stacks' % (falls, items))
    _say('A fall under %.0f%% of the usual price (the median of the daily average lows of the %d days before; a day not '
         'rolled up yet, as the newest 3 of a file, has the median of its records) after it stood there at most %d hours '
         'before; its depth is the lowest price of its first %d hours. Back: at %.0f%% again.' % (100 * FALL_LINE, USUAL_DAYS, FALL_STOOD_H, FALL_DEPTH_H, 100 * FALL_LINE))
    out = []
    for band, _, _ in FALL_BANDS:
        for dear in (False, True):
            back = cells.get((band, dear)) or []
            hit = [h for h in back if h is not None]
            out.append([band, '10g+' if dear else 'under 10g', len(back)]
                       + ['%.0f%%' % (100 * sum(1 for x in hit if x <= h) / len(back)) if back else '-' for h in FALL_HOURS]
                       + ['%.1f' % statistics.median(hit) if hit else '-'])
    table(out, ['depth', 'usual price', 'falls'] + ['back in %dh' % h for h in FALL_HOURS] + ['median hours of those back'])

    lines = craft_pace(_listing_rows(m, listings_book(m), m.settings or {}, [data]))
    print('\n== Pace: your crafted items against %g x their buyers a day' % PACE_SHARE)
    _say('Your closed listings of items (no stacks) in the logs of the newest file, posted %d+ times over %d+ days.'
         % (PACE_POSTS, PACE_DAYS))
    if not lines:
        print('No such item.')
        return

    def pct(a, b):
        return '%.0f%%' % (100 * a / b) if b else '-'
    out = [[x['name'][:32], x['posts'], '%.1f' % x['days'], money(x['price']), '%.0f' % x['sold'], '%.1f' % x['rule'],
            pct(x['sold'], x['rule']), pct(x['listed'], 1), pct(x['sold'], x['rule'] * x['listed'])]
           for x in lines[:args.rows]]
    for name, ls in (('all %d items' % len(lines), lines),
                     ('listed at 10g+', [x for x in lines if x['price'] >= WEEKS_DEAR]),
                     ('listed under 10g', [x for x in lines if x['price'] < WEEKS_DEAR])):
        if ls:
            sold, rule = sum(x['sold'] for x in ls), sum(x['rule'] for x in ls)
            up = sum(x['rule'] * x['listed'] for x in ls)
            out.append([name, sum(x['posts'] for x in ls), '', '', '%.0f' % sold, '%.1f' % rule, pct(sold, rule),
                        pct(up, rule), pct(sold, up)])
    table(out, ['item', 'posts', 'days', 'listed at', 'sold', 'the rule', 'of the rule', 'time listed', 'while listed'])


# ---- rises
RISE_OVER = 1.25               # over this much of the usual price a craft counted at the usual price until FRV-780
RISE_LEAST = 1.05              # under this there is nothing between the usual price and the cheapest to list at
RISE_LEVELS = ((0, 'at usual'), (0.25, '25%'), (0.5, 'halfway'), (0.75, '75%'), (0.9, '90%'), (1, '1c under'))
RISE_UNITS = (1, 3, 10)
RISE_RECORDS = 24              # a product with fewer records is left out
RISE_NEAR = 90 * 60            # a moment: a scan of the craft history with a record at most 90 minutes older
RISE_PRICES = 6                # ... and 6 prices in the 72 hours before it
RISE_EVERY = 4 * 3600          # one moment of a product in 4 hours is simulated
RISE_BACK = 1.10               # a rise fell back: at 110% of usual or under
RISE_GAP = 6 * 3600            # a rise's length ends at a gap over 6 hours
RISE_GOLD_MOST = 350000        # the gold of the picks counts those of 35g or less, so no single dear craft decides
RISE_FEWEST = 25               # fewer moments print no number
RISE_SIZES = (('105-125%', 1.05, 1.25), ('125-200%', 1.25, 2), ('over 200%', 2, math.inf))
RISE_STEPS = (('105-125%', 1.05, 1.25), ('125-150%', 1.25, 1.5), ('150-200%', 1.5, 2), ('200-300%', 2, 3),
              ('over 300%', 3, math.inf))
RISE_BUYERS = (('under 1', 0, 1), ('1-3', 1, 3), ('3-6', 3, 6), ('6-10', 6, 10), ('10-20', 10, 20), ('20-50', 20, 50),
               ('50+', 50, math.inf))


def _b36_signed(s):
    if s and s[0] == '-':
        v = b36(s[1:])
        return -v if v is not None else None
    return b36(s)


def track_line(line):
    """a line of the craft history R.track.h (trade/calc/CraftRows.lua AddHistory) -> (minute, flag, {key: (cost of a craft, the
    price 1c under the cheapest of others or None before it was saved)}), the crafts with a cost and a sell price; None
    for anything else"""
    head = line.split('|', 2) if isinstance(line, str) else ()
    minute = b36(head[0]) if len(head) == 3 else None
    if minute is None:
        return None
    rows = {}
    for part in head[2].split(';'):
        f = part.split(':')
        if len(f) < 5:
            continue
        cost, sell = _b36_signed(f[1]), _b36_signed(f[2])
        if cost and cost > 0 and sell is not None:
            rows[f[0]] = (cost, _b36_signed(f[5]) if len(f) > 5 else None)
    return minute, head[1], rows


class RiseData(HoldData):
    """HoldData of the crafted products, with the craft history of the copies (scans: {minute: (flag, rows)}; a newer
    copy's line stays unless it was an estimate, "~", and an older copy has the scan's own) and each product's rollups
    as FM.UsualPrice reads them (lows: {key: {local day: average low}})"""

    def __init__(self, m, older=()):
        self.recipes, self.scans = _recipes(m), {}
        super().__init__(m, older, keys=set(self.recipes))
        self.lows = {key: {_roll_day(d): r['avgMin'] for d, r in rolls.items() if r['avgMin'] is not None}
                     for key, rolls in self.rolls.items()}

    def _take(self, c):
        super()._take(c)
        for line in as_list((c.r.get('track') or {}).get('h')):
            got = track_line(line)
            if got:
                minute, flag, rows = got
                have = self.scans.get(minute)
                if have is None or (have[0] == '~' and flag == ''):
                    self.scans[minute] = (flag, rows)

    def crafts(self):
        """(a RiseSeries, its moments [(t, cost of a piece, price now or None)]) per product of the craft history"""
        by = {}
        for minute in sorted(self.scans):
            for key, (cost, now) in self.scans[minute][1].items():
                if key in self.recipes:
                    by.setdefault(key, []).append((EPOCH + minute * 60, cost / self.recipes[key]['makes'], now))
        for s in self.series():
            key = str(s.key)
            if key in by and len(s.T) >= RISE_RECORDS:
                yield RiseSeries(s, self.lows.get(key, {})), by[key]


class RiseSeries:
    """a product's FlipSeries with the cheapest price of others at each record (P, None: none listed) and the prices of
    its local days as the AddOn reads them"""

    def __init__(self, s, lows):
        self.s, self.lows, self._usual, self._day = s, lows, {}, {}
        self.P = [(r.get('minOther') or r.get('min')) if q > 0 else None for r, q in zip(s.recs, s.Q)]
        self.mins, self.scans = {}, {}
        for t, r, q in zip(s.T, s.recs, s.Q):
            if r.get('min') and q > 0:
                self.mins.setdefault(_day_of(t), []).append(r['min'])
                self.scans.setdefault(_day_of(t), []).append(r.get('scans') or 1)

    def day_low(self, d):
        """FM.UsualPrice's price of one of the last RECORD_DAYS: the median of its records' minimums, else its rollup's
        average"""
        if d not in self._day:
            self._day[d] = _upper_median(self.mins[d]) if d in self.mins else self.lows.get(d)
        return self._day[d]

    def day_average(self, d):
        """a day's average cheapest listing (DayAverages of trade/calc/Usual.lua): its rollup with the scans not
        folded into it (whole_rolls), else the mean of its records, each once per scan it holds"""
        if self.lows.get(d) or d not in self.mins:
            return self.lows.get(d)
        return sum(v * n for v, n in zip(self.mins[d], self.scans[d])) / sum(self.scans[d])

    def usual_days(self, t):
        """the prices of the USUAL_DAYS days before t's day that have one, the lowest first, as FM.UsualPrice reads them"""
        today = _day_of(t)
        return sorted(v for v in (self.day_low(d) if d >= today - RECORD_DAYS else self.day_average(d)
                                  for d in range(today - USUAL_DAYS, today)) if v)

    def usual(self, t):
        """FM.UsualPrice at t (as usual_price reads it), each day's answer kept"""
        today = _day_of(t)
        if today not in self._usual:
            v = self.usual_days(t)
            self._usual[today] = v[(len(v) - 1) // 2] if len(v) >= USUAL_MIN_DAYS else None
        return self._usual[today]

    def history(self, t, week):
        """FM.WeighDays: the weighted average of the days before, each at its average low (DayAverages) held within
        DAY_FLOOR to DAY_CLIP of the usual price; None under MIN_DAYS"""
        today, usual, weights, total, days = _day_of(t), self.usual(t), 0, 0.0, 0
        for d in range(today - week['DAYS'], today):
            v = self.day_average(d)
            if v:
                w = week['RECENT'] if d >= today - week['RECENT_DAYS'] else week['OLDER']
                if usual:
                    v = max(usual * week['DAY_FLOOR'], min(usual * week['DAY_CLIP'], v))
                weights, total, days = weights + w, total + w * v, days + 1
        return math.floor(total / weights + 0.5) if days >= week['MIN_DAYS'] and weights else None

    def bought8(self, i):
        """FM.Buyers' last8 at record i: the units bought in the scans of the last 8 hours"""
        return sum(self.s.B[j] for j in range(self.s.lo(i, 8), i + 1) if self.s.clean(j))


def judged_price(now, history, bought, units, week):
    """FM.JudgedPrice (trade/Week.lua): the price an item counts at"""
    if not history or now <= history:
        return now
    per, guard = bought / max(1, units), 0
    for least, part in week['GUARD']:
        if per >= least - 1e-9:
            guard = part
            break
    judged = min(history + week['NOW'] * guard * (now - history), week['CAP'] * history)
    return min(now, max(1, math.floor(judged + 0.5)))


def halfway_price(now, history, week):
    """the list price FRV-776 found best over the history: NOW of the way to the cheapest whoever buys, at most CAP x"""
    if not history or now <= history:
        return now
    return min(now, max(1, math.floor(min(history + week['NOW'] * (now - history), week['CAP'] * history) + 0.5)))


def price_rises(c):
    """a product's hours over RISE_OVER of its usual price: (records with a price and a usual price, those over it, the
    rises [{'t', 'usual', 'ratio', 'empty' (nothing listed before), 'hours' (how long it stayed over, None: the records
    end in it), 8, 24, 72: the price so many hours later against the usual price of its start (0: none listed)}])"""
    s, hours, above, rises = c.s, 0, 0, []
    before = None   # whether the record before stood over it (None: not known yet)
    for i, t in enumerate(s.T):
        p = c.P[i]
        if not p:
            before = None if before is None else False
            continue
        usual = c.usual(t)
        if not usual:
            continue
        over = p > RISE_OVER * usual
        hours, above = hours + 1, above + over
        if over and before is False:
            j = i
            while j + 1 < len(s.T) and s.T[j + 1] - s.T[j] <= RISE_GAP \
                    and (c.P[j + 1] is None or c.P[j + 1] > RISE_OVER * usual):
                j += 1
            e = {'t': t, 'usual': usual, 'ratio': p / usual, 'empty': c.P[i - 1] is None,
                 'hours': (s.T[j] - t) / 3600 if j + 1 < len(s.T) else None}
            for h in (8, 24, 72):
                k = s.fwd(i, h)
                e[h] = None if k is None else (c.P[k] or 0) / usual
            rises.append(e)
        before = over
    return hours, above, rises


def level_prices(now, usual):
    """the list prices of a moment: {the way from the usual price to the cheapest: copper}; only the cheapest (1: 1c
    under it) while it is not over RISE_LEAST of usual"""
    out = {1: now}
    if now > RISE_LEAST * usual:
        for way, _ in RISE_LEVELS:
            z = max(1, int(usual + way * (now - usual)))
            if way < 1 and z < now:
                out[way] = z
    return out


def level_sale(s, t, units, price, dep_unit):
    """what `units` listed at `price` at t brought a unit after the cut: (strict, marked, the share sold), None without
    FLIP_ROUNDS x 8 covered hours of records after t. The strict sale of flips, with the units others list under the
    price in front of the first listing: FLIP_ROUNDS listings of 8 covered hours, each later one 1c under the robust
    price and never above the one before, a unit left losing its deposit; what is left at the end counts at
    FLIP_HAIRCUT of the last price (strict) or at the market's robust price then, at most the last price (marked)"""
    if s.covered_hours(t, FLIP_ROUNDS * 8) < FLIP_ROUNDS * 8 - 1e-6:
        return None
    left, gold, z, start = float(units), 0.0, price, t
    ahead = sum(q for u, q in s.ladder(s.idx(t)) if u < price)
    for k in range(FLIP_ROUNDS):
        if k:
            start = s.next_covered(start)
            if start is None:
                return None
            rp, ahead = s.RP[s.idx(start)], 0.0
            if rp:
                z = max(1, min(z, int(rp) - 1))
        sold, start, _ = s.listing(start, left, z, ahead=ahead)
        gold += sold * z * (1 - AH_CUT)
        left -= sold
        if left <= 1e-6:
            left = 0.0
            break
        gold -= dep_unit * left * (z / price)
    strict = z * FLIP_HAIRCUT
    rp = s.RP[s.idx(start)]
    marked = min(z, rp) if rp else strict
    return ((gold + left * strict * (1 - AH_CUT)) / units, (gold + left * marked * (1 - AH_CUT)) / units,
            1 - left / units)


def craft_moments(c, scans):
    """the moments of a product: its scans with a record near them, a usual price and RISE_PRICES prices in 72 hours:
    [{'t', 'i' (the record), 'cost', 'now' (1c under the cheapest of others), 'usual'}]"""
    s, out = c.s, []
    for t, cost, now in scans:
        i = s.idx(t)
        if i < 0 or t - s.T[i] > RISE_NEAR or not c.P[i] or not c.usual(t):
            continue
        if sum(1 for p in c.P[bisect.bisect_right(s.T, t - 72 * 3600):i + 1] if p) < RISE_PRICES:
            continue
        now = c.P[i] - 1 if now is None else now
        if now > 0:
            out.append({'key': str(s.key), 't': t, 'i': i, 'cost': cost, 'now': now, 'usual': c.usual(t)})
    return out


def listed_moments(c, moments, week):
    """the moments at least RISE_EVERY apart with covered hours enough after them, each with its simulated sales
    ({(way, units): level_sale}), its buyers of 8 hours (a third of those a day), the AddOn's history and the units
    bought in the last 8 hours"""
    s, out, last = c.s, [], -math.inf
    for e in moments:
        if e['t'] - last < RISE_EVERY:
            continue
        sales = {}
        for way, z in level_prices(e['now'], e['usual']).items():
            for n in RISE_UNITS:
                sales[(way, n)] = level_sale(s, e['t'], n, z, _hold_dep(s, n, z, e['t']))
        if any(sales[(1, n)] is None for n in RISE_UNITS):
            continue
        last = e['t']
        out.append(dict(e, sales=sales, buyers=(s.signals(e['i'])['buyers'] or 0) / 3, bought=c.bought8(e['i']),
                        history=c.history(e['t'], week)))
    return out


def sale_at(e, price, units, which):
    """what a unit of a simulated moment brought (which 0: strict, 1: marked) listed at any price: between two simulated
    levels in proportion, under the usual price in proportion to it"""
    top = e['sales'][(1, units)][which]
    if e['now'] <= RISE_LEAST * e['usual'] or price >= e['now']:
        return top

    def at(way):
        return (e['sales'].get((way, units)) or e['sales'][(1, units)])[which]
    if price < e['usual']:
        return at(0) * price / e['usual']
    way = (price - e['usual']) / (e['now'] - e['usual'])
    for (a, _), (b, _) in zip(RISE_LEVELS, RISE_LEVELS[1:]):
        if way <= b:
            return at(a) + (way - a) / (b - a) * (at(b) - at(a))
    return top


def rule_prices(e, units, week):
    """{'cap': the price a craft counted and was listed at until FRV-780 (the usual price over RISE_OVER of it), 'rule':
    the price of FM.JudgedPrice, 'half': halfway_price}"""
    return {'cap': math.floor(e['usual']) if e['now'] > RISE_OVER * e['usual'] else e['now'],
            'rule': judged_price(e['now'], e['history'], e['bought'], units, week),
            'half': halfway_price(e['now'], e['history'], week)}


def rise_pick(e, price, floor, units, profit):
    """whether a pick of `units` counted at `price` passes the Profit rule and loses nothing at `floor`"""
    margin = price * (1 - AH_CUT) - e['cost']
    return margin > 0 and _min_profit({'unit': price, 'margin': margin}, profit, units) \
        and floor * (1 - AH_CUT) - e['cost'] > 0


def _pick_stats(moments, which, units):
    """(picks, strict gold, marked gold of those of RISE_GOLD_MOST or less, the median return, the share that lost),
    the strict count for the last two; which: the list price of rule_prices, kept in e['prices']"""
    strict = marked = 0.0
    back = []
    for e in moments:
        a, b = (sale_at(e, e['prices'][units][which], units, w) - e['cost'] for w in (0, 1))
        back.append(a / e['cost'])
        if e['cost'] * units <= RISE_GOLD_MOST:
            strict, marked = strict + a * units, marked + b * units
    if not back:
        return 0, 0.0, 0.0, None, None
    return len(back), strict, marked, statistics.median(back), sum(1 for x in back if x < 0) / len(back)


def usual_fit(c, moments):
    """how far the usual price lies over the median price of the next 72 hours: one (days of history, the usual price of
    the AddOn against it, the one that took the upper middle of an even number of days (until FRV-781) against it) per
    day of a product"""
    s, out, seen = c.s, [], set()
    for e in moments:
        day, end = _day_of(e['t']), s.T[e['i']] + 72 * 3600
        if day in seen or s.T[-1] < end:
            continue
        after = [p for p in c.P[e['i'] + 1:bisect.bisect_right(s.T, end)] if p]
        if after:
            seen.add(day)
            v, target = c.usual_days(e['t']), statistics.median(after)
            out.append((len(v), v[(len(v) - 1) // 2] / target, v[len(v) // 2] / target))
    return out


def _rise_rows(rises):
    """the table of the rises: all, by size, by what stood before, by the usual price"""
    def size(lo, hi):
        return [e for e in rises if lo < e['ratio'] <= hi]

    def usual(lo, hi):
        return [e for e in rises if lo <= e['usual'] < hi]

    def med(v):
        return '%.0f%%' % (100 * statistics.median(v)) if v else '-'

    def share(v, f):
        return '%.0f%%' % (100 * sum(1 for x in v if f(x)) / len(v)) if v else '-'
    out = []
    for name, es in (('all', rises), ('125-150%', size(0, 1.5)), ('150-200%', size(1.5, 2)), ('200-400%', size(2, 4)),
                     ('over 400%', size(4, math.inf)), ('nothing listed before', [e for e in rises if e['empty']]),
                     ('a cheaper listing before', [e for e in rises if not e['empty']]),
                     ('usual under 1g', usual(0, 10000)), ('usual 1g-10g', usual(10000, WEEKS_DEAR)),
                     ('usual 10g+', usual(WEEKS_DEAR, math.inf))):
        day = [e[24] for e in es if e[24] is not None]
        ended = [e['hours'] for e in es if e['hours'] is not None]
        out.append([name, len(es), med([e['ratio'] for e in es]), '%.1f' % statistics.median(ended) if ended else '-']
                   + [med([e[h] for e in es if e[h] is not None]) for h in (8, 24, 72)]
                   + [share(day, lambda x: x > RISE_OVER), share(day, lambda x: x <= RISE_BACK)])
    return out


def _level_row(name, units, moments):
    """a row of the list price tables: what a unit brought at each level in % of usual before the cut"""
    es = [e for e in moments if all(e['sales'].get((w, units)) for w, _ in RISE_LEVELS)]
    if len(es) < RISE_FEWEST:
        return [name, units, len(es)] + ['-'] * len(RISE_LEVELS)
    out = [name, units, len(es)]
    for way, _ in RISE_LEVELS:
        strict, marked = ([e['sales'][(way, units)][w] / (1 - AH_CUT) / e['usual'] for e in es] for w in (0, 1))
        out.append('%.0f / %.0f / %.0f' % (100 * statistics.mean(strict), 100 * statistics.mean(marked),
                                           100 * statistics.median(marked)))
    return out


def _step_row(name, units, moments):
    """a row of the calibration: what each rule counts a unit at and what the unit brought (marked), in % of usual"""
    if len(moments) < RISE_FEWEST:
        return [name, units, len(moments)] + ['-'] * 5

    def counts(which):
        return '%.0f%%' % (100 * statistics.mean(e['prices'][units][which] / e['usual'] for e in moments))

    def brought(which):
        return '%.0f%%' % (100 * statistics.mean(sale_at(e, e['prices'][units][which], units, 1) / (1 - AH_CUT) / e['usual']
                                                 for e in moments))
    return [name, units, len(moments), counts('cap'), brought('cap'), counts('rule'), brought('rule'), brought('half')]


def rise_picks(moments, units, profit):
    """(the moments the cap at RISE_OVER picks, those the rule of FM.WEEK picks)"""
    cap, rule = [], []
    for e in moments:
        p = e['prices'][units]
        if rise_pick(e, p['cap'], min(p['cap'], e['usual']), units, profit):
            cap.append(e)
        if rise_pick(e, p['rule'], min(p['rule'], e['history'] or math.inf), units, profit):
            rule.append(e)
    return cap, rule


def cmd_rises(m, args):
    week = _week_or_exit(args)
    data = RiseData(m, args.older)
    if not data.recipes:
        sys.exit('No recipes found: ForeverArtisan_*.lua must lie next to %s.' % m.sv_path)
    items = hours = above = ever = 0
    rises, moments, fit = [], [], []
    for c, scans in data.crafts():
        h, a, r = price_rises(c)
        items, hours, above, ever = items + 1, hours + h, above + a, ever + (a > 0)
        rises += r
        seen = craft_moments(c, scans)
        fit += usual_fit(c, seen)
        moments += listed_moments(c, seen, week)
    if not hours:
        print('No crafted product with a usual price and %d records.' % RISE_RECORDS)
        return
    print('%d saved cop%s, %d craft scans, %d crafted products' % (data.copies, 'y' if data.copies == 1 else 'ies',
                                                                 len(data.scans), items))
    print('\n== Rises over %.0f%% of the usual price' % (100 * RISE_OVER))
    _say('%d of %d product-hours (records with a listing and a usual price) stood over it: %.1f%%, on %d products. %d '
         'rises from under it.' % (above, hours, 100 * above / hours, ever, len(rises)))
    table(_rise_rows(rises), ['rises', 'n', 'price', 'hours over it', 'after 8h', 'after 24h', 'after 72h', 'held 24h',
                              'fell back'])
    _say('Medians, in %% of the usual price of the rise\'s start. Held: still over %.0f%% a day later; fell back: at '
         '%.0f%% or under.' % (100 * RISE_OVER, 100 * RISE_BACK))

    def over(lo, hi):
        return [e for e in moments if lo * e['usual'] < e['now'] <= hi * e['usual']]
    print('\n== What a unit brought by its list price: %d moments of %d products' % (len(moments),
                                                                                 len({e['key'] for e in moments})))
    _say('One moment in %d hours per product; each cell strict mean / marked mean / marked median in %% of the usual '
         'price, before the AH cut. Listed at the usual price, part of the way from it to the cheapest and 1c under it, '
         'behind the units already under that price; %d listings of 8 covered hours, relisted 1c under the market, each '
         'unit left losing its deposit. What is left counts at %.0f%% of its price (strict) or at the market\'s price '
         'then (marked).' % (RISE_EVERY // 3600, FLIP_ROUNDS, 100 * FLIP_HAIRCUT))
    levels = [name for _, name in RISE_LEVELS]
    table([_level_row(name, n, over(lo, hi)) for name, lo, hi in RISE_SIZES for n in RISE_UNITS],
          ['cheapest now', 'units', 'moments'] + levels)
    name, lo, hi = RISE_SIZES[1]
    print('\nThe cheapest at %s of usual, by the buyers of 8 hours:' % name)
    risen = over(lo, hi)
    table([_level_row(name, n, [e for e in risen if a <= e['buyers'] < b]) for name, a, b in RISE_BUYERS
           for n in RISE_UNITS], ['buyers', 'units', 'moments'] + levels)

    print('\n== The price a craft counts at: FM.WEEK against the cap at %.0f%%' % (100 * RISE_OVER))
    _say('The picks your Profit rule takes at the scan\'s material cost, without a loss at the usual price (cap) or at '
         'the history (rule). Cap: a craft over %.0f%% of usual counts and is listed at the usual price. Rule: '
         'FM.JudgedPrice with the constants of trade/Week.lua (%.0f%% of the rise over the history by the units bought '
         'in 8 hours, at most %.0f%% of it), listed at the price it counts at; halfway: listed as if buyers were '
         'enough. Gold: the picks of %s or less. Return and lose: the strict count.'
         % (100 * RISE_OVER, 100 * week['NOW'], 100 * week['CAP'], money(RISE_GOLD_MOST)))
    profit = _profit_rule(m.settings)
    for e in moments:
        e['prices'] = {n: rule_prices(e, n, week) for n in RISE_UNITS}

    def cell(es, which, n):
        k, _, _, back, lose = _pick_stats(es, which, n)
        return '%d, %s, %.0f%%' % (k, _ratio(back), 100 * lose) if k else '0'
    out = []
    for n in RISE_UNITS:
        cap, rule = rise_picks(moments, n, profit)
        both = {id(e) for e in cap} & {id(e) for e in rule}
        new, dropped = ([e for e in es if id(e) not in both] for es in (rule, cap))
        for name, es, which in (('cap', cap, 'cap'), ('rule', rule, 'rule'), ('rule, listed halfway', rule, 'half')):
            k, strict, marked, back, lose = _pick_stats(es, which, n)
            out.append([name, n, k, '%+.0fg' % (strict / 10000), '%+.0fg' % (marked / 10000), _ratio(back),
                        '%.0f%%' % (100 * lose) if k else '-', cell(new, which, n) if which != 'cap' else '',
                        cell(dropped, 'cap', n) if which != 'cap' else ''])
    table(out, ['counted by', 'units', 'picks', 'gold strict', 'gold marked', 'median return', 'lose',
                'new picks: n, median, lose', 'dropped picks: n, median, lose'])
    print('\nWhat a unit counts at against what it brought (marked), means in % of the usual price:')
    table([_step_row(name, n, over(lo, hi)) for n in RISE_UNITS for name, lo, hi in RISE_STEPS],
          ['cheapest now', 'units', 'moments', 'cap counts', 'brought', 'rule counts', 'brought', 'halfway brought'])

    print('\n== The usual price against the median cheapest price of the next 72 hours')
    out = []
    for name, lo, hi in [('%d' % d, d, d) for d in range(USUAL_MIN_DAYS, USUAL_DAYS + 1)] + [('all', 0, USUAL_DAYS)]:
        rs = [r for r in fit if lo <= r[0] <= hi]
        out.append([name, len(rs)] + ([x for col in (1, 2) for x in (
            _ratio(statistics.median(r[col] for r in rs) - 1),
            '%.0f%%' % (100 * sum(1 for r in rs if r[col] > RISE_OVER) / len(rs)))] if rs else ['-'] * 4))
    far = 'over %.0f%%' % (100 * RISE_OVER)
    table(out, ['days of history', 'product-days', 'usual price', far, 'the upper middle day', far])
    _say('Medians of how far it lay off, one moment a day per product, the days before the last %d at their average '
         'cheapest listing as in the game, which keeps an item\'s records 72 hours. The usual price takes the lower one in the middle '
         'of an even number of days since FRV-781; the upper middle day is what it took before.' % RECORD_DAYS)


# --------------------------------------------------------------------------- main


# --------------------------------------------------------------------------- the Confidence measured again (FRV-1026)
# FM.Confidence (trade/Confidence.lua, FRV-1020) is a fit of FRV-1015 on your closed listings until 23 Dec 2026. confidence
# holds it against the listings of the saved data again: what it said at each post, made of what the records, your other
# listings and the views told then, against the share of the units that sold within the listing's hours. Its constants are
# read from trade/Confidence.lua, the calculation (confidence_of) is a port that tests/tools/test_confidence.py compares with
# the Lua function on many inputs. The Market Data's days (FRV-817), which are not in the saved file, are left out. The mark of
# an item answered within minutes (FRV-1023) is told by the log of answered listings: a sign of one that has its line already
# and "Forget" are not in it

CONF_STEP = 0.10            # the tables' steps of the Confidence
CONF_OFF = 5                # points a number has to be off ...
CONF_LEAST = 50             # ... on this many listings to be named at the end
CONF_LENGTHS = (2, 8, 24)
CONF_HISTORY = 10 * 60      # minutes the saved data has to reach back before a post without a hole (10h as in listings)
CONF_BATCH = 60             # your posts of an item for the same hours within 60 minutes are one batch, as in the fit
CONF_BUYERS = 72 * 60       # the minutes FM.Buyers reads, which a save keeps the records of (FM.LIMITS.detailHours)
CONF_COVER = 120            # ... and needs of clean scan intervals (MIN_COVER)
CONF_PLAN = 12 * 60         # a listing is a pick's when it went up within 12h of the plan (as in listings)
CONF_PLAN_PRICE = 1.025     # ... and at the planned price, when its Confidence is measured: one step of the price rule either way
CONF_CHAIN = 7 * 1440       # units that came back are the first ones of the item's next post within 7 days (FRV-1015)
END_WAIT = 2 * 1440         # "your record": batches this old are judged, what they brought is mostly told by then
CONF_FIRST = (0.25, 0.5)    # the order of picks: what the first quarter and the first half of the gold brought
CONF_KINDS = (('i', 'items'), ('c', 'commodities'))
CONF_NUMBER = r'-?\d+(?:\.\d+)?'
# the terms of the formula: (name in trade/Confidence.lua, title, the value of an input, the upper ends of its first three
# bands, the bands' names, the name of the band without a value)
CONF_LOAD = lambda i: (i['units'] + i['listed']) / (i['perDay'] / 3 + 0.1)
CONF_TERMS = {
    'i': (('load', 'your units a buyer of 8 hours', CONF_LOAD, (0.25, 1, 4),
           ('up to 0.25', '0.25 to 1', '1 to 4', 'over 4'), 'buyers not known'),
          ('race', 'buyers among buyers and answers',
           lambda i: None if i['bought'] is None else (i['bought'] + 0.5) / (i['bought'] + i['answers'] + 1), (0.25, 0.5, 0.75),
           ('up to 25%', '25 to 50%', '50 to 75%', 'over 75%'), 'not known'),
          ('over', 'price above the usual one', lambda i: i['price'] / i['usual'] - 1 if i['usual'] else None, (0, 0.10, 0.30),
           ('at it or under', 'up to 10%', '10 to 30%', 'over 30%'), 'no usual price'),
          ('unsold', 'yours of 3 days at the price, not sold out', lambda i: i['unsold'], (0, 1, 3),
           ('none', '1', '2 to 3', '4 or more'), '-'),
          ('gain', 'profit a unit', lambda i: None if i['cost'] is None else (1 - AH_CUT) * i['price'] - i['cost'],
           (-1e-9, 5000, 20000), ('a loss', 'up to 50s', '50s to 2g', 'over 2g'), 'cost not known'),
          ('view', 'units of others under it (half of those at it)',
           lambda i: None if i['under'] is None else i['under'] + i['at'] / 2, (0, 5, 20),
           ('none', 'up to 5', '5 to 20', 'over 20'), 'no view')),
    'c': (('load', 'your units a buyer of 8 hours', CONF_LOAD, (0.05, 0.25, 1),
           ('up to 0.05', '0.05 to 0.25', '0.25 to 1', 'over 1'), 'buyers not known'),
          ('over', "price above the week's median", lambda i: i['price'] / i['median'] - 1 if i['median'] else None, (0, 0.10, 0.30),
           ('at it or under', 'up to 10%', '10 to 30%', 'over 30%'), 'no median')),
}


def confidence_constants(addon):
    """the constants of trade/Confidence.lua: {'i': ITEM, 'c': COMMODITY (each {'start': 1.438, ..., 'h2': (a, b), 'h24':
    (a, b)}), 'LEAST', 'MOST', 'VIEW_AGE' (seconds), 'UNSOLD_DAYS' (minutes), 'STOOD', 'SAME_PRICE', 'NEAR', 'FLOW_DAYS'} and
    'PRICE' (the price rule's: STEP, STEPS, MOST, LEAST), 'MARK_FULL' and 'MARK_GONE' (hours) of scan/AnsweredLog.lua;
    None when a file or one of them cannot be read"""
    texts = []
    for folder, name in (('trade', 'Confidence.lua'), ('scan', 'AnsweredLog.lua')):
        try:
            with open(os.path.join(addon, folder, name), encoding='utf-8') as fh:
                texts.append(re.sub(r'--[^\n]*', '', fh.read()))
        except OSError:
            return None
    text, log = texts
    out = {}
    for kind, name, needs in (('i', 'ITEM', ('start', 'load', 'race', 'over', 'overMax', 'unsold', 'gain', 'loss', 'noCost',
                                             'view', 'ahead', 'unknown')),
                              ('c', 'COMMODITY', ('start', 'load', 'over', 'unknown'))):
        block = re.search(r'^local %s = \{\n(.*?)^\}' % name, text, re.M | re.S)
        if not block:
            return None
        got = {n: float(v) for n, v in re.findall(r'\b(\w+)\s*=\s*(%s)' % CONF_NUMBER, block.group(1))}
        got.update((n, (float(a), float(b))) for n, a, b in
                   re.findall(r'\b(h2|h24)\s*=\s*\{\s*(%s)\s*,\s*(%s)\s*\}' % (CONF_NUMBER, CONF_NUMBER), block.group(1)))
        if any(n not in got for n in needs + ('h2', 'h24')):
            return None
        out[kind] = got
    ends = re.search(r'^local LEAST, MOST = (%s), (%s)' % (CONF_NUMBER, CONF_NUMBER), text, re.M)
    if not ends:
        return None
    out['LEAST'], out['MOST'] = float(ends.group(1)), float(ends.group(2))
    for name in ('VIEW_AGE', 'UNSOLD_DAYS', 'STOOD', 'SAME_PRICE', 'NEAR', 'FLOW_DAYS', 'MARK_FULL', 'MARK_GONE'):
        got = re.search(r'^local %s = ([\d.]+(?: \* [\d.]+)*)[ \t]*$' % name, log if name.startswith('MARK') else text, re.M)
        if not got:
            return None
        out[name] = math.prod(float(x) for x in got.group(1).split(' * '))
    block = re.search(r'^local PRICE = \{\n(.*?)^\}', text, re.M | re.S)
    out['PRICE'] = {n: float(v) for n, v in re.findall(r'\b(\w+)\s*=\s*(%s)' % CONF_NUMBER, block.group(1))} if block else {}
    if any(n not in out['PRICE'] for n in ('STEP', 'STEPS', 'MOST', 'LEAST')):
        return None
    return out


def confidence_of(i, hours, C):
    """FM.ConfidenceOf: the chance that a unit of a listing sells within its 2, 8 or 24 hours and the parts of the 8 hours'
    logit. i: commodity, price, units, listed, perDay; an item's bought, answers, usual, unsold, cost, under, at; a
    commodity's median (None: not known, counts nothing). C: confidence_constants"""
    c = C['c' if i.get('commodity') else 'i']
    if not i.get('perDay') or i['perDay'] <= 0:
        parts = {'unknown': math.log(c['unknown'] / (1 - c['unknown']))}
    else:
        parts = {'start': c['start'],
                 'load': c['load'] * math.log(max(1e-9, (i['units'] + (i.get('listed') or 0)) / (i['perDay'] / 3 + 0.1)))}
        if i.get('commodity'):
            if i.get('median') and i['median'] > 0:
                parts['over'] = c['over'] * max(0, i['price'] / i['median'] - 1)
        else:
            if i.get('bought') is not None and i.get('answers') is not None:
                parts['race'] = c['race'] * math.log((i['bought'] + 0.5) / (i['bought'] + i['answers'] + 1))
            if i.get('usual') and i['usual'] > 0:
                parts['over'] = c['over'] * min(c['overMax'], max(0, math.log(i['price'] / i['usual'])))
            if i.get('unsold') is not None:
                parts['unsold'] = c['unsold'] * math.log(1 + i['unsold'])
            if i.get('cost') is not None:
                gain = (1 - AH_CUT) * i['price'] - i['cost']
                parts['gain'] = c['gain'] * math.log(1 + max(0, gain) / 10000)
                if gain < 0:
                    parts['loss'] = c['loss']
            else:
                parts['noCost'] = c['noCost']
            if i.get('under') is not None:
                parts['view'] = c['view'] + c['ahead'] * math.log(1 + i['under'] + (i.get('at') or 0) / 2)
    z = sum(parts.values())
    if hours in (2, 24):
        a, b = c['h%d' % hours]
        z = a + b * z
    return max(C['LEAST'], min(C['MOST'], 1 / (1 + math.exp(-z)))), parts


def confidence_look(m, price, units, cost, others):
    """the inputs of confidence_of for a listing of `units` at a price beside the auctions of others, [(unit, units)]. m:
    commodity, perDay, usual (a commodity's median), an item's bought, answers and listings of 3 days not sold out by price
    (unsold: a function, None: none)"""
    i = {'commodity': m['commodity'], 'price': price, 'units': units, 'listed': m.get('listed') or 0, 'perDay': m['perDay']}
    if m['commodity']:
        i['median'] = m['usual']
    else:
        i.update({'bought': m['bought'], 'answers': m['answers'], 'usual': m['usual'], 'cost': cost,
                  'unsold': m['unsold'](price) if m.get('unsold') else 0,
                  'under': sum(q for u, q in others if u < price), 'at': sum(q for u, q in others if u == price)})
    return i


def confidence_prices(m, units, cost, others, C, deposits, floor=None, last=24, least=1):
    """FM.ConfidencePrices, the price rule (FRV-1021): {2, 8, 24 (up to last): line}, a line {'price', 'chance', 'gain', 'i'} or,
    without a price, {'why': 'fair' or 'pays', 'chance', 'i' (of the one that comes closest)}; None when no price is known.
    m, others: confidence_look's; deposits: an unsold unit's by hours; floor: "Sell at least" (None: none); least: the
    lowest price the AH allows. Not ported: your own cheapest auction, an item's mark and a view that ends at a price"""
    P = C['PRICE']
    bottom = max(least, math.ceil(floor - 0.001)) if floor is not None else least
    cheapest, usual = min((u for u, _ in others), default=None), m['usual']
    if cheapest is None and not usual:
        return None
    most = P['MOST'] * max(usual or 0, cheapest or 0)
    if not m['perDay'] or m['perDay'] <= 0:
        most = cheapest - 1 if cheapest else usual
    prices = set()

    def add(price):
        price = int(math.floor(price + 0.5))
        if bottom <= price <= most + 0.5:
            prices.add(price)

    if m['commodity']:
        if cheapest:
            add(cheapest - 1)
        if usual and not (cheapest and usual >= cheapest - 1):
            add(usual)
    else:
        for u, _ in others:
            add(u - 1)
        if usual:
            add(usual)
        if floor is not None:
            price = bottom
            for _ in range(int(P['STEPS']) - 1):
                price *= P['STEP']
                if price > most:
                    break
                add(price)
    # others at the least an auction may ask: beside them; "Sell at least" itself, also under the whole market
    if floor is not None or cheapest and cheapest - 1 < bottom <= cheapest:
        prices.add(bottom)
    rows = [(price, confidence_look(m, price, units, cost, others), sum(q for u, q in others if u < price))
            for price in sorted(prices)]
    lines, shorter = {}, 0
    for hours in CONF_LENGTHS:
        best = near = None
        above = False
        for price, i, under in rows:
            chance, at_least = confidence_of(i, hours, C)[0], floor is not None and price == bottom
            is_open = under <= max(1, (m['perDay'] or 0) * hours / 24) and chance >= shorter
            if not (is_open or at_least):
                continue
            gain = units * (chance * ((1 - AH_CUT) * price - (cost or 0)) - (1 - chance) * (deposits.get(hours) or 0))
            paying = is_open and not at_least
            if near is None or paying and (not above or chance > near['chance']):
                near = {'chance': chance, 'i': i}
            above = above or paying
            if is_open and chance >= P['LEAST'] and gain > 0 and (best is None or gain * chance > best['gain'] * best['chance']):
                best = {'price': price, 'chance': chance, 'gain': gain, 'i': i}
        if not above and floor is not None:
            best = None
        if best:
            shorter = best['chance']
        else:
            best = dict(near or {}, why='fair' if above and near['chance'] < P['LEAST'] else 'pays')
        lines[hours] = best
        if hours == last:
            break
    return lines


_LIST_CONSTANTS = []


def _list_constants():
    """confidence_constants of the AddOn this tool lies in, read once: what a flip's list price is made with"""
    if not _LIST_CONSTANTS:
        C = confidence_constants(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
        if not C:
            raise SystemExit('trade/Confidence.lua or scan/AnsweredLog.lua cannot be read: no list price for a flip')
        _LIST_CONSTANTS.append(C)
    return _LIST_CONSTANTS[0]


class ConfidenceData:
    """what the file and its older copies tell of the items you listed, joined (a record or a day of a newer copy wins):
    recs = {key: records, oldest first}, rolls = {key: whole_rolls' days}, flows = {key: {UTC day: (buyers, answers,
    minutes, from)}}: the daily lines that hold both (FRV-1020) and tell what no record does; from = the first record after
    the scans the line holds, None for a day without records. looks = {key: the complete searches, oldest first}. spans =
    {key: [(from, to, of a daily line)]}: the times a copy or a daily line tells the item's market of, with or without
    auctions. signs = {key: {(the minute its price was answered within minutes, the minute of that listing's post, its
    price)}} (R.answered, FRV-1020)"""

    def __init__(self, m, older=()):
        self.copies, self.posts, self.spans, self.signs = 0, {}, {}, {}
        for line in as_list(m.r.get('posts')):
            f = str(line).split(',')
            if len(f) > 6 and b36(f[0]) is not None:
                self.posts.setdefault(f[2], []).append((EPOCH + b36(f[0]) * 60, b36(f[4]) or 0))
        recs, rolls, lines, looks = ({key: {} for key in self.posts} for _ in range(4))
        # the materials of what you posted: their records tell a recipe's cost at a post
        recipes = _recipes(m)
        mats = {k for key in self.posts if key in recipes for k, _ in recipes[key]['mats']} - set(self.posts)
        recs.update((key, {}) for key in mats)
        for c in saved_copies(m, older):
            self.copies += 1
            until = self._until(c)
            for key, at in answered_signs(as_list(c.r.get('answered'))).items():
                self.signs.setdefault(key, set()).update(at)
            for key in mats:
                for rec in c.records(key):
                    if rec['t']:
                        recs[key].setdefault((rec['t'], rec['kind']), rec)
            for key in self.posts:
                own = [rec for rec in c.records(key) if rec['t']]
                for rec in own:
                    recs[key].setdefault((rec['t'], rec['kind']), rec)
                had = c.rollups(key)
                for roll in whole_rolls(had, own):
                    rolls[key].setdefault(roll['day'], roll)
                first = min((rec['t'] for rec in own if rec['kind'] == 'r'), default=None)
                # a save has every record of the 72 hours before it (the AddOn prunes by the clock, not by the last scan),
                # some items' longer: none in there is a word too
                begin = min((rec['t'] - (rec.get('gap') or 0) * 60 for rec in own if rec['kind'] == 'r'), default=math.inf)
                self.spans.setdefault(key, []).append((min(begin, c.saved_at - CONF_BUYERS * 60), until, False))
                for roll in had:
                    if roll['bought'] is not None:
                        lines[key].setdefault(roll['day'], []).append((roll['gap'], roll['bought'], roll['answers'], first))
                for s in c.searches(key):
                    if s['t'] and s['full'] and s['exact']:
                        looks[key].setdefault((s['t'], s['kind']), s)
            del c   # before the next copy is read
        self.recs = {key: [got[at] for at in sorted(got)] for key, got in recs.items()}
        self.rolls = {key: [got[day] for day in sorted(got)] for key, got in rolls.items()}
        self.looks = {key: [got[at] for at in sorted(got)] for key, got in looks.items()}
        self.flows = {key: self._flows(key, got) for key, got in lines.items()}
        for key, days in self.flows.items():
            self.spans[key] += [(EPOCH + day * 86400, line[3] or EPOCH + (day + 1) * 86400, True) for day, line in days.items()]

    @staticmethod
    def _until(c):
        """when a copy's data ends: its last scan or look at your auctions. The file can be younger, when it was copied"""
        stamps = [t for t in (stamp_to_epoch(s[0][1:]) for s in c.scans) if t]
        stamps += [snap['t'] for snap in (c.r.get('owned') or {}).values()
                   if isinstance(snap, dict) and isinstance(snap.get('t'), (int, float))]
        return min(c.saved_at, max(stamps)) if stamps else c.saved_at

    def records(self, key):
        """as Market.records: _listing_rows reads the joined records as those of one older copy"""
        return self.recs.get(str(key), [])

    def _flows(self, key, lines):
        """a day's scans leave the records for its line one by one: the line of a day without records tells all of it, that
        of the day the records begin in the scans before them; any other day is told by its records alone"""
        begin = {}
        for rec in self.recs[key]:
            if rec['kind'] == 'r':
                begin.setdefault(_utc_day(rec['t']), rec)
        out = {}
        for day, got in lines.items():
            rec = begin.get(day)
            if rec:
                if rec['t'] - (rec.get('gap') or 0) * 60 <= EPOCH + day * 86400:
                    continue   # the records tell the day from its first minute on
                got = [line for line in got if line[3] == rec['t']]
            if got:
                gap, bought, answers, _ = max(got, key=lambda line: line[0])
                out[day] = (bought, answers, gap, rec['t'] if rec else None)
        return out

    def reach(self, key, t):
        """the moment from which on the saved data tells the item's market up to t without a hole; t itself inside one. The line
        of t's own day tells nothing: it holds what came after t too (as in flow)"""
        start = t
        for since, until, line in sorted(self.spans.get(key, ()), key=lambda span: -span[1]):
            if since < start <= until and not (line and until > t):
                start = since
        return start

    def mark(self, key, minute, C, book=None):
        """the weight of the item's mark (FM.AnsweredMark, FRV-1023) at a post: 1 up to a day after the sign before it that
        weighs the most, then evenly less, 0 without one. A sign whose listing (of book) was over by then counts by the part
        of it that did not sell (FRV-1358)"""
        weight = 0
        for at, posted, unit in self.signs.get(key, ()):
            hours = (minute - at) // 60
            if at >= minute or hours >= C['MARK_GONE']:
                continue
            part = 1
            for L in book.by_key.get(key, ()) if book else ():
                if L['t'] == posted and L['unit'] == unit:
                    sold = book.sold_before(L, minute)
                    if sold >= L['n'] or L['finish'] <= minute:
                        part = max(0, 1 - sold / L['n'])
                    break
            weight = max(weight, part * min(1, (C['MARK_GONE'] - hours) / (C['MARK_GONE'] - C['MARK_FULL'])))
        return weight

    def flow(self, key, since, until, capped=False):
        """(buyers, answers, minutes covered) of the item between two moments, as FlowOf of trade/Confidence.lua counts them;
        capped: a relist burst as FM.Buyers caps it. A daily line counts when its whole day is inside"""
        bought = answers = cover = 0
        before = quantity = None
        for rec in self.recs.get(key, []):
            if rec['t'] > until:
                break
            if rec['kind'] == 'r':
                gap = rec.get('gap')
                if rec['t'] > since and gap and 0 < gap <= CLEAN_GAP_MIN:
                    cover += gap
                    if not rec.get('unchanged'):
                        bought += self._units(rec, quantity) if capped else rec.get('soldLow') or 0
                        answers += self._answered(key, rec, before)
                quantity = rec.get('qty') or 0
            if rec.get('min'):
                before = rec
        for day, (b, a, gap, rest) in self.flows.get(key, {}).items():
            start = EPOCH + day * 86400
            if start >= since and (rest or start + 86400) <= until:
                bought, answers, cover = bought + b, answers + a, cover + gap
        return bought, answers, cover

    @staticmethod
    def _units(rec, quantity):
        """FM.BoughtUnits: the units bought at the cheapest price, a relist burst capped"""
        sold = rec.get('sold') or 0
        units = rec['soldLow'] if rec.get('soldLow') is not None else sold * 0.3
        if (rec.get('scans') or 1) == 1 and quantity and sold > 0.3 * quantity and (rec.get('new') or 0) >= 0.5 * sold:
            units = min(units, 0.15 * quantity)
        return units

    def _answered(self, key, rec, before):
        """FM.RecordAnswers: new auctions at the cheapest price of the record before or under it, none of them yours"""
        low = rec.get('newMin')
        if not before or not low or low > before['min'] or not rec.get('new'):
            return 0
        return 0 if any(unit == low and before['t'] < t <= rec['t'] for t, unit in self.posts[key]) else 1

    def median(self, key, t):
        """a commodity's usual price: the median of the average cheapest prices of the 7 local days before t's"""
        today, sums = _day_index(t), {}
        for rec in self.recs.get(key, []):
            day = _day_index(rec['t'])
            if rec.get('min') and today - USUAL_DAYS <= day < today:
                e, scans = sums.setdefault(day, [0, 0]), rec.get('scans') or 1
                e[0], e[1] = e[0] + scans * rec['min'], e[1] + scans
        prices = {day: s / n for day, (s, n) in sums.items()}
        for roll in self.rolls.get(key, []):
            day = _roll_day(roll['day'])
            if roll['avgMin'] is not None and today - USUAL_DAYS <= day < today:
                prices[day] = roll['avgMin']
        return _median(list(prices.values()))

    def view(self, key, t, age):
        """(moment, ladder with yours in it) of the newest view of the item's auctions at a post, at most age seconds old: a
        complete search, else the last scan (without its ladder: made of the numbers its record keeps); None without one"""
        for s in reversed(self.looks.get(key, [])):
            if t - age <= s['t'] <= t:
                return s['t'], s['ladder']
        for rec in reversed(self.recs.get(key, [])):
            if rec['kind'] == 'r' and rec['t'] <= t - 60:
                if rec['t'] < t - age:
                    return None
                return rec['t'], rec.get('ladder') or (approx_ladder(rec) if rec.get('min') else [])
        return None


def confidence_batches(listings):
    """{the listing's i: (its batch's units, the minute the batch begins)}: a pick, and the fit of FRV-1015, count the units
    of the whole batch, not those of one listing of it"""
    by, out = {}, {}
    for L in sorted(listings, key=lambda L: (L['t'], L['i'])):
        by.setdefault((L['key'], L['hours']), []).append(L)
    for posts in by.values():
        batch = []
        for L in posts + [None]:
            if batch and (L is None or L['t'] > batch[0]['t'] + CONF_BATCH):
                out.update((x['i'], (sum(y['n'] for y in batch), batch[0]['t'])) for x in batch)
                batch = []
            batch.append(L)
    return out


def confidence_inputs(row, m, data, book, C, batches):
    """what FM.Confidence would have known of a listing (a row of _listing_rows) when it went up. batches: confidence_batches"""
    key, t, price = row['key'], row['tE'], row['unit']
    units, start = batches[row['i']]
    own = [L for L in book.by_key.get(key, []) if L is not row and (L['t'], L['i']) < (row['t'], row['i'])]

    def gone(L):   # its cancelled units until the post
        return sum(at <= row['t'] for at in L['cancels'])

    def left(L):
        return max(0, L['n'] - book.sold_before(L, row['t']) - gone(L)) if L['finish'] > row['t'] else 0

    bought, _, cover = data.flow(key, t - CONF_BUYERS * 60, t, capped=True)
    i = {'commodity': row['kind'] == 'c', 'price': price, 'units': units,
         'listed': sum(left(L) for L in own if (L['hours'], batches[L['i']][1]) != (row['hours'], start)),
         'perDay': bought / cover * 1440 if cover >= CONF_COVER else None}
    if i['commodity']:
        i['median'] = data.median(key, t)
        return i
    since = EPOCH + (_utc_day(t) - C['FLOW_DAYS']) * 86400
    bought, answers, cover = data.flow(key, since, t)
    i['bought'], i['answers'] = (bought / cover * 1440, answers / cover * 1440) if cover >= CONF_COVER else (None, None)
    i['usual'] = usual_price([x for x in data.recs.get(key, []) if x.get('min')], data.rolls.get(key, []), t)
    i['unsold'] = sum(1 for L in own if row['t'] - L['t'] <= C['UNSOLD_DAYS'] and L['unit'] <= price * C['SAME_PRICE']
                      and book.sold_before(L, row['t']) < L['n'] and (row['t'] - L['t'] >= C['STOOD'] or gone(L)))
    i['cost'], i['under'], i['at'] = row['cost'], None, None
    view = None if m.has_variants(key) else data.view(key, t, C['VIEW_AGE'])
    if view:
        # yours in it: those that were up when it was taken (a search of the post's own minute can show the listing itself)
        seen = minutes_of(view[0])
        mine = [(L['unit'], max(0, L['n'] - book.sold_before(L, seen) - sum(at <= seen for at in L['cancels'])))
                for L in own + [row] if L['t'] <= seen < L['finish']]
        i['under'] = max(0, sum(level[1] for level in view[1] if level[0] < price) - sum(q for u, q in mine if u < price))
        i['at'] = max(0, sum(level[1] for level in view[1] if level[0] == price) - sum(q for u, q in mine if u == price))
        weight = data.mark(key, row['t'], C, book)
        if weight:
            # others near their cheapest price count as under yours (Ahead of trade/Confidence.lua, FRV-1023)
            others = {}
            for level in view[1]:
                others[level[0]] = others.get(level[0], 0) + level[1]
            for u, q in mine:
                others[u] = others.get(u, 0) - q
            near = C['NEAR'] * min((u for u, q in others.items() if q > 0), default=0)
            i['under'] += weight * sum(q for u, q in others.items() if q > 0 and price <= u <= near)
            if price <= near:
                i['at'] *= 1 - weight
    return i


def confidence_rows(m, data, book, C):
    """(your closed listings with the Confidence at their post, every listing's row, how many closed ones lie before the
    records, how many have an outcome nothing tells yet). A row's told: the listing is over, its character has read its
    auctions since and no sale waits for its mail (as FM.AnsweredSettle asks; also of one that sold out, or an alt's sales
    would count without what it did not sell). Each measured one: kind, hours, t, key, n, said (the Confidence for its hours), sold (the share of its units
    that sold in them), i, parts, sells ("Sells", FM.SellShare's rule, for its hours), row"""
    rows = _listing_rows(m, book, m.settings or {}, [data], at_post=True)
    out, early, untold, batches = [], 0, 0, confidence_batches([L for own in book.by_key.values() for L in own])
    for row in rows:
        over = row['finish'] <= book.now
        row['told'] = over and not row['open'] and not row['waits'] and book.looked.get(row['char'], -math.inf) >= row['finish']
        if not over or row['n'] <= 0 or not row['unit']:
            continue
        if not row['told']:
            untold += 1
            continue
        if data.reach(row['key'], row['tE']) > row['tE'] - CONF_HISTORY * 60:
            early += 1
            continue
        i = confidence_inputs(row, m, data, book, C, batches)
        said, parts = confidence_of(i, row['hours'], C)
        q, _ = sell_share(i['units'], i['listed'], i['perDay'], i['commodity'], row['unit'], i.get('usual'))
        out.append({'kind': row['kind'], 'hours': row['hours'], 't': row['t'], 'key': row['key'], 'n': row['n'], 'said': said,
                    'sold': min(1, row['sold'] / row['n']), 'i': i, 'parts': parts,
                    'sells': length_share(q, row['hours'], row['kind']), 'row': row})
    out.sort(key=lambda x: (x['t'], x['row']['i']))
    return out, rows, early, untold


def confidence_cell(rows, said='said'):
    """{n, units, said, sold (the mean share of a listing's units that sold), units_sold (of all their units), gap (sold -
    said in points), error (two standard errors of the gap, None for one listing)} of listings; None without any"""
    if not rows:
        return None
    n, units = len(rows), sum(x['n'] for x in rows)
    diffs = [100 * (x['sold'] - x[said]) for x in rows]
    return {'n': n, 'units': units, 'said': sum(x[said] for x in rows) / n, 'sold': sum(x['sold'] for x in rows) / n,
            'units_sold': sum(x['sold'] * x['n'] for x in rows) / units, 'gap': sum(diffs) / n,
            'error': 2 * statistics.stdev(diffs) / math.sqrt(n) if n > 1 else None}


def confidence_steps(rows, said='said'):
    """([(step, cell)] in steps of 10%, the mean of the steps' gaps without their sign, by listings)"""
    count = int(round(1 / CONF_STEP))
    groups = {}
    for x in rows:
        groups.setdefault(min(count - 1, int(x[said] / CONF_STEP + 1e-9)), []).append(x)
    steps = [('%d to %d%%' % (round(100 * k * CONF_STEP), round(100 * (k + 1) * CONF_STEP)), confidence_cell(groups[k], said))
             for k in sorted(groups)]
    return steps, sum(abs(c['gap']) * c['n'] for _, c in steps) / len(rows) if rows else None


def confidence_split(rows):
    """(the minute the newest third of the listings begins at, the older ones, the newest third)"""
    cut = rows[len(rows) - max(1, len(rows) // 3)]['t']
    return cut, [x for x in rows if x['t'] < cut], [x for x in rows if x['t'] >= cut]


def confidence_bands(rows, kind):
    """[(the term's name, its title, [(band, cell)])] of one kind's listings: four bands of the term's value and the
    listings without one. Where the buyers are not known no other term counts, so such a listing has the first one's alone"""
    out = []
    for name, title, value, ends, names, missing in CONF_TERMS[kind]:
        groups = {}
        for x in rows:
            if 'unknown' in x['parts']:
                if name == 'load':
                    groups.setdefault(missing, []).append(x)
                continue
            v = value(x['i'])
            groups.setdefault(missing if v is None else names[bisect.bisect_left(ends, v)], []).append(x)
        out.append((name, title, [(band, confidence_cell(groups[band])) for band in names + (missing,) if band in groups]))
    return out


def confidence_plans(m):
    """the plan log's lines of picks that list what they make or buy, oldest first: {t, char, key, kind, conf, rank,
    formula, hours, price and listing (None before 1.259), own: the plan's own choice, no amount of yours in it}"""
    out = []
    for line in as_list(m.r.get('plans')):
        f = str(line).split(',')
        t = b36(f[0])
        if len(f) < 9 or t is None or f[3] == 'learn':
            continue
        price, listing = plan_price(f)
        out.append({'t': t, 'char': f[1], 'key': f[2], 'kind': f[3], 'conf': int(f[7] or 0) / 100, 'rank': int(f[8] or 0),
                    'formula': plan_formula(f), 'hours': plan_hours(f), 'price': price,
                    'listing': listing / 100 if listing is not None else None,
                    'own': not (len(f) > 9 and ('e' in f[9] or 'r' in f[9]))})
    out.sort(key=lambda p: p['t'])
    return out


def _newest_line(lines, row, fits):
    """the newest plan line of a listing's item and character of the 12h before it that fits"""
    got = [p for p in lines.get((row['char'], row['key']), ()) if row['t'] - CONF_PLAN < p['t'] <= row['t'] and fits(p)]
    return got[-1] if got else None


def confidence_planned(rows, plans):
    """({'trust', 'planned'}: the measured listings of a pick with what its newest plan line of the same length said):
    trust = the "Conf." of a line before 1.259, how far its numbers could be trusted; planned = the Confidence of a line since
    then, for a listing at the planned price"""
    lines, out = {}, {'trust': [], 'planned': []}
    for p in plans:
        lines.setdefault((p['char'], p['key']), []).append(p)
    for x in rows:
        p = _newest_line(lines, x['row'], lambda p: p['hours'] == x['hours'])
        if p and p['price'] is None and p['kind'] not in ('wait', 'swait'):   # (a wait's Conf. was the wait's too)
            out['trust'].append(dict(x, line=p['conf']))
        elif p and p['price'] and 1 / CONF_PLAN_PRICE <= x['row']['unit'] / p['price'] <= CONF_PLAN_PRICE:
            out['planned'].append(dict(x, line=p['listing']))
    return out


def listing_ends(rows):
    """what the units of each listing brought in the end (FRV-1015): {the listing's i: {row, n (its fresh units), sold, back
    (copper after the cut), deposits (lost on the way by the units that sold or are still there)}}. Units that came back are
    the first ones of their character's next post of the item within 7 days, and count for the listing they were first in"""
    by, out = {}, {}
    for x in sorted(rows, key=lambda x: (x['t'], x['i'])):
        by.setdefault((x['char'], x['key']), []).append(x)
    for posts in by.values():
        pool = []   # [free from, units, the first listing, deposits lost a unit]
        for x in posts:
            need, parts = x['n'], []
            pool.sort(key=lambda p: p[0])
            for p in pool:
                take = min(need, p[1]) if x['t'] - CONF_CHAIN <= p[0] <= x['t'] + 2 else 0
                if take > 0:
                    parts.append((take, p[2], p[3]))
                    p[1], need = p[1] - take, need - take
            out[x['i']] = {'row': x, 'n': need, 'sold': 0, 'back': 0, 'deposits': 0}
            if need > 0:
                parts.append((need, x['i'], 0))
            sold, back = x['sold'] / x['n'], (x['expired'] + x['cancelled']) / x['n'] if x.get('told', True) else 0
            deposit = (x['dep8'] or 0) * x['hours'] / 8
            for units, first, lost in parts:
                e = out[first]
                e['sold'] += units * sold
                e['back'] += units * sold * (1 - AH_CUT) * x['unit']
                e['deposits'] += units * max(0, 1 - back) * lost
                if back > 0:
                    pool.append([x['finish'], units * back, first, lost + deposit])
        for _, units, first, lost in pool:
            out[first]['deposits'] += units * lost
    return out


def end_record(listings, at, usual, E):
    """FM.EndRecord (trade/picks/EndRecord.lua, FRV-1359) of one item's listings (oldest first) as known at minute `at`: what became of
    your units first listed in the last E['DAYS'] days, each followed over its relists: {n (units whose outcome is known), sold,
    share (that sold, the newer ones counting more), price (the sale's price against usual(the first listing)), lost (8h deposits
    a unit lost), lists, days (of those that sold)}; None under E['LEAST'] units"""
    pools, ended = {}, []
    for x in listings:
        if x['t'] >= at:
            break
        pool, parts, need = pools.setdefault(x['char'], []), [], x['n']
        pool.sort(key=lambda p: p['free'])
        for p in pool:
            take = min(need, p['n']) if x['t'] - E['CHAIN'] <= p['free'] <= x['t'] + E['SAME'] else 0
            if take > 0:
                parts.append(dict(p, n=take))
                p['n'], need = p['n'] - take, need - take
        if need > 0:
            parts.append({'n': need, 't': x['t'], 'first': x, 'lost': 0, 'lists': 0})
        over = x['finish'] <= at
        times = [(t, q) for t, q in x['times'] if over or t <= at]
        sold = x['sold'] if over else min(x['sold'], sum(q for _, q in times))
        cancels = [t for t in x['cancels'] if t <= at]
        quick = sum(t - x['t'] < E['QUICK'] for t in cancels)
        back = x['expired'] if over else 0
        up = max(0, x['n'] - sold - len(cancels) - back)
        when = sum(t * q for t, q in times) / sum(q for _, q in times) if times else x['finish']
        for p in parts:
            part = p['n'] / x['n']
            lost, lists = p['lost'] + x['hours'] / 8, p['lists'] + 1
            if sold > 0:
                ended.append(dict(p, n=part * sold, sold=True, lists=lists, days=(when - p['t']) / 1440, unit=x['unit']))
            if quick > 0:
                pool.append(dict(p, n=part * quick, lost=lost, free=max(cancels)))
            if len(cancels) > quick:
                pool.append(dict(p, n=part * (len(cancels) - quick), lost=lost, lists=lists, free=max(cancels)))
            if back > 0:
                pool.append(dict(p, n=part * back, lost=lost, lists=lists, free=x['finish']))
            if up > 0:
                ended.append(dict(p, n=part * up, sold=False))
    # a unit that came back did not sell, until it does; one whose first listing still runs is not known
    ended += [dict(p, sold=False) for pool in pools.values() for p in pool]
    out = dict.fromkeys(('n', 'sold', 'w', 'sw', 'price', 'pw', 'lost', 'lists', 'days'), 0)
    for p in ended:
        if p['n'] <= 1e-9 or p['t'] < at - E['DAYS'] * 1440 or not (p['sold'] or p['lists'] > 0):
            continue
        w = p['n'] * 0.5 ** ((at - p['t']) // 60 / 24 / E['HALF'])
        out['n'], out['w'], out['lost'] = out['n'] + p['n'], out['w'] + w, out['lost'] + w * p['lost']
        if p['sold']:
            was = usual(p['first'])
            out['sold'], out['sw'] = out['sold'] + p['n'], out['sw'] + w
            out['lists'], out['days'] = out['lists'] + w * p['lists'], out['days'] + w * p['days']
            if was:
                out['price'], out['pw'] = out['price'] + w * p['unit'] / was, out['pw'] + w
    if out['n'] < E['LEAST'] - 1e-6:
        return None
    sw, pw = out['sw'], out['pw']
    return {'n': out['n'], 'sold': out['sold'], 'share': sw / out['w'], 'lost': out['lost'] / out['w'],
            'price': out['price'] / pw if pw else None, 'lists': out['lists'] / sw if sw else None,
            'days': out['days'] / sw if sw else None}


def end_constants(addon):
    """the constants of trade/picks/EndRecord.lua; None when one of them cannot be read"""
    try:
        with open(os.path.join(addon, 'trade', 'picks', 'EndRecord.lua'), encoding='utf-8') as fh:
            text = re.sub(r'--[^\n]*', '', fh.read())
    except OSError:
        return None
    out = {}
    for name in ('DAYS', 'HALF', 'LEAST', 'PRIOR', 'CHAIN', 'SAME', 'QUICK'):
        got = re.search(r'^local %s = ([\d.]+(?: \* [\d.]+)*)[ \t]*$' % name, text, re.M)
        if not got:
            return None
        out[name] = math.prod(float(x) for x in got.group(1).split(' * '))
    return out


def record_rows(rows, every, data, book, E):
    """your batches of items with a record at their post (FRV-1359), held out in time: the record knows only what was told before.
    Each listing with fresh units at least END_WAIT old: {key, n (those units), q (the Confidence of the listing), chance (by the
    record), sold (the share of them that sold in the end), one, mine, end (copper a unit: what the Confidence and the record
    expected, what they brought; None without a cost or a usual price)}"""
    said, known, ends, out = {x['row']['i']: x for x in rows}, {}, listing_ends([x for x in every if x['kind'] == 'i']), []

    def usual(x):
        if x['i'] not in known:
            known[x['i']] = usual_price([r for r in data.recs.get(x['key'], []) if r.get('min')], data.rolls.get(x['key'], []),
                                        EPOCH + x['t'] * 60)
        return known[x['i']]

    for e in ends.values():
        row, x = e['row'], said.get(e['row']['i'])
        if not x or e['n'] <= 0 or row['t'] > book.now - END_WAIT:
            continue
        rec = end_record(book.by_key[row['key']], row['t'], usual, E)
        if not rec:
            continue
        q = x['said']
        chance = (rec['n'] * rec['share'] + E['PRIOR'] * q) / (rec['n'] + E['PRIOR'])
        got = {'key': row['key'], 't': row['t'], 'n': e['n'], 'q': q, 'chance': chance, 'sold': min(1, e['sold'] / e['n']),
               'one': None, 'mine': None, 'end': None}
        if row['cost'] and rec['price'] and usual(row):
            dep = row['dep8'] or 0
            net = (1 - AH_CUT) * min(row['unit'], rec['price'] * usual(row)) - row['cost']
            got['one'] = q * ((1 - AH_CUT) * row['unit'] - row['cost']) - (1 - q) * dep * row['hours'] / 8
            got['mine'] = chance * net - rec['lost'] * dep
            got['end'] = (e['back'] - e['sold'] * row['cost'] - e['deposits']) / e['n']
        out.append(got)
    return sorted(out, key=lambda x: x['t'])


def record_cell(rows):
    """{n, units, q, chance, sold (shares by units), off_q, off (the mean distance to what sold, in points), and by the units
    with a cost one, mine, end (copper a unit), far_one, far (the mean distance to what they brought)}; None without any"""
    if not rows:
        return None

    def mean(part, of):
        units = sum(x['n'] for x in part)
        return sum(x['n'] * of(x) for x in part) / units if units else None

    paid = [x for x in rows if x['end'] is not None]
    out = {'n': len(rows), 'units': sum(x['n'] for x in rows)}
    out.update((k, mean(rows, lambda x: x[k])) for k in ('q', 'chance', 'sold'))
    out.update((k, mean(paid, lambda x: x[k])) for k in ('one', 'mine', 'end'))
    out['off_q'], out['off'] = (100 * mean(rows, lambda x: abs(x[k] - x['sold'])) for k in ('q', 'chance'))
    out['far_one'], out['far'] = (mean(paid, lambda x: abs(x[k] - x['end'])) for k in ('one', 'mine'))
    return out


def confidence_picks(rows, plans):
    """the picks you listed, one per item, formula and day of a character, each with its first plan line: {char, day, formula,
    rank, score (the line's Confidence x the profit per gold), gold (what its units cost), end (what they brought over it),
    units, left (not sold yet)}, and how many listings had no known cost. Only the plan's own choices since 1.259 and the
    fresh units of a listing whose outcome is told (confidence_rows)"""
    lines, out, no_cost = {}, {}, 0
    for p in plans:
        if p['own'] and p['price']:
            lines.setdefault((p['char'], p['key']), []).append(p)
    for e in sorted(listing_ends(rows).values(), key=lambda e: (e['row']['t'], e['row']['i'])):
        row = e['row']
        p = _newest_line(lines, row, lambda p: True) if e['n'] > 0 and row['told'] else None
        if not p:
            continue
        if not row['cost'] or row['cost'] <= 0:
            no_cost += 1
            continue
        day = _day_index(row['tE'])
        pick = out.setdefault((row['char'], day, p['formula'], row['key']), {
            'char': row['char'], 'day': day, 'formula': p['formula'], 'rank': p['rank'], 't': row['t'], 'gold': 0, 'end': 0,
            'score': p['listing'] * ((1 - AH_CUT) * p['price'] / row['cost'] - 1), 'units': 0, 'left': 0})
        pick['gold'] += e['n'] * row['cost']
        pick['end'] += e['back'] - e['sold'] * row['cost'] - e['deposits']
        pick['units'] += e['n']
        pick['left'] += e['n'] - e['sold']
    return list(out.values()), no_cost


def confidence_orders(picks):
    """[{formula, order, days, picks, gold, end, first: [(gold, brought) of the first quarter, of the first half]}]: per Picks
    formula the order its plans used and Confidence x profit per gold on the same picks. They are ordered within one
    character's day (two picks or more); the pick the share ends in counts with its part"""
    out = []
    for formula in sorted({p['formula'] for p in picks}):
        days = {}
        for p in picks:
            if p['formula'] == formula:
                days.setdefault((p['char'], p['day']), []).append(p)
        days = [day for day in days.values() if len(day) > 1]
        if not days:
            continue
        for order, by in (('as planned', lambda p: (p['rank'], p['t'])), ('Confidence x profit', lambda p: (-p['score'], p['t']))):
            first = []
            for share in CONF_FIRST:
                gold = end = 0
                for day in days:
                    room = share * sum(p['gold'] for p in day)
                    for p in sorted(day, key=by):
                        part = min(1, room / p['gold'])
                        gold, end, room = gold + part * p['gold'], end + part * p['end'], room - part * p['gold']
                        if room <= 0:
                            break
                first.append((gold, end))
            every = [p for day in days for p in day]
            out.append({'formula': formula, 'order': order, 'days': len(days), 'picks': len(every), 'first': first,
                        'gold': sum(p['gold'] for p in every), 'end': sum(p['end'] for p in every)})
    return out


def answered_signs(log):
    """{key: its signs, each (its minute, the minute of the listing's post, its price)} of the log of answered listings
    (R.answered, scan/AnsweredLog.lua)"""
    signs = {}
    for line in log:
        f = str(line).split(',')
        if len(f) > 6 and b36(f[0]) is not None:
            signs.setdefault(f[1], []).append((b36(f[0]), b36(f[0]) - (b36(f[4]) or 0), b36(f[2])))
    return signs


def confidence_answered(rows, log):
    """(signs, items, [(group, listings)]) of the log of answered listings (R.answered, FRV-1020): your measured listings of
    items since its first line, by the time since the item's last sign before them; None while the log is empty"""
    signs = answered_signs(log)
    if not signs:
        return None
    start = min(min(at)[0] for at in signs.values())
    groups = [('within a day of a sign', []), ('1 to 3 days after', []), ('later', []), ('no sign before it', [])]
    for x in rows:
        if x['kind'] != 'i' or x['t'] < start:
            continue
        before = [at for at, _, _ in signs.get(x['key'], ()) if at < x['t']]
        age = x['t'] - max(before) if before else None
        groups[3 if age is None else 0 if age <= 1440 else 1 if age <= 3 * 1440 else 2][1].append(x)
    return sum(len(at) for at in signs.values()), len(signs), groups


def _conf_cells(c):
    return [c['n'], c['units'], '%.0f%%' % (100 * c['said']), '%.0f%%' % (100 * c['sold']), '%+.0f' % c['gap'],
            '%.0f' % c['error'] if c['error'] is not None else '-', '%.0f%%' % (100 * c['units_sold'])]


CONF_HEAD = ['listings', 'units', 'said', 'sold', 'gap', '+-', 'of all units']


def cmd_confidence(m, args):
    C = confidence_constants(args.addon)
    if not C:
        sys.exit('The constants of the Confidence were not found in trade/Confidence.lua (pass --addon <AddOns/ForeverFreeMarket folder>)')
    data = ConfidenceData(m, args.older)
    book = listings_book(m)
    rows, every, early, untold = confidence_rows(m, data, book, C)
    off = []   # (what, cell) of every number the end looks at

    def note(what, cell):
        if cell and cell['n'] >= CONF_LEAST and abs(cell['gap']) > CONF_OFF:
            off.append((what, cell))

    print('%d saved cop%s; %d closed listings of yours measured%s' % (
        data.copies, 'y' if data.copies == 1 else 'ies', len(rows),
        ', %s to %s' % (when(rows[0]['row']['tE']), when(rows[-1]['row']['tE'])) if rows else ''))
    if early:
        _say('%d more are left out: the saved data does not tell the %d hours before the post (a save keeps 72 hours of '
             'records, and buyers and answers a day since FRV-1020; --older <copies of ForeverFreeMarket.lua> adds what they '
             'still had, a hole between two of them stays one).' % (early, CONF_HISTORY // 60))
    if untold:
        _say('%d more are left out: nothing tells their outcome yet (their character has not opened the Auction House since '
             'they ended, or the mail of a sale can still come).' % untold)
    if not rows:
        print('Nothing to measure: no closed listing of yours with records of its item before it.')
        return
    _say('said: the mean Confidence at the post for the listing\'s hours; sold: the mean share of a listing\'s units that sold '
         'in them; gap: sold less said, in points; +-: two standard errors of the gap, as if no two listings had to do with '
         'each other; of all units: a listing of many units counts as many. %d of the listings you cancelled: they count what '
         'they had sold by then, as in the fit.' % sum(1 for x in rows if x['row']['cancelled']))

    def steps_table(groups, said='said', noted=True):
        tab = []
        for label, part in groups:
            steps, mean = confidence_steps(part, said)
            for step, c in steps:
                tab.append(['%s, %s' % (label, step)] + _conf_cells(c) + [''])
                if noted:
                    note('%s, %s' % (label, step), c)
            if part:
                c = confidence_cell(part, said)
                tab.append(['%s, all' % label] + _conf_cells(c) + ['%.1f' % mean])
                if noted:
                    note('%s, all' % label, c)
        table(tab, [''] + CONF_HEAD + ['mean gap'])

    print('\n== Said against sold, by length')
    lengths = [('%s %dh' % (label, h), [x for x in rows if x['kind'] == k and x['hours'] == h])
               for k, label in CONF_KINDS for h in CONF_LENGTHS]
    steps_table(lengths)
    none = [label for label, part in lengths if not part]
    if none:
        print('Not measured, no listing: %s' % ', '.join(none))

    print('\n== "Conf." and "Sells" on the listings of a pick (up to 12h after its plan, the same length)')
    plans = confidence_plans(m)
    planned = confidence_planned(rows, plans)
    for name, title, said in (('trust', '"Conf." of a plan before 1.259, how far its numbers could be trusted', 'line'),
                              ('trust', '"Sells" on the same listings', 'sells'),
                              ('trust', 'the Confidence on the same listings', 'said'),
                              ('planned', '"Conf." of a plan since 1.259, listed at the planned price', 'line')):
        got = planned[name]
        if got:
            print('%s:' % title)
            steps_table([(label, [x for x in got if x['kind'] == k]) for k, label in CONF_KINDS], said, name == 'planned')
        elif said == 'line':
            print('%s: not measured, no such listing' % title)
    if planned['trust']:
        _say('No plan line holds "Sells": it is worked out here by its rule (FM.SellShare, without the correction by the item\'s '
             'own listings).')

    cut, older, newest = confidence_split(rows)
    print('\n== The newest third of the listings apart (since %s)' % when(epoch_of(cut)))
    tab = []
    for label, group in [('%s %dh' % (label, h), (k, h)) for k, label in CONF_KINDS for h in CONF_LENGTHS]:
        for name, side in (('before', older), ('newest third', newest)):
            chosen = [x for x in side if (x['kind'], x['hours']) == group]
            c = confidence_cell(chosen)
            if c:
                tab.append(['%s, %s' % (label, name)] + _conf_cells(c) + ['%.1f' % confidence_steps(chosen)[1]])
                note('%s, %s' % (label, name), c)
    table(tab, [''] + CONF_HEAD + ['mean gap'])

    print('\n== The terms of the formula, every length')
    for kind, label in CONF_KINDS:
        tab = []
        for name, title, bands in confidence_bands([x for x in rows if x['kind'] == kind], kind):
            for band, c in bands:
                tab.append(['%s: %s' % (title, band)] + _conf_cells(c))
                note('%s, %s: %s (%s)' % (label, title, band, name), c)
        if tab:
            table(tab, [label] + CONF_HEAD)

    print('\n== Your record with an item (FRV-1359): what it said before a batch against what the batch brought')
    E = end_constants(args.addon)
    held = record_rows(rows, every, data, book, E) if E else []
    if held:
        half = held[len(held) // 2]['t']
        cells = [(label, record_cell(part)) for label, part in (
            ('all', held), ('the older half', [x for x in held if x['t'] < half]), ('the newer half', [x for x in held if x['t'] >= half]),
            ('one listing under 15%', [x for x in held if x['q'] < C['PRICE']['LEAST']]),
            ('a record under 50%', [x for x in held if x['chance'] < 0.5]))]

        def silver(copper):
            return '-' if copper is None else money(copper)
        table([[label, c['n'], '%.0f' % c['units'], '%.0f%%' % (100 * c['q']), '%.0f%%' % (100 * c['chance']),
                '%.0f%%' % (100 * c['sold']), '%.0f / %.0f' % (c['off_q'], c['off']), silver(c['one']), silver(c['mine']),
                silver(c['end']), '%s / %s' % (silver(c['far_one']), silver(c['far']))] for label, c in cells if c],
              ['', 'batches', 'units', 'one listing', 'record', 'sold', 'off by', 'one listing', 'record', 'brought', 'off by'])
        _say('Batches of items with a record of %d units or more at their post, at least %d days old, by units. The record knows only '
             'what was told before the post. One listing: its Confidence, and what it expected a unit to bring; sold and brought: in '
             'the end, over all relists, the deposits counted. Off by: the mean distance, one listing / record.'
             % (E['LEAST'], END_WAIT // 1440))
    else:
        print('Not measured: %s' % ('no batch of an item with a record' if E else 'trade/picks/EndRecord.lua was not found'))

    print('\n== The order of picks: what the gold it puts first brought in the end')
    picks, no_cost = confidence_picks(every, plans)
    orders = confidence_orders(picks)
    if orders:
        def brought(gold, end):
            return '%s (%+.0f%%)' % (money(end), 100 * end / gold if gold else 0)
        table([[o['formula'], o['order'], o['days'], o['picks'], money(o['gold'])] + [brought(*f) for f in o['first']] +
               [brought(o['gold'], o['end'])] for o in orders],
              ['formula', 'order', 'days', 'picks', 'gold', 'first quarter', 'first half', 'all of it'])
        _say('Your listings of fresh units within 12h of a plan line with a price and a Confidence (since 1.259; no plan around '
             'your own amounts), ordered within one character\'s day of two picks or more. Brought: the sales after the cut less '
             'the cost and every deposit lost, over all later listings of the same units; %.0f of %.0f units are not sold yet. '
             'Confidence x profit: per gold, at the planned price.' % (sum(p['left'] for p in picks), sum(p['units'] for p in picks)))
    else:
        lines = sum(1 for p in plans if p['price'])
        print('Not measured: %s' % ('the plan log has no line with a price and its Confidence (plans since 1.259)' if not lines else
                                    'no day with two listed picks of such plans (%d plan lines, %d listed picks)' % (lines, len(picks))))
    if no_cost:
        print('%d listings of picks left out: their cost is not known' % no_cost)

    print('\n== Answered within minutes (the log of FRV-1020)')
    answered = confidence_answered(rows, as_list(m.r.get('answered')))
    if answered:
        signs, items, groups = answered
        print('%d sign%s on %d item%s; your listings of items since the first one:' % (
            signs, '' if signs == 1 else 's', items, '' if items == 1 else 's'))
        cells = [(label, confidence_cell(part)) for label, part in groups]
        table([[label] + _conf_cells(c) for label, c in cells if c], [''] + CONF_HEAD)
        for label, c in cells:
            note('items, answered: %s' % label, c)
    else:
        print('Not measured: the log is empty')

    print('\n== Off by more than %d points on %d listings or more' % (CONF_OFF, CONF_LEAST))
    for what, c in sorted(off, key=lambda e: -abs(e[1]['gap'])):
        print('  %s: said %.0f%%, sold %.0f%% (%d listings, %+.0f points%s)' % (
            what, 100 * c['said'], 100 * c['sold'], c['n'], c['gap'],
            '' if abs(c['gap']) > c['error'] else ', within the +-%.0f of chance' % c['error']))
    if off:
        _say('Candidates for a new fit of the constants of trade/Confidence.lua (how: FRV-1015).')
    else:
        print('  none: no new fit needed')


def main(argv=None):
    ap = argparse.ArgumentParser(description='ForeverFreeMarket analyzer')
    ap.add_argument('--sv', help='path to WTF/.../SavedVariables/ForeverFreeMarket.lua')
    ap.add_argument('--addon', help='path to Interface/AddOns/ForeverFreeMarket')
    ap.add_argument('--realm', help='realm-faction filter')
    ap.add_argument('--char', help="the character whose own settings count (1.68: the plan's settings are saved per "
                                   'character); default: the one seen last')
    sub = ap.add_subparsers(dest='cmd', required=True)
    sub.add_parser('summary')
    p = sub.add_parser('item')
    p.add_argument('query')
    p.add_argument('--rows', type=int, default=24)
    p.add_argument('--history', action='store_true', help='include Auctionator daily history')
    p = sub.add_parser('price')
    p.add_argument('query')
    p.add_argument('--hours', type=float, default=8)
    p.add_argument('--conf', type=float, default=0.9)
    p.add_argument('--qty', type=int, default=1)
    p.add_argument('--cost', help='your cost per unit, e.g. 2s40c')
    p.add_argument('--rate', type=float, help='assume this many sold per day (when the data has no rate yet)')
    p.add_argument('--mode', choices=['all', 'fraction'], default='all',
                   help='all: P(every unit sold) >= conf; fraction: expected share sold >= conf')
    p = sub.add_parser('movers')
    p.add_argument('--top', type=int, default=15)
    p = sub.add_parser('sales')
    p.add_argument('--rows', type=int, default=30)
    p.add_argument('--days', type=int, default=14)
    p = sub.add_parser('craft')
    p.add_argument('--prof', help='e.g. Leatherworking')
    p.add_argument('--all', action='store_true', help='include recipes you have not learned')
    p.add_argument('--top', type=int, default=25)
    p = sub.add_parser('flips', help='the Flip rule (FRV-135, FRV-279, FRV-310, FRV-311, FRV-336, FRV-356) measured '
                                     'again on the days saved: rows, backtest (the strict count on the hours the '
                                     'records cover, FRV-355, beside it the count by the clock as the lower bound and '
                                     'the share of hours without records), the Dip by its depth, the commodity Dips by '
                                     'depth and slide (FRV-855), constants, the Dip\'s guards, a thin market\'s Buy-out')
    p.add_argument('--sv', default=argparse.SUPPRESS, help='as before the command')
    p.add_argument('--top', type=int, default=30, help='rows of the newest full ladder')
    p.add_argument('--no-sweeps', dest='no_sweeps', action='store_true',
                   help='leave out the constants, the guards and the thin market\'s variants (the slow part)')
    p.add_argument('--older', action='extend', nargs='+', metavar='PATH',
                   help='older copies of ForeverFreeMarket.lua: their deep records and their last full ladder (repeatable, '
                        'several paths each; a ladder in several copies counts once)')
    p.add_argument('--feed', help="ForeverFreeMarket_DataFeed's Feed.lua: its list of random suffix items (default: the feed "
                                  'AddOn next to --addon)')
    p.add_argument('--feed-dump', dest='feed_dump', metavar='PATH',
                   help="a dump of the feed server's snapshot records (FRV-247, the last 30 days; the command is in "
                        'services/forever-market-feed/README.md): fills the hours no saved record covers')
    p = sub.add_parser('room')
    p.add_argument('items', nargs='*', help='items to show (default: every item you listed in the window)')
    p.add_argument('--days', type=int, default=7, help='window for your sales and listings')
    p.add_argument('--share', type=float, help='share of C/24h in %% (default: your setting, else 25)')
    p = sub.add_parser('waits', help="the price dips behind Picks' Craft and wait (FRV-127): the wait table's cells "
                                     'and the materials threshold measured again')
    p.add_argument('--resamples', type=int, default=300, help='resamples of the items for the ranges')
    p.add_argument('--older', action='append', metavar='PATH',
                   help='an older copy of ForeverFreeMarket.lua: its deep records and daily lows (repeatable)')
    p = sub.add_parser('listings', help='your listings, the Picks batch backtested in gold, its constants, your batches '
                                        "by the load, by their length (2h, 8h) and by the price against usual next to Picks' share "
                                        '(FRV-445, FRV-829), the plan log')
    p.add_argument('--rows', type=int, default=40, help='items in the outcome table')
    p.add_argument('--resamples', type=int, default=1000, help='resamples of the items for the ranges')
    p.add_argument('--plans', type=int, default=5, help='the last N plans of the plan log, pick by pick')
    p.add_argument('--older', action='append', metavar='PATH',
                   help='an older copy of ForeverFreeMarket.lua whose deep records reach further back (repeatable)')
    older_help = ('older copies of ForeverFreeMarket.lua: their deep records and daily rollups, merged with the file\'s '
                  '(repeatable, several paths each; the same copy is read once)')
    p = sub.add_parser('holds', help='holds longer than 24h (FRV-285, FRV-314): dip and trend holds by the strict '
                                     'count, stock you hold, materials for your crafts, and the gate of the Invest tab')
    p.add_argument('--older', action='extend', nargs='+', metavar='PATH', help=older_help)
    p.add_argument('--feed', help="ForeverFreeMarket_DataFeed's Feed.lua: its list of random suffix items (default: the feed "
                                  'AddOn next to --addon)')
    p.add_argument('--draws', type=int, default=HOLD_DRAWS, help='bootstrap draws of the items (default %d)'
                                                                   % HOLD_DRAWS)
    p = sub.add_parser('levels', help="the market's level mix by day (FRV-316): the buyers' gold, units and a price "
                                      'index per level bracket')
    p.add_argument('--items', action='extend', nargs='+', metavar='CSV', required=True,
                   help="the client's item tables from wago.tools (product wowf): ItemSparse.csv (ID, RequiredLevel, "
                        'ItemLevel) and Item.csv (ID, ClassID)')
    p.add_argument('--older', action='extend', nargs='+', metavar='PATH', help=older_help)
    p.add_argument('--feed', help="ForeverFreeMarket_DataFeed's Feed.lua: its list of random suffix items (default: the feed "
                                  'AddOn next to --addon)')
    p = sub.add_parser('weeks', help="a recipe's weighted week (FM.WEEK) against today's price, how a crafted item's "
                                     'price comes back after a fall, and your pace on crafted gear (FRV-724, FRV-753)')
    p.add_argument('--weights', type=float, nargs=2, metavar=('RECENT', 'OLDER'),
                   help="the weights of the last 3 days and of the 4 before (default: FM.WEEK's, 100 50)")
    p.add_argument('--share', type=float, help="the share of the weighted days in profit (default: FM.WEEK's, 0.8)")
    p.add_argument('--min-profit', dest='min_profit', metavar='MONEY', help='the least profit of a piece (default 50s)')
    p.add_argument('--listed', action='store_true',
                   help='the week by its listings alone, as until 1.270 (default: by what buyers paid, FRV-1291)')
    p.add_argument('--rows', type=int, default=30, help='items in the pace table')
    p.add_argument('--older', action='extend', nargs='+', metavar='PATH', help=older_help)
    p = sub.add_parser('rises', help="a craft's price over its usual one (FRV-776, FRV-785): how long a rise lasts, "
                                     'what units listed into it brought by their list price, the rule of FM.WEEK '
                                     'against the cap at 125%%, and how well the usual price fits the next 3 days')
    p.add_argument('files', nargs='*', metavar='PATH',
                   help='ForeverFreeMarket.lua (default: --sv, else the one found), then older copies of it')
    p.add_argument('--older', action='extend', nargs='+', metavar='PATH', help=older_help)
    p = sub.add_parser('confidence', help='the Confidence (FRV-1020) measured again on your closed listings (FRV-1026): said '
                                          'against sold by length, over time and by each term, the order of picks, the '
                                          'listings answered within minutes, and what is off')
    p.add_argument('files', nargs='*', metavar='PATH',
                   help='ForeverFreeMarket.lua (default: --sv, else the one found), then older copies of it')
    p.add_argument('--older', action='extend', nargs='+', metavar='PATH', help=older_help)
    args = ap.parse_args(argv)
    if getattr(args, 'files', None):
        # the first file is the one to read unless --sv names it
        files = list(args.files)
        args.sv = args.sv or files.pop(0)
        args.older = files + (args.older or [])

    addon, sv = find_paths(args)
    args.addon, args.sv = addon, sv
    market = Market(sv, args.realm, args.char)
    {'summary': cmd_summary, 'item': cmd_item, 'price': cmd_price, 'movers': cmd_movers, 'sales': cmd_sales,
     'craft': cmd_craft, 'flips': cmd_flips, 'room': cmd_room, 'listings': cmd_listings,
     'waits': cmd_waits, 'holds': cmd_holds, 'levels': cmd_levels, 'weeks': cmd_weeks,
     'rises': cmd_rises, 'confidence': cmd_confidence}[args.cmd](market, args)


if __name__ == '__main__':
    main()
