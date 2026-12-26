import std/[syncio, rawthreads]
import world_defs

type Node = ref object
  w: World

proc work(p: pointer) {.nimcall.} =
  discard

proc main() {.raises.} =
  let n = Node(w: initWorld())
  var t: RawThread
  # the cast is what is tested: a thread gets nothing but a pointer
  create(t, work, cast[pointer](n))
  join t
try: main()
except: quit 1
