#!/usr/bin/env bash
# The booking of examples/live, really run and really replaced.
# SPEC: LR-1 .. LR-7. Needs nimony and nifexec (NIMONY, NIFEXEC).
set -euo pipefail
cd "$(dirname "$0")/.."
export NIMONY=${NIMONY:-nimony} NIFEXEC=${NIFEXEC:-nifexec}
root=$PWD
work=$root/bin/live
rm -rf "$work"
mkdir -p "$work"
runner=
stop() { [ -z "$runner" ] || kill "$runner" 2>/dev/null || true; [ -z "$runner" ] || wait "$runner" 2>/dev/null || true; runner=; }
trap stop EXIT
fail() { echo "FAIL: $1" >&2; tail -5 "$work/out.txt" >&2 || true; exit 1; }

# use <step file>: makes it the program. The paths in it are relative to the examples.
use() { sed "s|\.\./\.\./\.\./|$root/|" "$root/examples/live/booking/$1" > "$work/prog.nim"; }
# start: builds the program and the check of whole programs first, which takes a while
start() {
  : > "$work/out.txt"
  bash tools/live.sh run "$work/prog.nim" > "$work/out.txt" 2>&1 & runner=$!
  while ! grep -q ": Ann" "$work/out.txt"; do
    kill -0 "$runner" 2>/dev/null || fail "the program does not start"
    sleep 0.2
  done
}
# says <text>: the program prints it from now on
says() {
  local from i
  from=$(wc -l < "$work/out.txt")
  for i in $(seq 100); do
    tail -n +$((from + 1)) "$work/out.txt" | grep -qxF "$1" && return
    sleep 0.2
  done
  fail "the program does not say: $1"
}
# reload <step file> <exit code> [text]
reload() {
  local rc=0
  use "$1"
  bash tools/live.sh reload "$work/prog.nim" > "$work/reload.txt" 2>&1 || rc=$?
  [ "$rc" -eq "$2" ] || { cat "$work/reload.txt" >&2; fail "reload of $1 ended with $rc and not $2"; }
  [ -z "${3:-}" ] || grep -qF -- "$3" "$work/reload.txt" || { cat "$work/reload.txt" >&2; fail "reload of $1 does not say: $3"; }
}

# LR-1: every version is right on its own
for s in 1 2 3; do
  use step$s.nim
  (cd "$work" && STATEMODEL_OUT=$work/alone$s "$NIMONY" c --nimcache:nc prog.nim > alone$s.txt 2>&1) || { cat "$work/alone$s.txt" >&2; fail "step$s alone does not compile"; }
done

# LR-2: without the check the second one sells the slot twice, so there is something to prevent
unchecked() { use "$1"; sed -i.bak -e 's/Booking {\.plugin: .*\.} = object/Booking = object/' -e 's/ {\.mustHold\.}//' "$work/prog.nim"; ! grep -q 'plugin\|{\.mustHold' "$work/prog.nim" || fail "the check is still there"; }
unchecked step1.nim
start
says "one: Ann Paid, Bob Away"
unchecked step2.nim
bash tools/live.sh reload "$work/prog.nim" > "$work/reload.txt" 2>&1 || { cat "$work/reload.txt" >&2; fail "the unchecked reload failed"; }
says "two: Ann Paid, Bob Paid"
stop

# LR-3: with the check it is refused, says how it would happen, and the program runs on
use step1.nim
start
says "one: Ann Paid, Bob Away"
reload step2.nim 1 "could break 'SoldOnce': Init, Hold(Ann), Pay(Ann), RELOAD, Hold(Bob), Pay(Bob) leads to"
says "one: Ann Paid, Bob Away"

# LR-4: the version that respects the old field takes over
reload step3.nim 0
says "three: Ann Paid, Bob Away"

