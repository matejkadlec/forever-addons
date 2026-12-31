#!/usr/bin/env bash
# A sweep of random runs through Buying, Selling and Cancelling at the test Auction House (tests/lib/ah_random.lua, FRV-1038).
# tests/run.sh runs only a few seeds of each profile; this counts what more of them find. It fails for no finding.
# Usage: tests/ahrandom.sh <profile>|all <first seed> <last seed> [folder for a trace of each kind of finding]
#   Profiles: measured, slow, lossy, drops, mute, errors, ghosts, evening, afterscan ("all": two of them at a time).
set -uo pipefail

if [ $# -lt 3 ]; then
    sed -n '4,5s/^# //p' "$0" >&2
    exit 2
fi
profile=$1 first=$2 last=$3 out=${4:-}
if [ -n "$out" ]; then
    mkdir -p "$out" || exit 1
    out=$(cd "$out" && pwd)
fi
cd "$(dirname "$0")/.." || exit 1

if [ "$profile" != all ]; then
    exec lua5.1 tests/tools/ahrandom.lua "$profile" "$first" "$last" 150 ${out:+"$out"}
fi
sums=$(mktemp -d) || exit 1
trap 'rm -rf "$sums"' EXIT
profiles="measured slow lossy drops mute errors ghosts evening afterscan"
printf '%s\n' $profiles | xargs -P 2 -I{} sh -c 'lua5.1 tests/tools/ahrandom.lua "$@" > "$0/$1.txt"' "$sums" {} "$first" "$last" 150 ${out:+"$out"}
status=$?
for name in $profiles; do cat "$sums/$name.txt"; done
exit "$status"
