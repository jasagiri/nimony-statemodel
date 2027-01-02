{.feature: "assumeSync".}
import std/[syncio, rawthreads]
import world_defs

type Node = ref object
  w: World

proc stepper(): proc () {.closure.} =
  let n = Node(w: initWorld())
  result = proc () {.closure.} = step n.w

let visit = stepper()

proc work(p: pointer) {.nimcall.} = visit()

proc main() {.raises.} =
  var t: RawThread
  create(t, work, nil)
  join t
try: main()
except: quit 1
