#!/usr/bin/env bash
# Runs every test that needs no game client: the Lua tests (lua5.1; the files beside each other, run_lua.py), the feed service's parity
# test, the tests of its Market Data pack and of its several auction houses, and the parity tests of fm_analyze.py's reader of your listings, of its flip rule and of its
# share that sells with its batches report (python3) on the shared fixtures in tests/fixtures/, the
# tests of its reader of the monthly rollups and of merged records, of its reader of the per-scan records
# in both formats, of its waits report, of its holds,
# levels, weeks, rises and confidence reports, of its reader of the plan log and of its reader of Auctionator's saved price
# history, the tests of the pattern data generator
# (build_patterns.py), the requirements generator (build_requirements.py), the recipe cooldowns generator
# (build_cooldowns.py), the disenchanting data generator (build_disenchant.py), the Mining recipes generator (build_mining.py) and the PvP reward and enchant data
# generators of ForeverPvPGearing (build_data.py, build_enchants.py), the crafting stations generator of
# ForeverCraftQueue (build_stations.py), the tests of the comparison of a refactor's functions (scripts/same-code.py),
# of the list of test files in tests/README.md, of the tests' one Auction House (test_own_ah.py), of the Lua files' runner (run_lua.py) and of the size rule of the AddOns' Lua files, and the tests of the issue labeler, the release script,
# the daily releases and the release of the Market Data AddOn (python3).
# Every part always runs;
# the exit code is non-zero when any fails.
# Usage: tests/run.sh (from anywhere in the repository)
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1

for tool in lua5.1 python3; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "$tool is missing (sudo apt install lua5.1 python3)" >&2
        exit 1
    fi
done

status=0

echo "== Lua tests"
python3 -B tests/run_lua.py tests/*/*_test.lua || status=1

echo "== Feed parity tests"
python3 -B tests/feed/test_feed.py || status=1

echo "== Market Data pack tests"
python3 -B tests/feed/test_pack.py || status=1

echo "== Feed server tests"
python3 -B tests/feed/test_houses.py || status=1

echo "== Listings parity tests"
python3 -B tests/tools/test_listings.py || status=1

echo "== Flip rule parity tests"
python3 -B tests/tools/test_flip_rule.py || status=1

echo "== Sell share parity and batches report tests"
python3 -B tests/tools/test_sell_share.py || status=1

echo "== Monthly rollup reader tests"
python3 -B tests/tools/test_monthly_rollups.py || status=1

echo "== Merged records reader tests"
python3 -B tests/tools/test_merged_records.py || status=1

echo "== Record formats reader tests"
python3 -B tests/tools/test_record_formats.py || status=1

echo "== Craft and wait report tests"
python3 -B tests/tools/test_waits.py || status=1

echo "== Feed dump reader tests"
python3 -B tests/tools/test_feed_dump.py || status=1

echo "== Holds report tests"
python3 -B tests/tools/test_holds.py || status=1

echo "== Level mix report tests"
python3 -B tests/tools/test_levels.py || status=1

echo "== Recipe weeks report tests"
python3 -B tests/tools/test_weeks.py || status=1

echo "== Risen prices report tests"
python3 -B tests/tools/test_rises.py || status=1

echo "== Confidence report tests"
python3 -B tests/tools/test_confidence.py || status=1

echo "== Plan log reader tests"
python3 -B tests/tools/test_plans.py || status=1

echo "== Record of the Auction House reader tests"
python3 -B tests/tools/test_record.py || status=1

echo "== Auctionator history reader tests"
python3 -B tests/tools/test_auctionator_history.py || status=1

echo "== Pattern data generator tests"
python3 -B tests/tools/test_build_patterns.py || status=1

echo "== Requirements generator tests"
python3 -B tests/tools/test_build_requirements.py || status=1
echo "== Recipe cooldowns generator tests"
python3 -B tests/tools/test_build_cooldowns.py || status=1
echo "== Disenchanting data generator tests"
python3 -B tests/tools/test_build_disenchant.py || status=1
echo "== Mining recipes generator tests"
python3 -B tests/tools/test_build_mining.py || status=1
echo "== PvP reward data generator tests"
python3 -B tests/tools/test_build_data.py || status=1
echo "== PvP enchant data generator tests"
python3 -B tests/tools/test_build_enchants.py || status=1
echo "== Crafting stations generator tests"
python3 -B tests/tools/test_build_stations.py || status=1

echo "== Same code tests"
python3 -B tests/tools/test_same_code.py || status=1

echo "== Test files listed in the README"
python3 -B tests/tools/test_readme.py || status=1

echo "== No Auction House of a test's own"
python3 -B tests/tools/test_own_ah.py || status=1

echo "== Lua test runner tests"
python3 -B tests/tools/test_run_lua.py || status=1

echo "== Size limits of the AddOns' Lua files"
python3 -B tests/tools/test_size_limits.py || status=1

echo "== Issue labeler tests"
python3 -B tests/github/test_issue_labels.py || status=1

echo "== Release script tests"
python3 -B tests/github/test_release_addon.py || status=1

echo "== Due releases tests"
python3 -B tests/github/test_release_due.py || status=1

echo "== Market Data release tests"
python3 -B tests/github/test_release_market_data.py || status=1

if [ "$status" -ne 0 ]; then
    echo "Tests FAILED" >&2
fi
exit "$status"
