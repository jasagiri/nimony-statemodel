{.feature: "assumeSync".}   # one thread
import std / [syncio, livereload]
import world_defs

var
  w = initWorld()
  rounds = 0

type Holder = ref object
  inner: World
  seen: int

var h = Holder(inner: initWorld(), seen: 0)

proc twice() =
  # ordinary, and behind the .passive call
  step w
  step w

proc round() {.passive.} =
  twice()
  step h.inner
  inc rounds
  if rounds > 3:
    echo w.hits
    quit 0

proc main() {.passive.} =
  step w                       # before the loop
  var i = 0
  while i < 3:                 # ends: a new version starts it anew
    step w
    inc i
  while true:
    round()
    inc h.seen                 # next to a machine, not a part of it
    maybeHotCodeReload()
main()
