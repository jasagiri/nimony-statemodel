#!/usr/bin/env bash
# Runs tla-ts on a generated model and checks the outcome against what the
# caller expects.
#
#   tools/check.sh <dir> <Name> ok
#   tools/check.sh <dir> <Name> violation <InvariantName>
#
# <dir> holds <Name>.tla, <Name>.cfg and, when hand-written invariants exist,
# <Name>_props.tla. The check runs on a copy, because tla-ts writes a trace
# module next to the spec when an invariant fails.
#
# Environment: NODE (default: node on PATH) and TLA_TS_CLI (default:
# ~/opt/statemodel-tools/tla/node_modules/tla-ts/dist/cli.js, see README).
set -euo pipefail

if [ "$#" -lt 3 ]; then
  echo "usage: $0 <dir> <Name> ok|violation [InvariantName]" >&2
  exit 2
fi
dir=$1; name=$2; expect=$3; inv=${4:-}
node=${NODE:-node}
cli=${TLA_TS_CLI:-$HOME/opt/statemodel-tools/tla/node_modules/tla-ts/dist/cli.js}
[ -f "$cli" ] || { echo "tla-ts not found at $cli (see README)" >&2; exit 2; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp "$dir"/*.tla "$dir"/*.cfg "$work"/
main="${name}.tla"
[ -f "$work/${name}_props.tla" ] && main="${name}_props.tla"

set +e
out=$(cd "$work" && "$node" "$cli" "$main" -config "${name}.cfg" 2>&1)
code=$?
set -e
printf '%s\n' "$out"
echo "== tla-ts exit code: $code (model $name, expected $expect)"

fail() { echo "FAIL: $1" >&2; exit 1; }
case "$expect" in
  ok)
    [ "$code" -eq 0 ] || fail "expected exit code 0"
    if printf '%s\n' "$out" | grep -q '^Error:'; then fail "output contains an error"; fi
    printf '%s\n' "$out" | grep -q 'No error has been found' || fail "no success line"
    ;;
  violation)
    [ -n "$inv" ] || fail "violation needs the invariant name"
    [ "$code" -eq 12 ] || fail "expected exit code 12 (invariant violation)"
    printf '%s\n' "$out" | grep -q "Invariant $inv is violated" || fail "invariant $inv not reported"
    printf '%s\n' "$out" | grep -q '^State 1:' || fail "no counterexample trace"
    ;;
  *) fail "unknown expectation $expect" ;;
esac
echo "PASS: $name $expect"
