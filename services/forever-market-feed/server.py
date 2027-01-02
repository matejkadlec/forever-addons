#!/usr/bin/env python3
"""ForeverFreeMarket feed server: the Battle.net auction house snapshots collected around the clock into PostgreSQL,
a small read API the PC downloads them from (feed.py in pull mode, FEED_SERVER_URL), and the Market Data pack of
every auction house (FRV-815, FRV-816).

  python server.py collect   every FEED_INTERVAL seconds and house: new snapshot -> ForeverFreeMarket records -> database
  python server.py serve     read API on FEED_PORT for the PC, behind the project's Cloudflare Tunnel
  python server.py once      one pass over all houses (manual run, tests)
  python server.py migrate   create the tables

The snapshot logic is feed.py's (fetch_snapshot, process_snapshot, build_records): the records are the same
as on the PC. Settings come from the environment:
  DATABASE_URL                                 postgresql://user:password@db:5432/feed (or the PG* variables)
  BLIZZARD_CLIENT_ID, BLIZZARD_CLIENT_SECRET   collect
  FEED_API_TOKEN                               serve: the bearer token the PC sends (long random string)
  FEED_PACKS_TOKEN                             serve, optional: a second token that reads the packs and nothing else
  FEED_REGION (eu), FEED_RULESET (1 = PvP), FEED_HOUSE (110), FEED_FACTION (Alliance),
  FEED_BUCKET (realm bucket "Realm-Faction" that imports it, e.g. "CAMWOW EU4 Realm 2 PvP-Alliance")
  FEED_RECORD_HOURS (4), FEED_INTERVAL (1800 s), FEED_KEEP_DAYS (30, the most Blizzard's API terms allow:
  snapshots of that house kept), FEED_PORT (8080)
  FEED_REGIONS (us,eu,kr,tw)                   whose other auction houses are collected too; "none" = only FEED_HOUSE
  FEED_SKIP_HOUSES                             houses left out, "<region>-<house>" with commas, e.g. "eu-116,kr-117"
  FEED_PACK_DAYS (7, at most 30)               full days in a Market Data pack; the other houses are kept 2 days longer
  FEED_PACK_HOURS (3)                          a house's pack is built again with its first new snapshot after this
The collector owns the tables (migrate); the API only reads, so it can use a read-only role
(deploy/readonly-role.sql) and never sees the Battle.net secret.
"""
import gzip
import hmac
import json
import logging
import os
import re
import signal
import sys
import threading
import time
import traceback
import urllib.parse
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import psycopg

import feed

log = logging.getLogger("server")

SCHEMA = """
create table if not exists feed_snapshot (
    house      integer     not null,
    t          bigint      not null,          -- snapshot time (unix seconds, Last-Modified of the API)
    gap        integer     not null,          -- minutes since the previous snapshot (0 = no diff)
    auctions   integer     not null,
    items      integer     not null,
    sold       bigint      not null,
    recs       text        not null,          -- "itemKey|deep record;..." (ForeverFreeMarket's record format)
    created_at timestamptz not null default now(),
    primary key (house, t)
);
create table if not exists feed_state (
    house      integer     primary key,
    state      bytea       not null,          -- gzip JSON: previous snapshot, pending stats, signatures, variants
    t          bigint      not null,          -- newest snapshot time
    meta       jsonb       not null,          -- the house as the AddOn gets it (region, ruleset, name, faction, bucket)
    updated_at timestamptz not null default now()
);
"""

# The other auction houses and the packs (FRV-815, FRV-816) live in a database of their own on the same server. The
# backups, the pre-deployment dumps and the dump for the analysis read the database `feed` alone, so they stay as
# small as they are (a week of these snapshots is collected again in a week), and a rolled back release, which knows
# one house, never meets the rows of another. House IDs repeat in every region, so the key starts with the region.
HOUSES_DB = "houses"
HOUSES_SCHEMA = """
create table if not exists house_snapshot (
    region     text        not null,
    house      integer     not null,
    t          bigint      not null,
    gap        integer     not null,
    auctions   integer     not null,
    items      integer     not null,
    sold       bigint      not null,
    recs       bytea       not null,          -- gzip of feed_snapshot's recs
    primary key (region, house, t)
);
create table if not exists house_state (
    region     text        not null,
    house      integer     not null,
    state      bytea       not null,          -- as feed_state
    t          bigint      not null,
    meta       jsonb       not null,
    updated_at timestamptz not null default now(),
    primary key (region, house)
);
create table if not exists house_pack (
    region     text        not null,
    house      integer     not null,
    t          bigint      not null,          -- newest snapshot in the pack
    generated  bigint      not null,
    items      integer     not null,
    pack       text        not null,          -- feed.build_pack
    primary key (region, house)
);
do $$ begin
    if exists (select from pg_roles where rolname = 'feed_api') then
        grant usage on schema public to feed_api;
        grant select on house_snapshot, house_state, house_pack to feed_api;
    end if;
end $$;
"""


