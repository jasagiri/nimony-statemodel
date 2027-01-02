{.feature: "assumeSync".}   # this hides the missing lock from nimony
import std/[syncio, rawthreads]
import world_defs

var shared = initWorld()

proc work(p: pointer) {.nimcall.} = step shared

proc main() {.raises.} =
  var t: RawThread
  create(t, work, nil)
  join t
try: main()
except: quit 1
