#!/usr/bin/env bash
# Runs a nimony program whose code can be replaced, and replaces it only by a version that
# keeps the invariants from every state the program may be in (docs/design.md).
#
#   live.sh run <prog.nim>      builds and starts it, in the foreground
#   live.sh reload <prog.nim>   from another terminal, after prog.nim was changed. Exit code
#                               0: replaced. 1: does not compile, which is also how the
#                               check refuses. 3: nifexec cannot do it. After 1 and 3 the
#                               program runs on as it was. 4: see applied.
#   live.sh applied <prog.nim>  says that the version that was allowed last runs now
#
# Each time it also checks the program as a whole (tools/check_program.sh), which a plugin
# cannot do: a machine that threads share without a lock, 'emit', an invariant that nobody reads.
#
# Always reload with this script. It tells the check what became of a version that was
# allowed; after a bare "nifexec reload" everything is refused until that is known.
# Everything it writes is in <dir of prog>/live. NIMONY and NIFEXEC name the two programs.
set -euo pipefail
[ $# -eq 2 ] || { sed -n '2,17p' "$0" >&2; exit 2; }
nimony=${NIMONY:-nimony}; nifexec=${NIFEXEC:-nifexec}
tools=$(cd "$(dirname "$0")" && pwd)
cd "$(dirname "$2")"
prog=$(basename "$2")
export STATEMODEL_OUT=$PWD/live
cache=$STATEMODEL_OUT/cache

# The names of the build are known to nimony only: the main module is the directory that
# has a file of its own name and that of the program.
main_module() {
  local d found=()
  for d in "$cache"/n/*/; do
    d=$(basename "$d")
    [ -f "$cache/n/$d/$d.asm.nif" ] && found+=("$cache/n/$d/$d.asm.nif")
  done
  [ ${#found[@]} -eq 1 ] || { echo "live.sh: ${#found[@]} main modules in $cache/n" >&2; return 1; }
  echo "${found[0]}"
}

# What was allowed is what runs now. The new time stamp makes nimony ask the check again.
taken_over() {
  local p old
  for p in "$STATEMODEL_OUT"/*.pending; do
    [ -f "$p" ] || continue
    # the state of this machine was converted, so the program does not have it any more
    old=$(sed -n 's/^replaces //p' "$p")
    [ -z "$old" ] || [ -f "$STATEMODEL_OUT/$old.pending" ] || rm -f "$STATEMODEL_OUT/$old.running"
    cat "$p" > "${p%.pending}.running.new"
    mv "${p%.pending}.running.new" "${p%.pending}.running"
    rm "$p"
  done
}

case $1 in
  run)
    rm -rf "$STATEMODEL_OUT"
    mkdir -p "$STATEMODEL_OUT"
    NIMONY=$nimony bash "$tools/check_program.sh" --build "$STATEMODEL_OUT/check"
    build="$(printf '%q ' "$nimony" n --opt:none --noLinking --nimcache:"$cache" "$prog")"
    build+="&& $(printf '%q ' "$STATEMODEL_OUT/check" "$cache" "$prog")"
    eval "$build"
    main=$(main_module)
    taken_over
    exec "$nifexec" run --build:"$build" "$main"
    ;;
  reload)
    if ls "$STATEMODEL_OUT"/*.pending > /dev/null 2>&1; then
      echo "live.sh: a version was allowed before and nobody said whether it runs now. If it does:" >&2
      echo "  live.sh applied $prog" >&2
      echo "If you do not know, start the program again." >&2
      exit 4
    fi
    main=$(main_module)
    rc=0
    "$nifexec" reload "$main" || rc=$?
    case $rc in
      0) taken_over ;;
      1|3) rm -f "$STATEMODEL_OUT"/*.pending ;;
      *) echo "live.sh: nifexec ended with $rc, so it is not known what runs now" >&2 ;;
    esac
    exit $rc
    ;;
  applied) taken_over ;;
  *) sed -n '2,17p' "$0" >&2; exit 2 ;;
esac