def env(name, default=None):
    value = os.environ.get(name)
    return value if value not in (None, "") else default


def connect(**options):
    return psycopg.connect(env("DATABASE_URL", ""), **{"autocommit": False, **options})


MIGRATE_LOCK = 0x46454544  # "FEED": two processes creating the tables at once would collide


def migrate():
    with connect() as conn:
        conn.execute("select pg_advisory_xact_lock(%s)", (MIGRATE_LOCK,))
        conn.execute(SCHEMA)
        conn.commit()


def migrate_houses():
    with connect(autocommit=True) as conn:  # CREATE DATABASE runs in no transaction
        conn.execute("select pg_advisory_lock(%s)", (MIGRATE_LOCK,))
        if not conn.execute("select 1 from pg_database where datname = %s", (HOUSES_DB,)).fetchone():
            conn.execute(f"create database {HOUSES_DB}")
    with connect(dbname=HOUSES_DB) as conn:
        conn.execute("select pg_advisory_xact_lock(%s)", (MIGRATE_LOCK,))
        conn.execute(HOUSES_SCHEMA)
        conn.commit()


def house_config():
    region = env("FEED_REGION", "eu")
    ruleset = int(env("FEED_RULESET", "1"))
    house = int(env("FEED_HOUSE", "110"))
    return {"region": region, "ruleset": ruleset, "house": house, "name": f"Auction House {house}",
            "faction": env("FEED_FACTION", "Alliance"), "bucket": env("FEED_BUCKET", ""),
            "href": f"/data/wow/ruleset/{ruleset}/auctions/{house}"}


def house_name(api, house):
    """The house's name from the API's index (shown in the AddOn's data only)"""
    try:
        index, _ = api.get(f"/data/wow/ruleset/{house['ruleset']}/auctions/")
        for entry in index.get("auctions") or []:
            if entry.get("id") == house["house"]:
                return feed.name_of(entry) or house["name"]
    except Exception:  # noqa: BLE001 - only cosmetic
        log.warning("could not read the auction house index", exc_info=True)
    return house["name"]


# ---------------------------------------------------------------- the auction houses

REGIONS = ("us", "eu", "kr", "tw")  # the hosts of the Battle.net API; its rulesets and houses are read from it
SKIP_RE = re.compile(r"^([a-z]{2})-([0-9]+)$")


def key_of(house):
    return house["region"], house["house"]


def label(house):
    return "%s-%s" % key_of(house)


def faction_of(name):
    """From the house's name; the Blackwater Auction House is everyone's"""
    return next((faction for faction in ("Alliance", "Horde") if faction.lower() in name.lower()), "Neutral")


def discover_houses(api, known):
    """{house ID: house} of one region as the API lists it now. Every ruleset lists the region's same houses (measured:
    README.md, Server), so a house is collected once, through the lowest ruleset, and names them all. A ruleset that
    does not answer leaves the houses known from before in place; without the ruleset index this raises."""
    index, _ = api.get("/data/wow/ruleset/index")
    found, complete = {}, True
    for ruleset in sorted(int(entry["id"]) for entry in index.get("rulesets") or []):
        try:
            answer, _ = api.get(f"/data/wow/ruleset/{ruleset}/auctions/")
            entries = [(int(entry["id"]), feed.name_of(entry)) for entry in answer.get("auctions") or []]
        except Exception as err:  # noqa: BLE001 - one ruleset must not hide the others
            log.warning("%s: no auction house list of ruleset %s (%s)", api.region, ruleset, err)
            complete = False
            continue
        for house, name in entries:
            if house not in found:
                name = name or f"Auction House {house}"
                found[house] = {"region": api.region, "ruleset": ruleset, "house": house, "name": name,
                                "faction": faction_of(name), "bucket": "", "rulesets": [],
                                "href": f"/data/wow/ruleset/{ruleset}/auctions/{house}"}
            found[house]["rulesets"].append(ruleset)
    if not found:
        raise ValueError("the API lists no auction house")
    return found if complete else {**known, **found}


