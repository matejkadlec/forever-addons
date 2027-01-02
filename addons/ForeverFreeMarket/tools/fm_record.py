#!/usr/bin/env python3
"""Prints a record of the last minutes at the Auction House (FRV-1042) from ForeverFreeMarket's saved data as a timeline: one
line per call, event, click, text and wait, with the time of day and the seconds since login, in the trace format of the tests'
Auction House (tests/lib/test_ah.lua). A record is made by /ffm record, the red dot on Buying, Selling and Cancelling, or by
itself when a click got no answer; the line format is in REFERENCE.md (Data format, records).

  python3 addons/ForeverFreeMarket/tools/fm_record.py <ForeverFreeMarket.lua>        the newest record
  python3 addons/ForeverFreeMarket/tools/fm_record.py <ForeverFreeMarket.lua> 3      record 3
  python3 addons/ForeverFreeMarket/tools/fm_record.py <ForeverFreeMarket.lua> --list all records

Reads the file it is given and writes nothing. The times of day are this computer's. Standard library only.
"""
import argparse
import datetime
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from fm_analyze import as_list, load_saved_variables  # noqa: E402

THROTTLE = {
    's': 'the message is sent',
    'q': 'the message is queued: the throttle is busy',
    'd': 'a message is DROPPED',
    'r': 'a response came',
    'y': 'the throttle is ready',
}
TABS = {'buy': 'Buying', 'sell': 'Selling', 'auctions': 'Cancelling'}
HOW = {'LeftButton': 'LMB', 'RightButton': 'RMB', 'MiddleButton': 'MMB', 'BUTTON1': 'LMB', 'BUTTON2': 'RMB',
       'key': 'the action key', 'enter': 'Enter'}
WAITS = {
    'begin': 'the wait begins',
    'noanswer': 'NO ANSWER came in time',
    'nottaken': 'NO ANSWER: the client did not take the call',
    'dropped': 'NO ANSWER: a message was dropped',
    'noquote': 'NO ANSWER: no price came',
    'still': 'NO ANSWER: still in the bags',
    'unknown': 'not asked: the client does not know the auction',
}
REST = {'open': 'the Auction House opens', 'closed': 'the Auction House closes'}


def records_of(path):
    """Every record of the file, oldest first: the saved table with realm and auto (saved by itself) added."""
    realms = (load_saved_variables(path).get('ForeverMarketDB') or {}).get('realms') or {}
    found = []
    for realm, data in realms.items():
        records = data.get('records') if isinstance(data, dict) else None
        if not isinstance(records, dict):
            continue
        for name in ('mine', 'auto'):
            for record in as_list(records.get(name)):
                if isinstance(record, dict) and isinstance(record.get('lines'), str):
                    found.append(dict(record, realm=realm, auto=name == 'auto'))
    return sorted(found, key=lambda r: (r.get('t') or 0, r.get('n') or 0))


def utf8(text):
    """The reader keeps the file's bytes as latin-1: the letters they are"""
    return text.encode('latin-1', 'replace').decode('utf-8', 'replace')


def thing(item, auction):
    return (', item ' + item if item else '') + (', auction ' + auction if auction else '')


def describe(kind, rest):
    """A line's text from its kind and the rest of its fields."""
    fields = rest.split(',')
    if kind == 'c':
        return 'call %s(%s)' % (fields[0], ', '.join(f or 'nil' for f in fields[1:]))
    if kind == 'e':
        if fields[0] in THROTTLE:
            return '  throttle: ' + THROTTLE[fields[0]]
        return '  event %s(%s)' % (fields[0], ', '.join(f or 'nil' for f in fields[1:]))
    if kind == 'k':
        tab, how, on, item, auction, ready, known, label = rest.split(',', 7)
        return 'CLICK %s on %s: %s%s%s%s' % (
            label or '?', TABS.get(tab, tab), HOW.get(how, how) + ('' if on == '1' else ', DISABLED'), thing(item, auction),
            {'1': ', throttle ready', '0': ', throttle busy'}.get(ready, ''),
            {'1': ', the client knows the auction', '0': ', the client does NOT know the auction'}.get(known, ''))
    if kind == 's':
        where, text = rest.split(',', 1)
        if where == 'chat':
            return '  chat: ' + text
        tab, _, part = where.partition('.')
        return '  %s %s: %s' % (TABS.get(tab, tab), {'': 'says', 'scan': "scan button"}.get(part, part), text or '(nothing)')
    if kind == 'w':
        what, how = fields[0], fields[1]
        item, auction, detail = (fields[2:] + ['', '', ''])[:3]
        return '  %s: %s%s%s' % (what, WAITS.get(how, how), thing(item, auction), ', error ' + detail if detail else '')
    if kind == 'o':
        name, value = fields[0], fields[1] if len(fields) > 1 else ''
        if name in ('show', 'hide'):
            return '%s %s' % (TABS.get(value, value), 'shows' if name == 'show' else 'hides')
        return {'gold': 'gold: %s copper' % value, 'bags': 'bags changed: %s free slots' % value,
                'combat': 'combat ' + ('begins' if value == '1' else 'ends')}.get(name) or REST.get(name) or rest
    return '%s,%s' % (kind, rest)


def timeline(record):
    """The record's lines as printed."""
    out = []
    saved, up = record.get('t') or 0, record.get('up') or 0
    for line in utf8(record['lines']).split('\n'):
        try:
            seconds, kind, rest = line.split(',', 2)
            at, text = float(seconds), describe(kind, rest)
        except (ValueError, IndexError):
            out.append('(a line that cannot be read: %s)' % line)
            continue
        clock = datetime.datetime.fromtimestamp(saved - (up - at))
        out.append('%s.%02d %9.2f  %s' % (clock.strftime('%H:%M:%S'), clock.microsecond // 10000, at, text))
    return out


def headline(record):
    when = datetime.datetime.fromtimestamp(record.get('t') or 0).strftime('%Y-%m-%d %H:%M:%S')
    return 'Record %s  %s  %s  version %s  %s lines  %s%s' % (
        record.get('n'), when, utf8('%s, %s' % (record.get('who') or '?', record['realm'])), record.get('v') or '?',
        record['lines'].count('\n') + 1, 'saved by itself' if record['auto'] else 'saved by hand',
        '  "%s"' % utf8(str(record['note'])) if record.get('note') else '')


def main(argv):
    parser = argparse.ArgumentParser(description='Prints a record of the last minutes at the Auction House.')
    parser.add_argument('file', help="ForeverFreeMarket's saved variables file")
    parser.add_argument('number', nargs='?', type=int, help='the record the chat named (the newest without it)')
    parser.add_argument('--list', action='store_true', help='list the records')
    args = parser.parse_args(argv)
    records = records_of(args.file)
    if not records:
        print('No records in this file. In the game: /ffm record at the Auction House, then /reload.')
        return 1
    if args.list:
        for record in records:
            print(headline(record))
        return 0
    wanted = [r for r in records if r.get('n') == args.number] if args.number is not None else records[-1:]
    if not wanted:
        print('No record %d in this file. It has: %s' % (args.number, ', '.join(str(r.get('n')) for r in records)))
        return 1
    for record in wanted:  # (each realm and faction counts its own numbers)
        print(headline(record))
        print('\n'.join(timeline(record)))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