# LR-5: what the first version did still counts, also for a version that was tried before,
# and a field cannot be taken away
reload step2.nim 1 "RELOAD, RELOAD, Hold(Bob), Pay(Bob)"
reload step1.nim 1 "the field 'sold' is gone"
says "three: Ann Paid, Bob Away"

# LR-6: after a reload past the script nothing is allowed until its outcome is known
use step3.nim
sed -i.bak 's/"three: /"four: /' "$work/prog.nim"
main=
for f in "$work"/live/cache/n/*/*.asm.nif; do
  [ "$(basename "$(dirname "$f")").asm.nif" != "$(basename "$f")" ] || main=$f
done
"$NIFEXEC" reload "$main" > "$work/reload.txt" 2>&1 || fail "the bare reload failed"
says "four: Ann Paid, Bob Away"
sed -i.bak 's/"four: /"five: /' "$work/prog.nim"
for try in 1 2; do
  rc=0
  bash tools/live.sh reload "$work/prog.nim" > "$work/reload.txt" 2>&1 || rc=$?
  [ "$rc" -eq 4 ] || { cat "$work/reload.txt" >&2; fail "a reload past the script went unnoticed at try $try ($rc)"; }
done
"$NIFEXEC" reload "$main" > "$work/reload.txt" 2>&1 && fail "a second reload past the script was allowed"
grep -q "nobody said whether it did" "$work/reload.txt" || { cat "$work/reload.txt" >&2; fail "another reason than expected"; }
says "four: Ann Paid, Bob Away"
bash tools/live.sh applied "$work/prog.nim"
bash tools/live.sh reload "$work/prog.nim" > "$work/reload.txt" 2>&1 || { cat "$work/reload.txt" >&2; fail "refused although the outcome is known"; }
says "five: Ann Paid, Bob Away"

# LR-8: what only the check of the whole program sees is refused as well, however often, and
# the next version that is right takes over
cp "$work/prog.nim" "$work/good.nim"
echo '{.emit: "/* any C code */".}' > "$work/emits_defs.nim"
{ echo 'import emits_defs'; sed 's/"five: /"no: /' "$work/good.nim"; } > "$work/prog.nim"
for try in 1 2; do
  rc=0
  bash tools/live.sh reload "$work/prog.nim" > "$work/reload.txt" 2>&1 || rc=$?
  [ "$rc" -eq 1 ] && grep -q "emits_defs.nim.*'emit' in a program" "$work/reload.txt" || { cat "$work/reload.txt" >&2; fail "emit in another module was not refused at try $try ($rc)"; }
done
says "five: Ann Paid, Bob Away"
cp "$work/good.nim" "$work/prog.nim"

# LR-7: a transition goes away in two steps
perl -0pi -e 's/proc pay\(b: var Booking; u: Users\) =\n.*?\n\n/proc pay(b: var Booking; u: Users) = discard\n\n/s; s/"five: /"six: /' "$work/prog.nim"
grep -q "Users) = discard" "$work/prog.nim" || fail "pay still does something"
cp "$work/prog.nim" "$work/emptied.nim"
perl -0pi -e 's/proc pay\(b: var Booking; u: Users\) = discard\n\n//; s/  pay booking, u\n//; s/"six: /"seven: /' "$work/prog.nim"
rc=0
bash tools/live.sh reload "$work/prog.nim" > "$work/reload.txt" 2>&1 || rc=$?
[ "$rc" -eq 1 ] && grep -q "is gone or has another signature" "$work/reload.txt" || { cat "$work/reload.txt" >&2; fail "a transition was dropped at once ($rc)"; }
cp "$work/prog.nim" "$work/dropped.nim"
for v in emptied:six dropped:seven; do
  cp "$work/${v%:*}.nim" "$work/prog.nim"
  bash tools/live.sh reload "$work/prog.nim" > "$work/reload.txt" 2>&1 || { cat "$work/reload.txt" >&2; fail "${v%:*} was refused"; }
  says "${v#*:}: Ann Paid, Bob Away"
done
echo "PASS: live reload"