def regions_config():
    names = [name.strip().lower() for name in env("FEED_REGIONS", ",".join(REGIONS)).split(",") if name.strip()]
    for name in names:
        if name not in REGIONS and name != "none":
            log.error("FEED_REGIONS: unknown region %r left out", name)
    return [name for name in REGIONS if name in names]


def skipped_config():
    skipped = set()
    for word in (env("FEED_SKIP_HOUSES") or "").replace(" ", "").split(","):
        match = SKIP_RE.match(word)
        if match:
            skipped.add((match.group(1), int(match.group(2))))
        elif word:
            log.error("FEED_SKIP_HOUSES: %r is no <region>-<house>", word)
    return skipped


# ---------------------------------------------------------------- where a house's snapshots are kept

class OwnStore:
    """The configured house: the tables /v1/feed, the dump for the analysis and the backups read"""

    options = {}

    def lock_key(self, house):
        return house["house"], None

    @contextmanager
    def open(self, house):
        """A connection holding the house's session lock, None while another collector has it"""
        first, second = self.lock_key(house)
        keys, places = ((first,), "%s") if second is None else ((first, second), "%s::int, %s::int")
        with connect(autocommit=True, **self.options) as conn:
            if not conn.execute(f"select pg_try_advisory_lock({places})", keys).fetchone()[0]:
                yield None
                return
            try:
                yield conn
            finally:
                conn.execute(f"select pg_advisory_unlock({places})", keys)

    def load(self, conn, house):
        row = conn.execute("select state from feed_state where house = %s", (house["house"],)).fetchone()
        return json.loads(gzip.decompress(row[0])) if row else {}

    def save(self, conn, house, snapshot, state, keep_days):
        """One transaction: the snapshot (None when it was skipped), what is past keep_days, the state"""
        meta = {k: house[k] for k in ("region", "ruleset", "house", "name", "faction", "bucket")}
        with conn.transaction():
            if snapshot is not None:
                conn.execute("insert into feed_snapshot (house, t, gap, auctions, items, sold, recs) "
                             "values (%s, %s, %s, %s, %s, %s, %s) on conflict (house, t) do nothing",
                             (house["house"], snapshot["t"], snapshot["gap"], snapshot["n"], snapshot["items"],
                              snapshot["sold"], snapshot["recs"]))
                conn.execute("delete from feed_snapshot where house = %s and t < %s",
                             (house["house"], snapshot["t"] - int(keep_days * 86400)))
            conn.execute("insert into feed_state (house, state, t, meta) values (%s, %s, %s, %s) "
                         "on conflict (house) do update set state = excluded.state, t = excluded.t, "
                         "meta = excluded.meta, updated_at = now()",
                         (house["house"], gzip.compress(json.dumps(state).encode()), state["prev"]["t"],
                          json.dumps(meta)))

    def heads(self, conn, house, since):
        """(t, auctions) of the stored snapshots, oldest first"""
        return conn.execute("select t, auctions from feed_snapshot where house = %s and t >= %s order by t",
                            (house["house"], since)).fetchall()

    def records(self, conn, house, since):
        """(t, records) in the same order, read a few at a time: a week of a big house is 60 MB of text"""
        with conn.transaction(), conn.cursor(name="records") as cursor:
            cursor.itersize = 8
            cursor.execute("select t, recs from feed_snapshot where house = %s and t >= %s order by t",
                           (house["house"], since))
            yield from cursor


