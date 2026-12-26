#!/usr/bin/env bash
# NIMONY=<path to nimony> examples/rollout/check.sh
# The compiler accepts crew.nim, whose promises hold in every state, and refuses
# careless.nim, which forgets one check, with the steps that break the promise.
set -euo pipefail
cd "$(dirname "$0")"
nimony=${NIMONY:-nimony}
out=$(mktemp -d); trap 'rm -rf "$out"' EXIT
fail() { echo "FAIL: $*" >&2; cat "$out/log" >&2; exit 1; }
STATEMODEL_OUT="$out/crew" "$nimony" c --nimcache:"$out/nc1" -o:"$out/crew.exe" crew.nim > "$out/log" 2>&1 || fail "crew.nim"
[ -f "$out/crew/Crew.tla" ] || fail "no model was written, so nothing was checked"
if STATEMODEL_OUT="$out/careless" "$nimony" c --nimcache:"$out/nc2" -o:"$out/careless.exe" careless.nim > "$out/log" 2>&1; then fail "careless.nim compiled"; fi
grep -qF "'OneUnproven' does not always hold: Init, Replace(first), Replace(second)" "$out/log" || fail "careless.nim is refused for another reason"
echo "PASS: rollout"
