{.feature: "assumeSync".}   # one thread
import std / [syncio, livereload]
import world_defs

var
  w = initWorld()
  rounds = 0

proc main() {.passive.} =
  while rounds < 3:            # ends, but a new version takes over in it
    step w
    inc rounds
    maybeHotCodeReload()
main()