class HouseStore(OwnStore):
    """Every other house: the database of its own (HOUSES_DB)"""

    options = {"dbname": HOUSES_DB}

    def lock_key(self, house):
        return int.from_bytes(house["region"].encode()[:3], "big"), house["house"]

    def load(self, conn, house):
        row = conn.execute("select state from house_state where region = %s and house = %s", key_of(house)).fetchone()
        return json.loads(gzip.decompress(row[0])) if row else {}

    def save(self, conn, house, snapshot, state, keep_days):
        meta = {k: house[k] for k in ("ruleset", "rulesets", "name", "faction")}
        with conn.transaction():
            if snapshot is not None:
                conn.execute("insert into house_snapshot (region, house, t, gap, auctions, items, sold, recs) "
                             "values (%s, %s, %s, %s, %s, %s, %s, %s) on conflict (region, house, t) do nothing",
                             (*key_of(house), snapshot["t"], snapshot["gap"], snapshot["n"], snapshot["items"],
                              snapshot["sold"], gzip.compress(snapshot["recs"].encode(), 6)))
            conn.execute("insert into house_state (region, house, state, t, meta) values (%s, %s, %s, %s, %s) "
                         "on conflict (region, house) do update set state = excluded.state, t = excluded.t, "
                         "meta = excluded.meta, updated_at = now()",
                         (*key_of(house), gzip.compress(json.dumps(state).encode(), 6), state["prev"]["t"],
                          json.dumps(meta)))

    def heads(self, conn, house, since):
        return conn.execute("select t, auctions from house_snapshot where region = %s and house = %s and t >= %s "
                            "order by t", (*key_of(house), since)).fetchall()

    def records(self, conn, house, since):
        with conn.transaction(), conn.cursor(name="records") as cursor:
            cursor.itersize = 8
            cursor.execute("select t, recs from house_snapshot where region = %s and house = %s and t >= %s "
                           "order by t", (*key_of(house), since))
            for t, recs in cursor:
                yield t, gzip.decompress(recs).decode()

    @staticmethod
    def forget(before):
        """Data past its days goes for every house, also for one the API no longer lists"""
        with connect(dbname=HOUSES_DB) as conn:
            for table in ("house_snapshot", "house_state", "house_pack"):
                conn.execute(f"delete from {table} where t < %s", (before,))
            conn.commit()

    @staticmethod
    def packs_made():
        with connect(dbname=HOUSES_DB) as conn:
            return {(region, house): generated for region, house, generated in
                    conn.execute("select region, house, generated from house_pack").fetchall()}

    @staticmethod
    def save_pack(house, t, generated, items, pack):
        with connect(dbname=HOUSES_DB) as conn:
            conn.execute("insert into house_pack (region, house, t, generated, items, pack) "
                         "values (%s, %s, %s, %s, %s, %s) on conflict (region, house) do update set t = excluded.t, "
                         "generated = excluded.generated, items = excluded.items, pack = excluded.pack",
                         (*key_of(house), t, generated, items, pack))
            conn.commit()


# ---------------------------------------------------------------- collect

def collect_once(api, house, store, record_hours, keep_days):
    """One house, once: 'new', 'unchanged', 'skipped', 'empty' or 'busy'. A session advisory lock keeps two collectors
    apart; the Battle.net download happens outside any transaction, the writes are one transaction."""
    with store.open(house) as conn:
        if conn is None:
            log.info("%s: another collector is running", label(house))
            return "busy"
        state = store.load(conn, house)
        try:
            snap = feed.fetch_snapshot(api, house, state)
        except feed.NotModified:
            log.info("%s: no new snapshot", label(house))
            return "unchanged"
        if not snap[0] and not snap[1] and not state.get("prev"):
            return "empty"  # the API lists houses nobody has used yet
        snapshot = feed.process_snapshot(state, *snap, record_hours)
        if not state.get("prev"):
            return "skipped"  # nothing usable yet: no state row, the API keeps saying "no snapshot"
        store.save(conn, house, snapshot, state, keep_days)
        return "new" if snapshot is not None else "skipped"


def make_pack(house, store, days, now):
    """Build, check and store one house's pack; ValueError when there is nothing to build from, it is over its budget
    or fails the format's check. The pack from before stays in place then"""
    since = int(now) - (days + 2) * 86400
    with store.open(house) as conn:
        if conn is None:
            return
        heads = store.heads(conn, house, since)
        pack, info = feed.build_pack(house, heads, store.records(conn, house, since), days, now)
    head = feed.check_pack(pack, now)["head"]
    HouseStore.save_pack(house, head["t"], head["generated"], head["items"], pack)
    log.info("%s: pack of %d items, %d bytes, %d full days (%d records and %d snapshots left out)", label(house),
             info["items"], len(pack), info["days"], info["bad_records"], info["snapshots_left_out"])


