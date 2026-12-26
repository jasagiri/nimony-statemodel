## Writes ReservationBuggy and ReservationFixed (.tla, .cfg and, when missing,
## _props.tla) into the directory given as the first argument.
import std/os
import nim_statemodel
import reservation_models

proc main(): int =
  if paramCount() != 1:
    stderr.writeLine "usage: gen <output-dir>"
    return 2
  result = 0
  for m in [buggyReservation(), fixedReservation()]:
    let r = writeModelFiles(m, paramStr(1))
    for p in r.problems:
      stderr.writeLine m.name & ": " & p
      result = 1
    for f in r.written: echo "wrote ", f
    for f in r.kept: echo "kept ", f

quit main()
