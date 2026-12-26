#!/usr/bin/env bash
# The nimony plugin end to end: nimony compiles the reservation examples, the
# plugin writes their model files, and
#   - the .tla, .cfg, .mmd and every .nif (also the one of each property) equal the goldens that the hand-written IR
#     (examples/reservation/reservation_models.nim) produces (tests/golden),
#   - tla-ts finds the double confirmation in the buggy one and nothing in the
#     fixed one (tools/check.sh).
# Needs a nimony build and the tla-ts tools of tools/check.sh.
#
#   NIMONY=<path to nimony> tools/check_nimony_plugin.sh
set -euo pipefail
cd "$(dirname "$0")/.."
nimony=${NIMONY:-nimony}
out=$PWD/bin/nimonyplugin
rm -rf "$out"
mkdir -p "$out"
# Hand-written invariants are in place before generation, as a user's would be.
cp examples/reservation/props/*.tla "$out"/

for pair in "buggy ReservationBuggy" "fixed ReservationFixed"; do
  set -- $pair
  STATEMODEL_OUT="$out" "$nimony" c -r "examples/nimony/reservation_$1.nim"
  for ext in tla cfg mmd nif; do
    cmp "$out/$2.$ext" "tests/golden/$2.$ext" || { echo "FAIL: $2.$ext differs from the golden" >&2; exit 1; }
  done
  # the file of each property, as the gate of tools/check_tlanif.sh reads them
  for g in tests/golden/$2.*.nif; do
    cmp "$out/$(basename "$g")" "$g" || { echo "FAIL: $(basename "$g") differs from the golden" >&2; exit 1; }
  done
  [ "$(ls "$out"/$2*.nif | wc -l)" -eq "$(ls tests/golden/$2*.nif | wc -l)" ] || { echo "FAIL: $2: the plugin wrote a different set of .nif files" >&2; exit 1; }
  cmp "$out/$2_props.tla" "examples/reservation/props/$2_props.tla" || { echo "FAIL: $2_props.tla was touched" >&2; exit 1; }
  grep -q "^transitions recognised: 3$" "$out/$2.report.txt" || { echo "FAIL: report" >&2; exit 1; }
done
tools/check.sh "$out" ReservationBuggy violation AtMostOneConfirmed
tools/check.sh "$out" ReservationFixed ok
echo "PASS: nimony plugin reservation"