class Collector:
    """Every house with the time it is asked next. The configured house keeps its interval whatever the others do; they
    are spread over it, and one that fails is asked again in 5 minutes while the rest go on"""

    def __init__(self, own, apis, settings):
        self.own, self.apis, self.settings = own, apis, settings
        self.houses = {key_of(own): own}
        self.known = {region: {} for region in settings["regions"]}
        self.due = {key_of(own): 0.0}
        self.refresh_due = 0.0
        self.packs = None  # {key: when its pack was made}, None until the houses' database is there

    def refresh(self, now):
        """What the API lists now: a new house is picked up, one that is gone is no longer asked"""
        self.refresh_due = now + self.settings["interval"]
        if not self.known:
            return
        try:
            if self.packs is None:
                migrate_houses()
                self.packs = HouseStore.packs_made()
            HouseStore.forget(int(time.time() - self.settings["houses_keep_days"] * 86400))
        except Exception:  # noqa: BLE001 - the configured house needs none of this
            log.exception("the houses' database is not ready, trying again in 5 minutes")
            self.refresh_due = now + min(300, self.settings["interval"])
            return
        for region in self.known:
            try:
                self.known[region] = discover_houses(self.apis[region], self.known[region])
            except Exception as err:  # noqa: BLE001 - this region keeps the houses known from before
                log.warning("%s: no list of auction houses (%s)", region, err)
        listed = {(region, house): entry for region, houses in self.known.items() for house, entry in houses.items()
                  if (region, house) not in self.settings["skip"]}
        own = listed.pop(key_of(self.own), None)
        if own:
            self.own["rulesets"] = own["rulesets"]
        fresh = [key for key in listed if key not in self.houses]
        self.houses = {key_of(self.own): self.own, **listed}
        self.due = {key: due for key, due in self.due.items() if key in self.houses}
        for i, key in enumerate(fresh):
            self.due[key] = now + self.settings["interval"] * i / len(fresh)
        if fresh:
            log.info("%d auction houses listed besides %s (%d new)", len(listed), label(self.own), len(fresh))

    def run(self, key):
        """One house; False when it failed. Nothing it does reaches the next one"""
        house, settings = self.houses[key], self.settings
        own = key == key_of(self.own)
        store = OwnStore() if own else HouseStore()
        try:
            outcome = collect_once(self.apis[key[0]], house, store, settings["record_hours"],
                                   settings["keep_days"] if own else settings["houses_keep_days"])
        except Exception:  # noqa: BLE001 - keep collecting: API hiccups (429/5xx) or the database restarting
            log.exception("%s: collecting failed, trying again in 5 minutes", label(house))
            return False
        if outcome == "skipped":
            log.warning("%s: this snapshot was skipped, waiting for the next", label(house))
        if outcome == "new" and self.packs is not None:
            now = time.time()
            if now - self.packs.get(key, 0) >= settings["pack_hours"] * 3600:
                try:
                    make_pack(house, store, settings["pack_days"], now)
                    self.packs[key] = now
                except Exception as err:  # noqa: BLE001 - the snapshot is stored, the pack waits for the next one
                    log.error("%s: no new pack: %s", label(house), err)
        return True

    def one_pass(self):
        """Every house once, without waiting: {key: succeeded}"""
        done = {key_of(self.own): self.run(key_of(self.own))}
        self.refresh(time.monotonic())
        for key in list(self.houses):
            if key not in done:
                done[key] = self.run(key)
        return done

    def loop(self, stop):
        interval = self.settings["interval"]
        while not stop.is_set():
            key = min(self.due, key=lambda k: (self.due[k], k != key_of(self.own)))
            due, refresh = self.due[key], self.known and self.refresh_due < self.due[key]
            wait = (self.refresh_due if refresh else due) - time.monotonic()
            if wait > 0 and stop.wait(wait):
                return
            if refresh:
                self.refresh(time.monotonic())
                continue
            ok = self.run(key)
            self.due[key] = time.monotonic() + (interval if ok else min(300, interval))


def collector_settings():
    """What the collector reads from the environment"""
    pack_days = max(1, min(feed.PACK_MAX_DAYS, int(env("FEED_PACK_DAYS", str(feed.PACK_DAYS)))))
    return {"record_hours": feed.record_hours_of(os.environ), "interval": int(env("FEED_INTERVAL", "1800")),
            "keep_days": float(env("FEED_KEEP_DAYS", str(feed.PACK_MAX_DAYS))), "regions": regions_config(),
            "skip": skipped_config(), "pack_days": pack_days, "pack_hours": float(env("FEED_PACK_HOURS", "3")),
            # a pack reads its full days, today's part and a few hours before; never over the terms' 30 days
            "houses_keep_days": min(feed.PACK_MAX_DAYS, pack_days + 2)}


