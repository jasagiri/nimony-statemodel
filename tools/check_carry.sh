#!/usr/bin/env bash
# A version whose state has another type takes over, or is refused with the reason
# (docs/design.md). Nothing runs here: before.nim is compiled and its record is
# put where tools/live.sh would put it.
#   examples/nimony/carry/ok_<name>.nim : must be allowed
#   examples/nimony/carry/<name>.nim with <name>.msgs : must be refused and print every line
# SPEC: MG-1 .. MG-5
#
#   NIMONY=<path to nimony> tools/check_carry.sh
set -euo pipefail
cd "$(dirname "$0")/.."
nimony=$(command -v "${NIMONY:-nimony}") || { echo "nimony not found (set NIMONY)" >&2; exit 2; }
dir=examples/nimony/carry
out=$PWD/bin/carry
rm -rf "$out"
mkdir -p "$out"
NIMONY=$nimony bash tools/check_program.sh --build "$out/check"
STATEMODEL_OUT=$out/before "$nimony" c --nimcache:"$out/nc_before" "$dir/before.nim" > "$out/before.txt" 2>&1 || { cat "$out/before.txt" >&2; exit 1; }
failures=0
# try <name>: the exit code of the compiler and the check of the program, their output in <name>.txt
try() {
  mkdir -p "$out/$1"
  cp "$out/before/Booking.pending" "$out/$1/Booking.running"
  export STATEMODEL_OUT=$out/$1
  "$nimony" c --nimcache:"$out/nc_$1" "$dir/$1.nim" > "$out/$1.txt" 2>&1 && "$out/check" "$out/nc_$1" "$dir/$1.nim" >> "$out/$1.txt" 2>&1
}
for f in "$dir"/*.nim; do
  name=$(basename "$f" .nim)
  case $name in
    before) ;;
    ok_*)
      try "$name" || { echo "FAIL: $name was refused" >&2; cat "$out/$name.txt" >&2; failures=$((failures+1)); continue; }
      grep -qx "replaces Booking" "$out/$name/Seats.pending" || { echo "FAIL: $name does not take over from Booking" >&2; failures=$((failures+1)); } ;;
    *)
      try "$name" && { echo "FAIL: $name was allowed" >&2; failures=$((failures+1)); continue; }
      while IFS= read -r want; do
        grep -qF -- "$want" "$out/$name.txt" || { echo "FAIL: $name: output lacks: $want" >&2; cat "$out/$name.txt" >&2; failures=$((failures+1)); }
      done < "$dir/$name.msgs" ;;
  esac
done
[ "$failures" -eq 0 ] || exit 1
echo "PASS: carry"
