#!/usr/bin/env bash
# Runs tlanif on a generated model and checks the outcome against what the caller expects.
#
#   tools/check.sh <dir> <Name> ok
#   tools/check.sh <dir> <Name> violation <InvariantName>
#
# <dir> holds <Name>.nif and <Name>.cfg. The invariants that the cfg names are checked in
# its order, so the first one that is broken is the one that is reported.
# TLANIF names the binary (https://github.com/Araq/tlanif, 6668519 or later: --check).
set -euo pipefail

if [ "$#" -lt 3 ]; then
  echo "usage: $0 <dir> <Name> ok|violation [InvariantName]" >&2
  exit 2
fi
dir=$1; name=$2; expect=$3; inv=${4:-}
tlanif=${TLANIF:-tlanif}
command -v "$tlanif" > /dev/null || { echo "tlanif not found: $tlanif (set TLANIF)" >&2; exit 2; }
checks=$(sed -n 's/^INVARIANT //p' "$dir/$name.cfg" | paste -sd, -)
[ -n "$checks" ] || { echo "no invariant in $dir/$name.cfg" >&2; exit 2; }

code=0
out=$("$tlanif" "--check:$checks" "$dir/$name.nif" 2>&1) || code=$?
printf '%s\n' "$out"

fail() { echo "FAIL: $1 (tlanif exit code $code)" >&2; exit 1; }
case "$expect" in
  ok)
    [ "$code" -eq 0 ] || fail "$name should hold"
    [[ "$out" == *"ok — explored "* ]] || fail "no success line" ;;
  violation)
    [ -n "$inv" ] || { echo "violation needs the invariant name" >&2; exit 2; }
    [ "$code" -eq 2 ] || fail "$name should break $inv"
    printf '%s\n' "$out" | grep -qx "invariant violated: $inv" || fail "invariant $inv not reported"
    [[ "$out" == *"counterexample ("* ]] || fail "no counterexample" ;;
  *) echo "unknown expectation $expect" >&2; exit 2 ;;
esac
echo "PASS: $name $expect"