def collect(loop=True):
    house, settings = house_config(), collector_settings()
    feed.STATE_DIR = env("FEED_STATE_DIR", "/tmp/forever-market-feed")  # the API token cache
    os.makedirs(feed.STATE_DIR, exist_ok=True)
    apis = {region: feed.Api(region, env("BLIZZARD_CLIENT_ID", ""), env("BLIZZARD_CLIENT_SECRET", ""))
            for region in {house["region"], *settings["regions"]}}
    api = apis[house["region"]]
    if not (api.client_id and api.client_secret):
        log.error("BLIZZARD_CLIENT_ID / BLIZZARD_CLIENT_SECRET missing")
        return 1
    migrate()
    house["name"] = house_name(api, house)
    log.info("collecting %s (%s) every %d s, other houses of: %s", house["house"], house["name"],
             settings["interval"], ", ".join(settings["regions"]) or "none")
    collector = Collector(house, apis, settings)
    if not loop:
        collector.one_pass()
        return 0
    stop = threading.Event()
    signal.signal(signal.SIGTERM, lambda *_: stop.set())
    collector.loop(stop)
    return 0


# ---------------------------------------------------------------- serve

def feed_data(since, now):
    """What feed.py's pull mode writes into the AddOn: snapshots newer than `since` (at most 72 hours back), never
    newer than the state's snapshot (one repeatable-read transaction sees both as of the same moment)"""
    with connect() as conn:
        conn.isolation_level = psycopg.IsolationLevel.REPEATABLE_READ
        row = conn.execute("select house, state, meta, t from feed_state order by updated_at desc limit 1").fetchone()
        if not row:
            return None
        house_id, blob, meta, newest = row
        state = json.loads(gzip.decompress(blob))
        if not state.get("prev"):
            return None
        floor = max(int(since), int(now) - feed.DETAIL_SECONDS)
        rows = conn.execute("select t, gap, auctions, items, sold, recs from feed_snapshot "
                            "where house = %s and t > %s and t <= %s order by t", (house_id, floor, newest)).fetchall()
    return {"house": meta,
            "snapshots": [{"t": t, "gap": gap, "n": n, "items": items, "sold": sold, "recs": recs}
                          for t, gap, n, items, sold, recs in rows],
            "last": state["prev"], "variants": state.get("variants", [])}


def status_data():
    try:
        with connect() as conn:
            row = conn.execute("select t, meta, updated_at from feed_state order by updated_at desc limit 1").fetchone()
    except psycopg.errors.UndefinedTable:
        return {"latest": None}  # the collector has not created the tables yet
    if not row or not row[0]:
        return {"latest": None}
    return {"latest": row[0], "house": row[1], "checked": row[2].isoformat()}


def packs_data():
    """Every auction house the server collects besides the configured one, and every pack: what is there to fetch"""
    with connect(dbname=HOUSES_DB) as conn:
        rows = conn.execute("select region, house, s.t, s.meta, p.t, p.generated, p.items, octet_length(p.pack) "
                            "from house_state s full join house_pack p using (region, house) "
                            "order by region, house").fetchall()
    return {"packs": [{"region": region, "house": house, "latest": latest, "meta": meta,
                       "pack": {"t": t, "generated": generated, "items": items, "bytes": size} if t else None}
                      for region, house, latest, meta, t, generated, items, size in rows]}


def pack_data(region, house):
    with connect(dbname=HOUSES_DB) as conn:
        row = conn.execute("select t, generated, pack from house_pack where region = %s and house = %s",
                           (region, house)).fetchone()
    return {"region": region, "house": house, "t": row[0], "generated": row[1], "pack": row[2]} if row else None


_health = {"at": 0.0, "code": 503, "body": {"ok": False}}
_health_lock = threading.Lock()


def health():
    """Cached for 30 s: the unauthenticated endpoint must not let anyone hammer the database or the logs"""
    with _health_lock:
        if time.time() - _health["at"] > 30:
            try:
                latest = status_data().get("latest")
                age = time.time() - latest if latest else None
                # unhealthy when no snapshot arrived for 3 hours (Blizzard updates hourly)
                _health.update(code=200 if age is not None and age < 3 * 3600 else 503,
                               body={"ok": age is not None, "age": age})
            except Exception as err:  # noqa: BLE001 - one line, no traceback
                _health.update(code=503, body={"ok": False, "error": type(err).__name__})
                log.warning("health check: %s", type(err).__name__)
            _health["at"] = time.time()
        return _health["code"], dict(_health["body"])


