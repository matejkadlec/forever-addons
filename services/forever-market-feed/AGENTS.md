# ForeverFreeMarket Feed (`services/forever-market-feed/`)

> **Scope:** the feed service, its deploy files and `.github/workflows/market-feed.yml`. The root [`AGENTS.md`](../../AGENTS.md) (Jira, worktrees, pull requests and code review) applies here.
>
> **Maintenance:** update this guide when the service's shape, checks or deploy path change. This guide and the `CLAUDE.md` next to it lie under the workflow's path filter: a merge that changes only them still runs `Checks` and redeploys the server (same code), so treat it as a deploy. [`README.md`](README.md) in this folder is the documentation; this guide only holds the rules.

---

## What it is

- Python, stdlib only (the server image adds `psycopg`, pinned in `requirements.lock`)
- Reads the auction house from the Battle.net API (namespace `dynamic-forever-{region}`, `/data/wow/ruleset/{id}/auctions/{house}` + `/commodities`) and writes the load-on-demand AddOn `ForeverFreeMarket_DataFeed` straight into the game folder (generated, not in the repo, never synced)
- Its port of `scan/Diff.lua` / `FM.FinalizeSnapshot` must stay in step with ForeverFreeMarket's record format: change both sides in the same change (see [`addons/ForeverFreeMarket/AGENTS.md`](../../addons/ForeverFreeMarket/AGENTS.md))
- In server mode `server.py` collects into PostgreSQL on the shared host `matejkadlec-cz1` (tenant `fmf-deploy`, API `https://market.matejkadlec.cz/v1/`) and the PC pulls from it
- The server also collects every other WoW: Forever auction house the API lists into the database `houses` and builds a Market Data pack per house (`build_pack` / `check_pack` in `feed.py`; format and budget in the README). The maintainer's own house stays in the database `feed` with its own tables: `/v1/feed`, the backups and the analysis dump read only those, so work on the other houses must not touch them
- The `Market Data` workflow (`.github/workflows/market-data.yml`, [`docs/releasing.md`](../../docs/releasing.md#market-data)) reads the packs with a token of its own and `feed.check_pack`, and releases them as an AddOn: a change of the pack's format, of `/v1/packs` or of `/v1/pack` changes `.github/scripts/release_market_data.py` and its test in the same change
- The pack's format is shared with its readers through `tests/fixtures/pack_cases.txt`: change the format, `PACK_VERSION`, the fixture and every reader together
- A new file the containers are built from also belongs into the `Dockerfile`, the checks and `DEPLOYED_PATHS` of `deploy/forever-market-feed-deploy`; the last is a root-owned copy on the host, so it needs the maintainer. That is why the pack code sits in `feed.py`

## Rules

- `.github/workflows/market-feed.yml` deploys master when `services/forever-market-feed/**` or the workflow itself changes: **a merge is a production deploy**
  - After such a merge: say so, check the workflow run and report a failed run to the maintainer
  - A pull request touching these paths waits for its `Checks` run to appear and pass before it may be merged
  - A pull request that needs the maintainer first (a step on the host, a new secret or config file, his decision) is not merged: leave it open and tell him what it waits for
- The service README's Server section documents the tenant, secrets, deploys, backups and restore, and must be kept current with `compose.yml` and `deploy/`
- The host is shared with other sites: change only what the README lists as this service's, and ask the maintainer before anything host-wide
- Never commit `.env.market-feed`, the private configuration of the server (`collector.env`, `api.env`, `cloudflared-token`, ...), run state or logs; never print them either
- `*.cmd` and `*.vbs` keep CRLF line endings, `*.task.xml` is UTF-16 (`.gitattributes`): do not rewrite them with other encodings

## Checks before a pull request

The workflow's `Checks` job runs these; run what your environment has before pushing:

```bash
python3 -m py_compile feed.py server.py
shellcheck deploy/provision-server.sh deploy/forever-market-feed-deploy deploy/forever-market-feed-backup
```

The Compose file and the image build are checked by the workflow (they need Docker).
