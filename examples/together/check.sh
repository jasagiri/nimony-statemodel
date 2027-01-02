#!/usr/bin/env bash
# NIMONY=<nimony> NIFEXEC=<nifexec> examples/together/check.sh
# The steps of the README, with nimony-typedwire next to this repository (or TYPEDWIRE).
set -euo pipefail
cd "$(dirname "$0")/../.."
export NIMONY=${NIMONY:-nimony} NIFEXEC=${NIFEXEC:-nifexec}
root=$PWD; tw=${TYPEDWIRE:-$root/../nimony-typedwire}
[ -d "$tw/src/typedwire" ] || { echo "SKIPPED: there is no $tw"; exit 0; }
w=$(mktemp -d); s=; c=
stop() { for p in $c $s; do kill "$p" 2> /dev/null || true; wait "$p" 2> /dev/null || true; done; rm -rf "$w"; }
trap stop EXIT
port=$((20000 + $$ % 20000))
fail() { echo "FAIL: $*" >&2; tail -n 5 "$w"/*.txt >&2; exit 1; }
use() { sed -e "s|\.\./\.\./\.\./nimony-typedwire|$tw|" -e "s|\.\./\.\./|$root/|" -e "s/7075/$port/" "examples/together/$1.nim"; }
expect() { # file, text: in a line that is written from now on
  local n; n=$(wc -l < "$w/$1")
  for _ in $(seq 200); do tail -n +$((n + 1)) "$w/$1" | grep -qF -- "$2" && return; sleep 0.05; done
  fail "expected: $2"
}
reload() { # version, exit code, text, a change to it
  local rc=0; use "$1" | sed -e "${4:-}" > "$w/prog.nim"
  bash tools/live.sh reload "$w/prog.nim" > "$w/reload.txt" 2>&1 || rc=$?
  [ $rc = "$2" ] || fail "reload of $1 ended with $rc"
  grep -qF -- "$3" "$w/reload.txt" || fail "reload of $1 does not say: $3"
}

use server1 > "$w/prog.nim"; : > "$w/out.txt"
bash tools/live.sh run "$w/prog.nim" > "$w/out.txt" 2>&1 & s=$!
for _ in $(seq 6000); do grep -q "on port" "$w/out.txt" && break; kill -0 $s 2> /dev/null || fail "server1 does not start"; sleep 0.05; done
grep -q "on port" "$w/out.txt" || fail "server1 does not start"
use client > "$w/client.nim"
"$NIMONY" c --nimcache:"$w/nc" -o:"$w/client" "$w/client.nim" > "$w/log.txt" 2>&1 || fail "building the client"
: > "$w/client.txt"; "$w/client" > "$w/client.txt" 2>&1 & c=$!
expect client.txt "Ann Paid, Bob Away"
reload server2 1 "could break 'SoldOnce': Init, Hold(Ann), Pay(Ann), RELOAD, Hold(Bob), Pay(Bob) leads to"
expect client.txt "Ann Paid, Bob Away"
reload server3 0 "applied"
expect client.txt "Ann Paid, Bob Away"
! grep -q "FAILED\|Bob Paid" "$w/client.txt" || fail "the client"
! grep -q "connection lost" "$w/out.txt" || fail "the connection ended"
asked=$(tail -n 1 "$w/client.txt" | cut -d" " -f1)
# a server that nobody asks takes a new version, too
kill $c; wait $c 2> /dev/null || true; c=
sleep 1
reload server3 0 "applied" 's/accept failed/cannot accept/'
echo "PASS: together, $asked calls over one connection"
