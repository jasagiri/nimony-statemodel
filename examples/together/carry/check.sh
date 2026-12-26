#!/usr/bin/env bash
# NIMONY=<nimony> NIFEXEC=<nifexec> examples/together/carry/check.sh
# The type of the state changes while the program runs: typedwire converts the value, nifexec
# replaces the code, and nim_statemodel looks at every state before it allows both. Needs
# nimony-typedwire next to this repository (or TYPEDWIRE).
# SPEC: MG-1 .. MG-7, MG-9
set -euo pipefail
cd "$(dirname "$0")/../../.."
export NIMONY=${NIMONY:-nimony} NIFEXEC=${NIFEXEC:-nifexec}
root=$PWD; tw=${TYPEDWIRE:-$root/../nimony-typedwire}
[ -d "$tw/src/typedwire" ] || { echo "SKIPPED: there is no $tw"; exit 0; }
w=$(mktemp -d); s=
stop() { [ -z "$s" ] || { kill "$s" 2> /dev/null || true; wait "$s" 2> /dev/null || true; }; s=; }
trap 'stop; rm -rf "$w"' EXIT
fail() { echo "FAIL: $*" >&2; tail -n 5 "$w"/*.txt >&2; exit 1; }
use() { sed -e "s|\.\./\.\./\.\./\.\./nimony-typedwire|$tw|" -e "s|\.\./\.\./\.\./|$root/|" "examples/together/carry/$1.nim" > "$w/prog.nim"; }
says() { # text: a whole line that is written from now on
  local n; n=$(wc -l < "$w/out.txt")
  for _ in $(seq 200); do tail -n +$((n + 1)) "$w/out.txt" | grep -qxF -- "$1" && return; sleep 0.05; done
  fail "the program does not say: $1"
}
start() {
  use "$1"; : > "$w/out.txt"
  bash tools/live.sh run "$w/prog.nim" > "$w/out.txt" 2>&1 & s=$!
  for _ in $(seq 1200); do grep -q "^$1: " "$w/out.txt" && return; kill -0 $s 2> /dev/null || fail "$1 does not start"; sleep 0.1; done
  fail "$1 does not start"
}
reload() { # version, exit code, text
  local rc=0; use "$1"
  bash tools/live.sh reload "$w/prog.nim" > "$w/reload.txt" 2>&1 || rc=$?
  [ $rc = "$2" ] || fail "reload of $1 ended with $rc"
  grep -qF -- "$3" "$w/reload.txt" || fail "reload of $1 does not say: $3"
}

start v1
says "v1: Paid Away false"
reload v2_forgets 1 "could break 'SoldOnce': Init, Hold(Ann), Pay(Ann), RELOAD (now place[Ann]=Paid place[Bob]=Free sold=false), Take(Bob), Settle(Bob) leads to"
reload v2_silent 1 "this version does not say what becomes of it"
says "v1: Paid Away false"
reload v2 0 "applied"
says "v2: Paid Held true"
# what the program is in now is one of the states that were looked at
grep -q "^state Paid Held true|" "$w/live/Seats.running" || fail "the state was not looked at"
[ ! -e "$w/live/Booking.running" ] || fail "the old machine is still on record"
reload v3_resells 1 "could break 'SoldOnce'"
says "v2: Paid Held true"
reload v3 0 "applied"
says "v3: Paid Held true"
stop

# somebody keeps the old box: nothing is converted, so nothing that is written to it is lost
start holds
says "holds: Paid Away false"
reload v2 0 "applied"
says "v2: waits, BadOperation"
echo "PASS: together, carry"
