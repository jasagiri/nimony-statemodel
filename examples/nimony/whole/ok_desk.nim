import std/[syncio, rawthreads]
import world_defs, desk_defs

proc visit(w: var World) = step w

let desk = serve(initWorld())

proc work(p: pointer) {.nimcall.} =
  {.cast(assumeSync).}: desk.ask visit

proc main() {.raises.} =
  var t: RawThread
  create(t, work, nil)
  desk.ask visit
  join t
try: main()
except: quit 1