FEED_SLOTS = threading.BoundedSemaphore(2)  # a 72 h download needs ~160 MB while it is built
TOKEN_MIN = 24  # characters
PACK_PATHS = ("/v1/packs", "/v1/pack")  # what FEED_PACKS_TOKEN opens (FRV-818: the workflow that releases the packs)


class Handler(BaseHTTPRequestHandler):
    server_version = "forever-market-feed"
    timeout = 30  # slow or stuck clients
    token = ""
    packs_token = ""

    def log_message(self, fmt, *args):  # one line per request into the container log: no query, no headers
        path = (getattr(self, "path", "") or "").split("?")[0][:80]
        log.info("%s %s %s", getattr(self, "command", "-"), path, args[1] if len(args) > 1 else "")

    def send_json(self, code, payload):
        body = json.dumps(payload, separators=(",", ":")).encode()
        gz = "gzip" in (self.headers.get("Accept-Encoding") or "")
        if gz:
            body = gzip.compress(body, 6)
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Cache-Control", "no-store")
        if gz:
            self.send_header("Content-Encoding", "gzip")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def authorized(self, path):
        header = self.headers.get("Authorization") or ""
        given = header[7:] if header.startswith("Bearer ") else ""
        tokens = (self.token, self.packs_token) if path in PACK_PATHS else (self.token,)
        return any([bool(token) and hmac.compare_digest(given.encode(), token.encode()) for token in tokens])

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        try:
            if url.path == "/healthz":
                self.send_json(*health())
                return
            if not self.authorized(url.path):
                self.send_json(401, {"error": "unauthorized"})
                return
            if url.path == "/v1/status":
                self.send_json(200, status_data())
            elif url.path == "/v1/feed":
                query = urllib.parse.parse_qs(url.query)
                since = int((query.get("since") or ["0"])[0] or 0)
                if not FEED_SLOTS.acquire(blocking=False):
                    self.send_json(503, {"error": "busy, try again later"})
                    return
                try:
                    data = feed_data(since, time.time())
                finally:
                    FEED_SLOTS.release()
                self.send_json(200 if data else 404, data or {"error": "no snapshot yet"})
            elif url.path == "/v1/packs":
                self.send_json(200, packs_data())
            elif url.path == "/v1/pack":
                query = urllib.parse.parse_qs(url.query)
                region, house = (query.get("region") or [""])[0], int((query.get("house") or [""])[0])
                if region not in REGIONS:
                    raise ValueError(region)
                data = pack_data(region, house)
                self.send_json(200 if data else 404, data or {"error": "no pack of this house"})
            else:
                self.send_json(404, {"error": "not found"})
        except ValueError:
            self.send_json(400, {"error": "bad request"})
        except psycopg.OperationalError as err:
            log.warning("database unavailable: %s", str(err).splitlines()[0][:120])
            self.send_json(503, {"error": "database unavailable"})
        except Exception:  # noqa: BLE001
            log.error("request failed: %s", traceback.format_exc(limit=3))
            self.send_json(500, {"error": "server error"})


def serve():
    token = env("FEED_API_TOKEN", "")
    if len(token) < TOKEN_MIN:
        log.error("FEED_API_TOKEN missing or shorter than %d characters", TOKEN_MIN)
        return 1
    Handler.token = token
    packs_token = env("FEED_PACKS_TOKEN", "")
    if packs_token and len(packs_token) < TOKEN_MIN:
        # the PC's feed does not stop for it: the packs just stay behind the first token
        log.error("FEED_PACKS_TOKEN is shorter than %d characters: it is not accepted", TOKEN_MIN)
        packs_token = ""
    Handler.packs_token = packs_token
    server = ThreadingHTTPServer(("0.0.0.0", int(env("FEED_PORT", "8080"))), Handler)
    signal.signal(signal.SIGTERM, lambda *_: threading.Thread(target=server.shutdown, daemon=True).start())
    log.info("serving on port %s", server.server_address[1])
    server.serve_forever()
    return 0


def main(argv):
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s", stream=sys.stdout)
    command = argv[1] if len(argv) > 1 else ""
    if command == "collect":
        return collect()
    if command == "once":
        return collect(loop=False)
    if command == "serve":
        return serve()
    if command == "migrate":
        migrate()
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
