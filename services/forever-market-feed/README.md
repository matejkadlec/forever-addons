# ForeverFreeMarket feed

Keeps ForeverFreeMarket's market data fresh while you are not standing at the Auction House: every 30 minutes a Windows
task asks the Battle.net Game Data API for the WoW: Forever auction house snapshot (Blizzard updates it about once an
hour), turns it into the same records an in-game deep scan writes and puts them into the load-on-demand AddOn
`ForeverFreeMarket_DataFeed`. ForeverFreeMarket imports them at login or `/reload`.

Two ways to run it:
- **Server mode** (server → DB → PC → AddOn): `server.py` collects the snapshots around the clock into PostgreSQL;
  the PC's task only downloads what the game has not imported yet (`FEED_SERVER_URL` in `.env.market-feed`), so
  nothing is missed while the PC sleeps
- **Local mode**: without `FEED_SERVER_URL` the PC's task asks the Battle.net API itself (only while the PC is on)

The server also collects every other WoW: Forever auction house and builds a [Market Data pack](#the-market-data-pack)
of each: a week of prices for a player who has just installed ForeverFreeMarket.

## How it works

1. `feed.py` asks the API whether the snapshot changed (`If-Modified-Since`); nothing to do most runs
2. A new snapshot (items and commodities of your auction house) becomes ForeverFreeMarket fingerprints
   (`?:count:buyout:band` per auction, sellers are unknown like in the game's own scan)
3. It is compared with the previous snapshot with a port of `scan/Diff.lua` and `FM.FinalizeSnapshot`: bought,
   reposted, new, sold at the lowest price, per item one record (the port compares "@" and "?" as one seller class
   like the game since FRV-72; the feed's snapshots have no "@", so its records do not change). With `FEED_RECORD_HOURS=0` the records are byte for
   byte what the game would write (tested against the AddOn's Lua code); by default (4) an item only gets a record
   when something happened or its market changed, else an unchanged record every 4 hours, so the game has far fewer
   lines to import
4. `Interface/AddOns/ForeverFreeMarket_DataFeed/Feed.lua` gets the records the game has not imported yet (up to 72 hours,
   `r.feedT` in ForeverFreeMarket's SavedVariables) and the newest market state: `last = { t, fp = { itemKey = "fingerprints" },
   gear = { itemKey = "<variant>=<min>:<n>:<band>;..." } }`. `gear` (FRV-201) holds the gear variants (random suffixes)
   of the newest snapshot in the format of an in-game deep scan's `r.last.gear`: per item of the items list (never a
   commodity) every variant listed, with the cheapest buyout, the auctions and the time left of the cheapest (base36);
   the variant is built from `item.context`, `item.bonus_lists` and `item.modifiers` exactly as `FM.GearVariant` reads
   an item link from its itemContext on (`context:numBonusIDs[:bonusID...]:numModifiers[:type:value...]`, a zero or a
   missing field empty, the API's order, trailing empty fields trimmed); an item whose only variant is "" has no entry.
   The feed does not know which items are gear (the AddOn reads only weapons and armor), so it keeps every item with a
   variant. It travels with the latest snapshot (`state["prev"]["gear"]`, the server's `/v1/feed` hands it out as
   `last.gear`), and `checked_feed` passes it only when every key is an item ID and every value matches
   `^[0-9a-z:=;]*$`. `FEED_VERSION` stays 1: the field is optional on both sides (an older `feed.py` drops it, an older
   server sends none, a snapshot from before has none). `tests/fixtures/gear_cases.txt` holds both sides to the same
   strings. The folder is not part of this
   repository, so `scripts/sync-addons.sh` never touches it. Its `.toc` (`FEED_TOC` in `feed.py`) lists it as
   "Forever Free Market [Data Feed]" in the AddOn list (FRV-2: titled like Core, under Core's row through
   `## Group: ForeverFreeMarket`; its `## Category: Jim's Forever AddOns` has no effect while it is nested there, and without
   Core the AddOn list shows it at the top level, outside any category; the folder was `ForeverMarket_Feed` and the title
   "Forever Marketplace [Data Feed]" until FRV-645). It depends on ForeverFreeMarket and stays load-on-demand: Core loads it
   by its folder name at login. The game reads the new `.toc` only at its next start
5. In the game (`addons/ForeverFreeMarket/scan/Feed.lua`): records newer than the last import go into the item history,
   except records whose interval starts before your latest in-game deep scan (that scan already covers the time);
   the newest snapshot becomes the market state the table works from (your own auctions are recognized like in a
   deep scan; the gear variants come along when the feed has them, so the Upgrades tab needs no deep scan of its own);
   the table and the picks are recomputed

The auction house is found once and remembered in `state/house.json`: the ruleset named PvP and the house of your
faction whose lowest prices match your last in-game deep scan (WoW: Forever has several Alliance houses), plus the
realm bucket of that deep scan (`Realm-Faction`): only characters of that bucket import the feed.

Safety: a snapshot with no item auctions, no commodities or under 60% of the previous one's auctions is skipped
(a cut short answer would look like everything sold at once; when the last good one is over two days old, the smaller
size counts as the house's own and collecting goes on from there); a Feed.lua write that failed (the game had it open)
is redone on the next run; records are always full records.

## Setup (Windows)

1. Battle.net API client: <https://community.developer.battle.net/access/clients> → Create Client (no redirect URL,
   "I do not have a service URL"), then put both values into `.env.market-feed` in the repository root
   (gitignored, see `.env.market-feed.example`):
   ```
   BLIZZARD_CLIENT_ID=...
   BLIZZARD_CLIENT_SECRET=...
   ```
2. Double-click `register-task.cmd`: registers the task `ForeverMarketFeed` from the template
   `ForeverMarketFeed.task.xml` (`__FEED_DIR__` becomes this folder; every 30 minutes, hidden through
   `run-feed.vbs`, only while you are logged in, result in `register-task.log`)
3. Restart the game once (ForeverFreeMarket 1.6.0 adds a file, the feed AddOn is new); later imports only need `/reload`

`run-feed.cmd` uses the first Python that works: the `py` launcher, `python`, else `python3` in WSL. Only the
standard library is needed (Python 3.8+).

## Settings (`.env.market-feed`)

| Setting | Default | |
| ------- | ------- | - |
| `FEED_REGION` | `eu` | API region |
| `FEED_WOW_DIR` | `C:\Program Files (x86)\World of Warcraft\_forever_` | WSL paths are converted |
| `FEED_FACTION` | `Alliance` | |
| `FEED_RULESET` | the PvP ruleset | ruleset ID (1 PvP, 2 Normal, 3 Roleplay, 15 Roleplay PvP on EU) |
| `FEED_HOUSE` | matched with your last deep scan | auction house ID (110 on EU PvP Alliance in Nov 2026) |
| `FEED_RECORD_HOURS` | `4` | longest time without a record of an item; `0` = every item every snapshot |
| `FEED_SERVER_URL` | | server mode: the feed server's API (`https://...`), the Battle.net client is then not needed on the PC |
| `FEED_API_TOKEN` | | server mode: the API's bearer token |

## Files

- `feed.log` what each run did (rotated at 1 MB), `feed-run.log` only interpreter crashes
- `state/` (gitignored): API token, chosen house, the previous snapshot, pending records of the last 72 hours;
  in server mode only `server.json` (realm bucket, newest snapshot written)
- `forever_ah_probe.py` (in `addons/ForeverFreeMarket/tools/`): one-off look at what the API returns
- Delete `state/` to start over; delete `state/house.json` to pick the auction house again

## Server (`server.py`)

Production is `https://market.matejkadlec.cz` on `matejkadlec-cz1`, a FORPSI server shared with the owner's other
sites. The feed server is one tenant there and owns exactly this, nothing else on the host belongs to it:

- the locked account `fmf-deploy` (no password, no sudo, no extra groups, its own subordinate ID range) with its own
  rootless Docker daemon, kept running across reboots by lingering
- a CPU and memory ceiling on that account's systemd slice (2 cores, 3 GB), so an image build or a runaway process
  cannot starve the other sites
- `/srv/forever-market-feed/` (repository mirror, releases, state, database dumps) and `/etc/forever-market-feed/`
  (private configuration)
- `/usr/local/libexec/forever-market-feed-deploy` and `/usr/local/libexec/forever-market-feed-backup`, root-owned
  copies of the two commands in `deploy/`
- the Cloudflare Tunnel `forever-market-feed-production`

[`deploy/provision-server.sh`](deploy/provision-server.sh) creates all of it and can be run again; it installs no
package and changes no host-wide setting. Ask the owner before anything host-wide (packages, SSH daemon, firewall,
Cloudflare zone settings, other accounts).

### The stack

[`compose.yml`](compose.yml) is the only definition of the stack. One image (`Dockerfile`), the command picks the
role. No service publishes a host port.

| Service | What it is | Networks |
| ------- | ---------- | -------- |
| `db` | PostgreSQL 18. Database `feed`, the configured house: tables `feed_snapshot` (one row per snapshot: records string, counts) and `feed_state` (gzip JSON of the previous snapshot with its gear variants, pending stats, variants; the house as the AddOn gets it). Database `houses`, every other house and all packs: `house_snapshot`, `house_state`, `house_pack` ([The auction houses](#the-auction-houses)) | `backend` (no route out) |
| `collector` | `python server.py collect`: owns the tables; every `FEED_INTERVAL` (1800 s, the first cycle at start) and house: `feed.fetch_snapshot` → `feed.process_snapshot` → one transaction (session advisory lock, the download happens outside it); a house that failed is asked again after 5 minutes, the others go on; snapshots older than `FEED_KEEP_DAYS` (30, the configured house) are deleted with the next new one: Blizzard's API terms allow no data older than 30 days | `backend`, `egress` |
| `api` | `python server.py serve`: port 8080, read-only database role `feed_api`, at most two `/v1/feed` builds at once (503 otherwise), `/healthz` cached for 30 s | `backend`, `frontend` (no route out) |
| `cloudflared` | Tunnel connector, the only way in; runs once the token file exists | `frontend`, `egress` |

API (bearer token `FEED_API_TOKEN`, gzip when asked; the two pack routes also take `FEED_PACKS_TOKEN`, which opens
nothing else, so the workflow that releases the packs never holds the PC's token):
- `GET /healthz` without token: 200 when the newest snapshot is under 3 hours old, else 503
- `GET /v1/status`: newest snapshot time and the house
- `GET /v1/feed?since=<unix>`: snapshots newer than `since` (at most 72 hours back), the newest fingerprints and the
  variant items, the shape `render_feed` writes into the AddOn
- `GET /v1/packs`: every collected house with its newest snapshot, and time, items and bytes of its pack; the configured
  house is listed once it has a pack, with `latest` and `meta` null (`/v1/status` and its pack's header have them)
- `GET /v1/pack?region=eu&house=110`: one house's [Market Data pack](#the-market-data-pack),
  `{"region", "house", "t", "generated", "pack"}` with the pack's text in `pack`; 404 while it has none

`/healthz`, `/v1/status` and `/v1/feed` are about the configured house alone, whatever the other houses do.

Decisions that are not obvious from the files:

- **One public route.** The tunnel's published application is `market.matejkadlec.cz` with the path `^/v1/` to
  `http://api:8080`; everything else ends at the tunnel's 404. `/healthz` is only checked inside the host.
- **The database volume.** `forever-market-feed-postgres-data` is declared `external`: only `init` creates it, and a
  deployment refuses a missing volume or a database without tables instead of starting on an empty one. Never run
  `docker compose down --volumes` or `docker volume rm` here.
- **Settings in the Compose file.** The server has no SavedVariables to match the house with, so `FEED_HOUSE` (110),
  `FEED_RULESET` (1, PvP), `FEED_FACTION` and `FEED_BUCKET` are set in `compose.yml`, like the other non-secret
  settings. Only secrets live in `/etc/forever-market-feed`.
- **Reboots.** Docker starts the containers again on its own (`restart: unless-stopped`) but ignores `depends_on`
  then: a collector that starts before PostgreSQL exits and is restarted until the database answers; the API needs
  the database only per request.
- **Hardening.** The collector and the API run as UID 10001 on a read-only root filesystem with all capabilities
  dropped, `no-new-privileges`, bounded PIDs, memory, CPU and logs (`local` driver, 3 × 10 MB). PostgreSQL keeps the
  five capabilities its entrypoint needs. Base images and cloudflared are pinned by digest (the same cloudflared
  and PostgreSQL as the host's other tenants), psycopg comes from `requirements.lock` with hashes.

### The auction houses

`FEED_HOUSE` is the configured house: the one the PC pulls, with its tables, its 30 days, its backups. Besides it the
collector takes every auction house the API lists (FRV-815):

- **How they are found.** Every `FEED_INTERVAL` the collector reads each region's `/data/wow/ruleset/index` and each
  ruleset's `/data/wow/ruleset/{id}/auctions/`. A house that appears is collected from then on, one that is gone is no
  longer asked and its data ends after its days. A list that does not answer changes nothing. Only the regions are
  written down (`us`, `eu`, `kr`, `tw`: the hosts of the Battle.net API); China has an API of its own and is not covered
- **One house per ID and region.** Every ruleset of a region lists the same 15 IDs, and the auctions behind an ID are
  the same through each of them (compared in December 2026: by auction ID in the US, by the number of auctions in the
  other regions). So a house is collected once, through its
  lowest ruleset, and remembers all of them. The same ID in another region is another house. Of the 60 listed, 36 had
  auctions; the empty ones are asked too and stored from their first auction on
- **One house's trouble stays its own.** An error or a snapshot under 60% of the last one is logged with the house's
  name (`eu-113: ...`) and skipped; the others are collected in the same pass. When the database `houses` cannot be
  used at all, the configured house is still collected
- **Calls.** At most two per house and interval, spread over it, with `If-Modified-Since`: a house without a new
  snapshot costs one empty answer. With all four regions that is about 240 calls an hour

| Setting (`compose.yml`) | Default | |
| ----------------------- | ------- | - |
| `FEED_REGIONS` | `us,eu,kr,tw` | regions whose houses are collected; `none` = only the configured house |
| `FEED_SKIP_HOUSES` | empty | **leaves houses out**: `<region>-<house>` with commas, e.g. `eu-116,kr-117`; not for the configured house |
| `FEED_PACK_DAYS` | `7` | full days in a pack, at most 30; the other houses' snapshots are kept two days longer (never over 30). Every day makes each pack and each release larger ([Budget](#the-market-data-pack)) |
| `FEED_PACK_HOURS` | `3` | a house's pack is built again with its first new snapshot after this many hours |

**A database of its own.** `houses` is created by the collector on the same PostgreSQL; nothing has to be done on the
host. The backups, the pre-deployment dumps, the restore rehearsal and the analysis dump read the database `feed` alone
and stay as they were: what `houses` holds is collected again within `FEED_PACK_DAYS`, so it is **not backed up**. A
rollback to a release from before leaves it unused, and dropping it (`drop database houses`) loses nothing but that week.

**Sizes**, measured on 22 December 2026 against the real API and a local PostgreSQL 18 (records as stored, gzip):

| House | Records per hour | Database per day |
| ----- | ---------------- | ---------------- |
| The configured house (EU 110), average of its last 9 days | 129 KB | 3.0 MB |
| US 110, 111, 113, 114 (140,000 to 260,000 auctions) | 111 to 114 KB each | 2.7 MB each |
| US 116, 117, 119, 120, 123, 124 (30,000 to 65,000) | 30 to 51 KB each | 0.7 to 1.2 MB each |
| US 121, 125 (under 4,000) | 3 to 4 KB each | under 0.1 MB each |
| All 12 US houses | 704 KB | 17 MB |
| All 35 other houses, estimated from the US houses' hour | about 1.6 MB | about 40 MB |

- Disk for all houses: about 350 to 400 MB at the 9 days kept (estimate), plus 10 MB of states and 20 MB of packs; it stops
  growing then. The configured house's own 30 days come on top as before
- One pass over all 60 houses took 3:47 minutes with 34 s of CPU and peaked at 278 MB; building the pack of a full week
  took 8 s and 98 MB. The collector's limits (768 MB, 1 CPU) stay
- What it really takes on the host: `fmf docker exec --user postgres forever-market-feed-db psql --username feed --dbname
  houses --command "select region, house, count(*), pg_size_pretty(sum(length(recs))) from house_snapshot group by 1, 2 order by 1, 2"`
  (the `fmf` helper from Monitoring and logs)

### The Market Data pack

One text per house with what ForeverFreeMarket needs on a player's first day (FRV-816): the week, the usual price of the
last 72 hours and the newest prices. It is built from the stored snapshots, so it holds only what Blizzard's API
publishes and nothing of any player, and its header names the source. `build_pack` and `check_pack` in `feed.py` write
and check it; `tests/fixtures/pack_cases.txt` holds its readers to the same values.

```
v=1|region=eu|house=110|faction=Alliance|name=Alliance Auction House|rulesets=1,2,3,15|generated=<unix>|t=<unix>|day=<day>|days=7|items=<lines>|source=Blizzard Battle.net API
<item ID>|<newest>|<72 hours>|<today>;<yesterday>;...
```

- Header: `v` the format's version, `faction` `Neutral` for the Blackwater houses, `t` the newest snapshot, `day` its
  day (UTC days since 2026-01-01, `FM.EPOCH`, like the AddOn's daily rollups), `days` the full days before it
- One line per item, by item ID (decimal). All other numbers are base36, prices in copper; an empty field is unknown
  and empty fields at the end are left out
- `<newest>`: cheapest price, units within 5% of it, units listed; empty when the item is not listed
- `<72 hours>`: snapshots that list it, usual price (median of the robust price, `FM.FlipRobust`; from 4 snapshots),
  median of the units listed, the price's 10% and 90% (from 8), the material price (average of the last 8 hours,
  `RefOf`; from 3 prices). They are worked out here because the 72 hours themselves would be several times the pack
- A day: average of the cheapest price over its snapshots, lowest price, units bought. A day with fewer than 6
  snapshots is left out, today counts from its first
- Left out while building: a snapshot under 60% of the one before, a price or an amount out of range, a key that is no
  item ID. An item waits for its next good record then. Blizzard's terms allow no data older than 30 days: no pack
  reads further back, and `check_pack(text, now)` refuses one that has grown older
- A pack over its budget or refused by `check_pack` is not stored: the one before stays, the log says why

**Budget** (`PACK_BUDGET` in `feed.py`, bytes per part, the days per day; the error names the part that grew), against the
configured house, one of the largest, with 7 full days and today:

| Part | Measured | Budget |
| ---- | -------- | ------ |
| newest | 64,058 | 90,000 |
| 72 hours | 160,739 | 220,000 |
| days | 593,404 | 800,000 (100,000 a day) |
| whole pack | 862,769 (7,795 items; 486 KB deflated) | 1,110,000 |

All 36 packs together, on their first day (one snapshot each, measured): 4.2 MB of text; the 12 US packs are 1.7 MB, the
largest 0.2 MB, the smallest 13 KB. With 7 full days (measured on 31 December 2026, all 36 houses): 21.1 MB
of text, 10.8 MB as a zip; US 8.2, EU 7.8, KR 2.6 and TW 2.5 MB, the largest house 0.9 MB, the smallest 0.1 MB. The
release stops over 25 MB (`MAX_TEXT` in `release_market_data.py`).

The budget of the days grows with `FEED_PACK_DAYS`, so the setting alone changes the number of days: it catches a house
that grew, not a larger setting. What more days cost is decided before they are set: one day of a large house is about
75 KB, 29 days made a pack of 2.4 MB.

### The Market Data AddOn

[`.github/scripts/release_market_data.py`](../../.github/scripts/release_market_data.py) (the `Market Data` workflow,
FRV-818) builds "Forever Free Market [Market Data]" from all packs; how it is released is in
[`docs/releasing.md`](../../docs/releasing.md#market-data). Every house that is still collected must be in it, else
nothing is released; only a house without a snapshot for a day is left out. It is another AddOn than the maintainer's own
`ForeverFreeMarket_DataFeed`, with another global, so both can be installed. Its zip has a folder for the index and one
per region, each an AddOn that loads on demand:

| Folder | Holds |
| ------ | ----- |
| `ForeverFreeMarket_MarketData` | `Index.lua`: which houses there are, and an empty table for the packs |
| `ForeverFreeMarket_MarketData_EU`, `_US`, `_KR`, `_TW` | a file per house of the region, `eu-110.lua`, with its pack |

**How it hands a pack over** (what the reader in ForeverFreeMarket builds on, FRV-817). The index makes the one global,
and loading a region puts its packs into it:

```lua
ForeverFreeMarketMarketData = {
    v = 1, generated = <unix>, source = "Blizzard Battle.net API",
    houses = {
        { region = "eu", house = 110, faction = "Alliance", name = "Alliance Auction House", t = <unix>, addon = "ForeverFreeMarket_MarketData_EU" },
        ...
    },
    packs = {},    -- after loading ForeverFreeMarket_MarketData_EU: packs["eu-110"] = "<the pack's text>", ...
}
```

1. `C_AddOns.LoadAddOn("ForeverFreeMarket_MarketData")`, then refuse any other `v`
2. Load the `addon` of the houses whose `region` is the player's (`GetCurrentRegionName()` gives `"EU"`; that it does so
   on Forever is documented, not yet verified in game). A region the index does not name has no data
3. Take the packs that are needed out of `packs`, then set `ForeverFreeMarketMarketData` to nil: the texts of the other
   houses go with it. A loaded AddOn does not load again before the next `/reload`
4. Check each pack's own header before use, its version and its age: a player who has not updated has an old file, and
   no data may be used past 30 days

**Why a folder per region.** The game loads a folder whole. Measured in lua5.1 on 26 December 2026 with 36 made up packs
of the estimated full week's size (18 MB of text), from a warm disk cache:

| Loaded | Time | Memory |
| ------ | ---- | ------ |
| All 36 houses | 98 ms | 17.1 MB |
| One region of 12 houses | 30 to 38 ms | 5.5 to 6.1 MB |
| One large house | 5 ms | 0.8 MB |

Everything at once would be noticeable at a login. A folder per house would be the least to load, but a player whose
house is not known yet has it found by comparing prices with the houses of his region, which needs them all, and it
would put more than 36 entries into his AddOn list.

### Private configuration

`/etc/forever-market-feed/` is owned by `fmf-deploy` with mode 0700, each file 0600. Nothing in it enters Git,
GitHub, an image, a log or a chat.

| File | Content | Written by |
| ---- | ------- | ---------- |
| `postgres.env` | `POSTGRES_PASSWORD` and `PGPASSWORD` (the same value: the owner role `feed`, used by PostgreSQL and the collector) | provisioning, generated |
| `api-database.env` | `PGPASSWORD` of the read-only role `feed_api`; `init` sets it on the role | provisioning, generated |
| `restic-password` | backup repository password | provisioning, generated |
| `collector.env` | `BLIZZARD_CLIENT_ID`, `BLIZZARD_CLIENT_SECRET` ([example](deploy/collector.env.example)) | the owner |
| `api.env` | `FEED_API_TOKEN`, and optionally `FEED_PACKS_TOKEN` for the `Market Data` workflow ([example](deploy/api.env.example)) | the owner |
| `cloudflared-token` | tunnel token | the owner |
| `backup.env` | bucket and its credentials ([example](deploy/backup.env.example)) | the owner |

Provisioning never replaces an existing file. Nobody needs the database passwords (only the containers use them,
the PC talks to the API with `FEED_API_TOKEN`); the database password is also stored inside the volume. The restic
password is the only key to the backups: **keep a copy of `restic-password` in a password manager.**

To write a secret without showing it, run this on the host and paste the value at the silent prompt (here the
token; `collector.env` takes two lines, `backup.env` four):

```bash
read -rsp 'FEED_API_TOKEN: ' VALUE && echo && printf 'FEED_API_TOKEN=%s\n' "$VALUE" | sudo -u fmf-deploy sh -c \
  'umask 077 && cat > /etc/forever-market-feed/api.env' && unset VALUE
```

That replaces the file. This one adds `FEED_PACKS_TOKEN` to it, or changes it, and leaves the other lines alone:

```bash
read -rsp 'FEED_PACKS_TOKEN: ' VALUE && echo && printf 'FEED_PACKS_TOKEN=%s\n' "$VALUE" | sudo -u fmf-deploy sh -c \
  'umask 077 && cd /etc/forever-market-feed && { grep -v "^FEED_PACKS_TOKEN=" api.env; cat; } > api.env.new && mv api.env.new api.env' \
  && unset VALUE
```

The API reads a changed file when its container is made again: deploy the current `master` by hand (below).

### Deploying

A push to `master` that changes `services/forever-market-feed/**` runs the `Market feed` workflow
([`.github/workflows/market-feed.yml`](../../.github/workflows/market-feed.yml)). When its checks pass, it connects
with the SSH key of the GitHub environment `production`, which admits `master` only and holds:

| Kind | Name |
| ---- | ---- |
| Secret | `DEPLOY_SSH_PRIVATE_KEY`, `DEPLOY_SSH_HOST`, `DEPLOY_SSH_HOST_KEY` |
| Variable | `DEPLOY_SSH_USER`, `DEPLOY_SSH_PORT` |

The host and its key line are secrets because the repository's workflow logs are public.

On the server the key can run one thing, the forced command `forever-market-feed-deploy`, with `deploy <commit>`
or `status`. The command:

1. fetches the commit from GitHub over HTTPS, requires it to be on `master` and unpacks only this folder of it;
2. skips the rest when the commit changed nothing the containers are built from (`Dockerfile`, `requirements.lock`,
   `feed.py`, `server.py`, `compose.yml`);
3. builds the image, with the old release still running;
4. dumps the database to `/srv/forever-market-feed/backups/pre-deploy/` (the newest three are kept);
5. starts the release and waits for the health checks, then checks inside the API container that it reaches the
   database as `feed_api` and refuses a request without the token;
6. on failure, starts the previous release again and fails the workflow.

The workflow then requests `/v1/status` through Cloudflare and expects the API's own 401. By hand, "Run workflow"
redeploys `master`. On the host:

```bash
sudo -u fmf-deploy /usr/local/libexec/forever-market-feed-deploy status
sudo -u fmf-deploy /usr/local/libexec/forever-market-feed-deploy deploy <commit> [<branch>]   # also a rollback
sudo -u fmf-deploy /usr/local/libexec/forever-market-feed-deploy logs collector [<lines>]    # db, collector, api, cloudflared
```

Changing a command in `deploy/`, a unit or the deploy key is deliberately not automated: copy `deploy/` to the
host and run `sudo ./provision-server.sh ./deploy-key.pub` again.

First deployment on a new host:

```bash
sudo ./provision-server.sh ./deploy-key.pub
# the owner writes collector.env, api.env and cloudflared-token (above)
sudo -u fmf-deploy /usr/local/libexec/forever-market-feed-deploy init <commit> [<branch>]
# restore a backup here, if any (Backups below), while the collector is not running
sudo -u fmf-deploy /usr/local/libexec/forever-market-feed-deploy deploy <commit> [<branch>]
```

`init` creates the volume, starts PostgreSQL, creates `feed_api` with its generated password
([`deploy/readonly-role.sql`](deploy/readonly-role.sql)) and the tables, and leaves the collector and the API
stopped. The collector takes its first snapshot as soon as the deployment starts it.

### Backups

[`forever-market-feed-backup`](deploy/forever-market-feed-backup) writes encrypted `restic` snapshots of a
`pg_dump -Fc` (never the data directory: it belongs to a subordinate UID and is not consistent while running) to
FORPSI Object Storage (endpoint `r1-cz.storage.forpsicloud.cz`, region `R1-CZ`), under the prefix
`forever-market-feed` of a bucket in a storage account of the feed alone (FORPSI has no separate S3 keys: the
account name and password are the key pair). Three systemd user timers
of `fmf-deploy` run it (Europe/Prague, up to ten minutes of jitter):

| Timer | When | Operation |
| ----- | ---- | --------- |
| `forever-market-feed-backup` | daily 03:40 | Dump, validate, upload; keep the 7 daily backups, delete older ones |
| `forever-market-feed-backup-check` | daily 09:50 | Last backup under 26 hours old, present remotely, 5% of the data read back |
| `forever-market-feed-restore-rehearsal` | monthly, the 3rd, 05:10 | Restore the latest snapshot into a throwaway PostgreSQL with no network; compare tables, rows and the newest snapshot time |

Each operation records its outcome in `/srv/forever-market-feed/state/backups/` (a failure replaces the earlier
success) and `forever-market-feed-deploy status` prints them.

A backup is kept for 7 days (`RETENTION` in the backup script); each successful run deletes the older ones for good. It
keeps the snapshots the database held that day, so it holds older data than the database does: at most 37 days old. The
newest three pre-deployment dumps are as old as those deployments plus 30 days. The script is a root-owned copy on the
host, so the owner installs a changed one.

Setting up storage, once per storage account or password change: write `backup.env` with the no-echo pattern above
(`init` creates the bucket), run `init`, `run`, `check` and `rehearse` once
each (`sudo -u fmf-deploy /usr/local/libexec/forever-market-feed-backup <operation>`), and only then enable the
timers as `fmf-deploy` (the `fmf` helper from Monitoring and logs):
`fmf systemctl --user enable --now forever-market-feed-backup.timer forever-market-feed-backup-check.timer forever-market-feed-restore-rehearsal.timer`.

Restoring production is deliberately not a command. Rehearse first, then (with the `fmf` helper from Monitoring
and logs):

```bash
# the dump: a pre-deployment dump in /srv/forever-market-feed/backups/pre-deploy/, or the latest backup:
fmf bash -c 'set -a && . /etc/forever-market-feed/backup.env && set +a &&
  export RESTIC_PASSWORD_FILE=/etc/forever-market-feed/restic-password RESTIC_CACHE_DIR=/srv/forever-market-feed/state/restic-cache &&
  restic restore latest:/srv/forever-market-feed/backups/scheduled --host forever-market-feed --target /srv/forever-market-feed/backups/restore'
fmf docker stop forever-market-feed-collector forever-market-feed-api
fmf sh -c 'docker exec -i --user postgres forever-market-feed-db pg_restore --username feed --dbname feed --clean --if-exists --exit-on-error < /srv/forever-market-feed/backups/restore/forever-market-feed.dump'
fmf docker start forever-market-feed-collector forever-market-feed-api
fmf rm -rf /srv/forever-market-feed/backups/restore
```

The dump carries the grants for `feed_api`; the role itself is created by `init`. The collector continues from the
restored state.

### A dump for the analysis

`addons/ForeverFreeMarket/tools/fm_analyze.py flips --feed-dump` reads every snapshot record the server keeps (the last
30 days, `FEED_KEEP_DAYS`; the API hands out only the last 72 hours). Older days come from the saved data of the game
and its older copies (`--older`). The owner takes the dump on the PC, in the main checkout; it only reads, writes
one JSON object per snapshot and line (`house`, `t`, `gap`, `auctions`, `items`, `sold`, `recs`, oldest first; 706
snapshots of 30 days are 84 MB packed) and prints the number of snapshots:

```bash
ssh -t <host> 'cd / && sudo -u fmf-deploy env XDG_RUNTIME_DIR=/run/user/$(id -u fmf-deploy) DOCKER_HOST=unix:///run/user/$(id -u fmf-deploy)/docker.sock docker exec --user postgres forever-market-feed-db psql --username feed --dbname feed --no-psqlrc --set ON_ERROR_STOP=1 --set FETCH_COUNT=50 --tuples-only --no-align --command "select row_to_json(s) from (select house, t, gap, auctions, items, sold, recs from feed_snapshot order by t) s" | gzip > ~/feed-dump.jsonl.gz && zcat ~/feed-dump.jsonl.gz | wc -l'
scp <host>:feed-dump.jsonl.gz untracked/ && ssh <host> rm feed-dump.jsonl.gz
```

### Monitoring and logs

The user timer `forever-market-feed-monitor` runs `forever-market-feed-deploy monitor` every 15 minutes: every
container running and healthy, and the API's `/healthz` (inside the container) answering 200, i.e. the newest
snapshot under 3 hours old. The outcome goes to `/srv/forever-market-feed/state/monitor` (printed by `status`) and a
failed check leaves the unit failed (enable it once the first deployment is healthy:
`fmf systemctl --user enable --now forever-market-feed-monitor.timer`). Nothing sends an alert yet, like on the host's other tenants: look at `status`
after changing anything.

Anything more is done as the account against its own daemon:

```bash
fmf() { (cd / && sudo -u fmf-deploy env XDG_RUNTIME_DIR=/run/user/$(id -u fmf-deploy) DOCKER_HOST=unix:///run/user/$(id -u fmf-deploy)/docker.sock "$@"); }
fmf systemctl --user list-timers 'forever-market-feed-*'
fmf systemctl --user status forever-market-feed-monitor.service
fmf docker logs --tail 100 forever-market-feed-collector
```

Never print a container's environment, and never run `docker compose config` without `--quiet` against production:
both show the private values.

### Dependencies

After changing the psycopg version (or to pick up updates) regenerate the lock and commit it:
`echo 'psycopg[binary]==<version>' | uv pip compile - --generate-hashes --python-version 3.12 --python-platform x86_64-manylinux_2_28 --no-header -o requirements.lock`.
Update the base image, PostgreSQL and cloudflared by changing the tag and the digest together.

### The PC

The PC trusts nothing it downloads: `feed.py` only accepts https (or localhost), never follows a redirect with the
token, and checks every value before it goes into the Lua file the game runs (numbers, item keys, record
characters).

Server mode needs two lines in `.env.market-feed`; the Windows task stays the same:
```
FEED_SERVER_URL=https://market.matejkadlec.cz
FEED_API_TOKEN=<the same token as on the server>
```
