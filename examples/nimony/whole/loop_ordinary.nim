{.feature: "assumeSync".}   # one thread
import std / [syncio, livereload]
import world_defs

var
  w = initWorld()
  rounds = 0

proc round() =
  step w
  inc rounds
  if rounds > 3: quit 0

proc takeOver() = round()

proc main() {.passive.} =
  while true:
    takeOver()
    maybeHotCodeReload()
main()
