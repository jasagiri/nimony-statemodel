{.feature: "assumeSync".}
import std/[syncio, rawthreads]
import world_defs

type
  Base = ref object of RootObj
    id: int
  Heir = ref object of Base
    w: World

let shared: Base = Heir(id: 1, w: initWorld())

proc work(p: pointer) {.nimcall.} =
  if shared of Heir: step Heir(shared).w

proc main() {.raises.} =
  var t: RawThread
  create(t, work, nil)
  join t
try: main()
except: quit 1
