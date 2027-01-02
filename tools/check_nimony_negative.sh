#!/usr/bin/env bash
# The plugin refuses what the mapping cannot express, and says why.
#   examples/nimony/negative/<name>.nim with <name>.msgs : compile must fail and
#       print every line of the .msgs file (<name>.<Machine>_props.tla, when present,
#       is the machine's hand-written props file)
#   examples/nimony/negative/ok_<name>.nim : compile must pass; ok_<name>.report,
#       when present, lists lines the plugin's report must contain, ok_<name>.model
#       lines of the .tla file
#   examples/nimony/whole/<name>.nim with <name>.msgs : compiles, and then
#       tools/check_program.sh must refuse the program and print every line
#   examples/nimony/whole/ok_<name>.nim : both must pass
# Needs a nimony build.
# SPEC: ST-14, ST-15 (forgotten_*, import_forgotten, ok_unmarked)
#
#   NIMONY=<path to nimony> tools/check_nimony_negative.sh
set -euo pipefail
cd "$(dirname "$0")/.."
nimony=${NIMONY:-nimony}
dir=examples/nimony/negative
out=$PWD/bin/nimonynegative
rm -rf "$out"
mkdir -p "$out"
failures=0
# An importer reads what the plugin wrote about the other module, so that one may not come from the cache.
cache() { case "$1" in *import*) echo "$out/nc_$1" ;; *) echo "$out/nc" ;; esac; }

for msgs in "$dir"/*.msgs; do
  name=$(basename "$msgs" .msgs)
  # <name>.<Machine>_props.tla is put where the plugin reads hand-written props.
  mkdir -p "$out/$name"
  for p in "$dir/$name".*_props.tla; do
    [ -f "$p" ] && cp "$p" "$out/$name/${p#"$dir/$name."}"
  done
  log=$(STATEMODEL_OUT="$out/$name" "$nimony" c --nimcache:"$(cache "$name")" "$dir/$name.nim" 2>&1) && {
    echo "FAIL: $name compiled, but the plugin should refuse it" >&2; failures=$((failures+1)); continue; }
  while IFS= read -r want; do
    [ -z "$want" ] && continue
    case "$log" in
      *"$want"*) ;;
      *) echo "FAIL: $name: output lacks: $want" >&2; failures=$((failures+1)) ;;
    esac
  done < "$msgs"
done

for ok in "$dir"/ok_*.nim; do
  name=$(basename "$ok" .nim)
  case "$name" in *_defs) continue ;; esac
  STATEMODEL_OUT="$out/$name" "$nimony" c -r --nimcache:"$(cache "$name")" "$ok" >/dev/null 2>"$out/$name.err" || {
    echo "FAIL: $name did not compile and run" >&2; cat "$out/$name.err" >&2; failures=$((failures+1)); continue; }
  report="$dir/$name.report"
  if [ -f "$report" ]; then
    while IFS= read -r want; do
      [ -z "$want" ] && continue
      grep -qF -- "$want" "$out/$name/Gate.report.txt" || { echo "FAIL: $name: report lacks: $want" >&2; failures=$((failures+1)); }
    done < "$report"
  fi
  if [ -f "$dir/$name.model" ]; then
    while IFS= read -r want; do
      [ -z "$want" ] && continue
      grep -qxF -- "$want" "$out/$name/Gate.tla" || { echo "FAIL: $name: the model lacks: $want" >&2; failures=$((failures+1)); }
    done < "$dir/$name.model"
  fi
done

# SPEC: WP-1 .. WP-4, WP-7 (loop_*, ok_loop*)
for prog in examples/nimony/whole/*.nim; do
  name=$(basename "$prog" .nim)
  case "$name" in *_defs) continue ;; esac
  STATEMODEL_OUT="$out/whole" "$nimony" c -r --nimcache:"$out/nc_whole_$name" "$prog" >"$out/$name.out" 2>&1 || {
    echo "FAIL: whole/$name did not compile and run" >&2; cat "$out/$name.out" >&2; failures=$((failures+1)); continue; }
  rc=0
  log=$(NIMONY="$nimony" bash tools/check_program.sh "$out/nc_whole_$name" "$prog" 2>&1) || rc=$?
  case "$name" in ok_*) want_rc=0 ;; *) want_rc=1 ;; esac
  [ "$rc" -eq "$want_rc" ] || { echo "FAIL: whole/$name: the check of the program ended with $rc and not $want_rc" >&2; printf '%s\n' "$log" >&2; failures=$((failures+1)); continue; }
  [ "$want_rc" -eq 0 ] || while IFS= read -r want; do
    case "$log" in *"$want"*) ;; *) echo "FAIL: whole/$name: output lacks: $want" >&2; printf '%s\n' "$log" >&2; failures=$((failures+1)) ;; esac
  done < "examples/nimony/whole/$name.msgs"
done

# An importer of a machine writes nothing of its own: only the defining module did.
[ "$failures" -eq 0 ] || { echo "FAILED: $failures" >&2; exit 1; }
echo "PASS: nimony plugin refusals"
