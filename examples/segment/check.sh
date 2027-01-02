#!/usr/bin/env bash
# examples/segment/check.sh
# Checks both versions of the segment, as a model and as running code, and lets nimony compile
# the two ways to use a field behind a pointer.
#   TLANIF  tlanif (default: tlanif)
#   NIMONY  nimony (default: nimony)
#   FUZZ    a checkout of nim-fuzz-inprocess (default: next to this repository)
set -euo pipefail
cd "$(dirname "$0")"
root=$(cd ../.. && pwd)
fuzz=${FUZZ:-$root/../nim-fuzz-inprocess}
nimony=${NIMONY:-nimony}
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
fail() { echo "FAIL: segment: $1" >&2; exit 1; }
[ -f "$fuzz/src/nim_fuzz_inprocess/schedule.nim" ] || fail "no nim-fuzz-inprocess with schedule.nim in $fuzz (set FUZZ)"
command -v "$nimony" > /dev/null || fail "nimony not found: $nimony (set NIMONY)"

nim c -r --hints:off --path:"$root/src" --nimcache:"$work/nc_model" -o:"$work/model" model.nim "$work/models"
bash "$root/tools/check.sh" "$work/models" SegmentAsWritten violation NoOverlap
bash "$root/tools/check.sh" "$work/models" SegmentRechecked ok

nim c -r --hints:off --path:"$fuzz/src" --nimcache:"$work/nc_orders" -o:"$work/orders" orders.nim > "$work/orders.txt"
cat "$work/orders.txt"
diff orders.txt "$work/orders.txt" || fail "not what orders.txt says"

if "$nimony" c --nimcache:"$work/nc_p" through_pointer.nim > "$work/log" 2>&1; then fail "through_pointer.nim compiled"; fi
grep "through_pointer.nim(12, .*cannot prove" "$work/log" || { cat "$work/log" >&2; fail "through_pointer.nim: another error"; }
"$nimony" c --nimcache:"$work/nc_c" copied.nim > "$work/log" 2>&1 || { cat "$work/log" >&2; fail "copied.nim did not compile"; }
echo "PASS: segment"
