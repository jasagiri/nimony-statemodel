#!/usr/bin/env bash
# Random state machines: the states the real procs reach, found by running them, are the
# states the plugin says they reach, and the plugin accepts the invariant exactly when it
# holds in all of them. SPEC: DF-1
# Then a second version of the machine takes over from the first one, and the same is
# compared again. SPEC: DF-2
# With TLANIF, tlanif also has to find as many states in the model file and the same verdict.
# Needs a nimony build and Nim 2.
#
#   NIMONY=<path to nimony> [TLANIF=<path to tlanif>] tools/check_extraction.sh [first seed] [number] [jobs]
set -euo pipefail
cd "$(dirname "$0")/.."
export nimony=${NIMONY:-nimony}
first=${1:-1}; number=${2:-100}; jobs=${3:-4}
export out=$PWD/bin/extraction
rm -rf "$out"
mkdir -p "$out"
nim c --hints:off -o:"$out/gen" tests/nimony/gen_machine.nim

# other <seed> <states>: tlanif reads the model file, too. No number: the invariant is broken.
other() {
  local code=0 log
  [ -n "${TLANIF:-}" ] || return 0
  log=$("$TLANIF" out/Gate.nif 2>&1) || code=$?
  if [ -n "${2:-}" ]; then [ $code = 0 ] && grep -q "explored $2 states" <<< "$log" && return
  else [ $code = 2 ] && grep -q '^invariant violated' <<< "$log" && return; fi
  echo "$1 TLANIF-DIFFERENT $code $(grep -v '^memo' <<< "$log" | head -1)"
}

# The program runs as the first version, and the second one asks to take over.
takeover() {
  local ok s
  "$nimony" c -r --nimcache:nc_pair pair.nim > pair.txt 2>&1 || { echo "$1 REAL $(grep -m1 Error: pair.txt)"; return; }
  mv out/Gate.pending out/Gate.running
  STATEMODEL_OUT=$PWD/out "$nimony" c --nimcache:nc_next next.nim > next.txt 2>&1 && ok=1 || ok=0
  if grep -q 'cannot be mapped' next.txt; then echo "$1 next-REFUSED $(grep -m1 Error: next.txt)"; return; fi
  if grep -qx holds pair.txt; then
    [ $ok = 1 ] || { echo "$1 next-WRONGLY-REFUSED $(grep -m1 Error: next.txt)"; return; }
    if cmp -s <(grep '^state ' pair.txt | sort) <(sed -n 's/^\(state .*\)|.*/\1/p' out/Gate.pending | sort); then
      echo "$1 next-same $(grep -c '^state ' pair.txt)"
    else echo "$1 next-DIFFERENT"; fi
  else
    [ $ok = 0 ] || { echo "$1 next-MISSED"; return; }
    s=$(grep -m1 -o ' leads to .*' next.txt | sed 's/ leads to //; s/ *\[pass.*//; s/[^ =]*=//g; s/ *$//')
    grep -qxF "state $s" pair.txt || { echo "$1 next-WITNESS $s"; return; }
    if grep -q "the running program could break 'Wanted'" next.txt; then echo "$1 next-broken-by-reload"
    else echo "$1 next-broken-alone"; fi
  fi
}

one() {
  local d=$out/$1 ok s
  "$out/gen" "$1" "$d" || { echo "$1 GENERATOR"; return; }
  cd "$d"
  "$nimony" c -r --nimcache:nc_real real.nim > real.txt 2>&1 || { echo "$1 REAL $(grep -m1 Error: real.txt)"; return; }
  STATEMODEL_OUT=$d/out "$nimony" c --nimcache:nc_model model.nim > model.txt 2>&1 && ok=1 || ok=0
  if grep -qx holds real.txt; then
    [ $ok = 1 ] || { echo "$1 REFUSED $(grep -m1 Error: model.txt)"; return; }
    if cmp -s <(grep '^state ' real.txt | sort) <(sed -n 's/^\(state .*\)|.*/\1/p' out/Gate.pending | sort); then
      echo "$1 same $(grep -c '^state ' real.txt)"
      other "$1" "$(grep -c '^state ' real.txt)"
      takeover "$1"
    else echo "$1 DIFFERENT"; fi
  else
    [ $ok = 0 ] || { echo "$1 MISSED a broken invariant"; return; }
    if grep -q "'Wanted' does not always hold" model.txt; then
      # the state it names has to be one of the real ones
      s=$(grep -m1 -o ' leads to .*' model.txt | sed 's/ leads to //; s/ *\[pass.*//; s/[^ =]*=//g; s/ *$//')
      if grep -qxF "state $s" real.txt; then echo "$1 broken"; other "$1"; else echo "$1 WITNESS $s"; fi
    else echo "$1 REFUSED $(grep -m1 Error: model.txt)"; fi
  fi
}
export -f one takeover other
seq "$first" $((first + number - 1)) | xargs -P "$jobs" -I{} bash -c 'one {}; rm -rf "$out"/{}/nc_*' | sort -n > "$out/result.txt"
awk '{print $2}' "$out/result.txt" | sort | uniq -c
wrong=' (next-|TLANIF-)?(DIFFERENT|MISSED|WITNESS|WRONGLY|GENERATOR|REAL)'
bad=$(grep -cE "$wrong" "$out/result.txt" || true)
tried=$(cut -d' ' -f1 "$out/result.txt" | uniq | wc -l)
[ "$tried" -eq "$number" ] || { echo "FAIL: only $tried of $number were tried" >&2; exit 1; }
[ "$bad" -eq 0 ] || { grep -E "$wrong" "$out/result.txt" | head -20 >&2; echo "FAIL: $bad" >&2; exit 1; }
[ -n "${TLANIF:-}" ] || echo "TLANIF is not set: the model files were not compared with tlanif"
echo "PASS: $number machines"
