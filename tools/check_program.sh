#!/usr/bin/env bash
# Checks a whole program after nimony has compiled it, for what the plugin cannot see
# because it looks at one module (docs/design.md).
#
#   tools/check_program.sh <nimcache> <prog.nim>  exit code 0: nothing found. 1: found something
#   tools/check_program.sh --build <program>      only builds the check, as <program>
#
# NIMONY names the compiler. Its source has to lie around it, as in a clone of nimony,
# because the check reads the compiled modules with the library that plugins use.
set -euo pipefail
[ $# -eq 2 ] || { sed -n '2,9p' "$0" >&2; exit 2; }
here=$(cd "$(dirname "$0")/.." && pwd)
nimony=$(command -v "${NIMONY:-nimony}") || { echo "nimony not found: ${NIMONY:-nimony} (set NIMONY)" >&2; exit 2; }
home=$(cd "$(dirname "$nimony")/.." && pwd)
build() {
  "$nimony" c --silentmake -d:nimonyPlugin --path:"$home/src/lib" --path:"$home/src/nimony/lib" \
    --nimcache:"$1.cache" -o:"$1" "$here/plugins/nimony/checkprogram.nim" >&2
}
if [ "$1" = --build ]; then
  case $2 in *.nim) echo "check_program.sh: --build writes the check to $2, it does not read it" >&2; exit 2;; esac
  build "$2"; exit
fi
mkdir -p "$here/bin"
build "$here/bin/checkprogram"
"$here/bin/checkprogram" "$1" "$2"
