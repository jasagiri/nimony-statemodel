import std/[syncio, rawthreads]
import world_defs

var shared = initWorld()

proc work(p: pointer) {.nimcall.} =
  {.cast(assumeSync).}:
    step shared

proc main() {.raises.} =
  var t: RawThread
  create(t, work, nil)
  join t
try: main()
except: quit 1
