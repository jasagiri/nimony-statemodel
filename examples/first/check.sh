#!/usr/bin/env bash
# NIMONY=<path to nimony> examples/first/check.sh [--record]
# Compiles the six versions of the oven and compares what is printed with
# explained/recorded.txt, which the page quotes. --record writes that file.
set -euo pipefail
cd "$(dirname "$0")"
export NIMONY=${NIMONY:-nimony}
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
export STATEMODEL_OUT="$work/statechart"

# The two lines with the commands of the build differ on every machine.
shown() { sed -e '/^nifmake: /d' -e '/^FAILURE: /d'; }
compile() { # name: compiles and runs it, and shows the report if there is one
  local rc=0
  rm -rf "$STATEMODEL_OUT"
  echo "\$ nimony c -r $1.nim"
  "$NIMONY" c -r --nimcache:"$work/nc_$1" "$1.nim" > "$work/log" 2>&1 || rc=$?
  shown < "$work/log"
  echo "exit code $rc"
}
report() {
  echo "\$ cat statechart/Oven.report.txt"
  if [ -f "$STATEMODEL_OUT/Oven.report.txt" ]; then cat "$STATEMODEL_OUT/Oven.report.txt"; else echo "(there is no such file)"; fi
}
whole() { # name: the check of the whole program
  local rc=0
  echo "\$ tools/check_program.sh nc $1.nim"
  bash ../../tools/check_program.sh "$work/nc_$1" "$1.nim" > "$work/log" 2>&1 || rc=$?
  cat "$work/log"
  echo "exit code $rc"
}
{
  compile forgets; echo
  compile oven; report; whole oven; echo
  compile outside; echo
  compile no_plugin; report; whole no_plugin; echo
  compile no_mark; echo
  # the states and steps of the figure: here nothing is refused, so all are listed
  STATEMODEL_MOVES=1 compile exported; report; whole exported
  echo "\$ cat statechart/Oven.moves"
  cat "$STATEMODEL_OUT/Oven.moves"
} > "$work/recorded.txt"

if [ "${1:-}" = --record ]; then cp "$work/recorded.txt" explained/recorded.txt; exit; fi
diff explained/recorded.txt "$work/recorded.txt" || { echo "FAIL: first: not what explained/recorded.txt says" >&2; exit 1; }
echo "PASS: first"
