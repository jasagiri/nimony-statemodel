import std/[syncio, rawthreads]
import world_defs
import outer_defs

proc work(p: pointer) {.nimcall.} =
  discard

proc main() {.raises.} =
  var o = initOuter()
  var t: RawThread
  create(t, work, addr o)
  join t
try: main()
except: quit 1
