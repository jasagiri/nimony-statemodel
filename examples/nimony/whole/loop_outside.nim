{.feature: "assumeSync".}   # one thread
import std / [syncio, livereload]
import world_defs

var
  w = initWorld()
  rounds = 0

proc round() {.passive.} =
  step w
  inc rounds
  if rounds > 3: quit 0

while true:
  round()
  maybeHotCodeReload()
