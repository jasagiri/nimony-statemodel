import std/[syncio, locks, rawthreads]
import world_defs, outer_defs

type Node = ref object
  w: World
  next: nil Node

var
  guard: Lock
  shared = initWorld()

proc local() =
  var all: seq[World] = @[]
  all.add initWorld()
  let n = Node(w: initWorld(), next: nil)
  step n.w
  for i in 0 ..< all.len: step all[i]
  var o = initOuter()
  step o.worlds[1]
  var b = Box[World](inner: initWorld())
  step b.inner
  var hits = n.w.hits + all[0].hits + o.worlds[1].hits + b.inner.hits
  let p = addr hits
  p[] = p[] + 1
  echo hits

proc work(p: pointer) {.nimcall.} =
  {.cast(assumeSync).}:
    withLock guard: step shared

proc main() {.raises.} =
  var t: RawThread
  create(t, work, nil)
  join t

initLock guard
local()
try: main()
except: quit 1
withLock guard:
  {.cast(assumeSync).}:
    echo shared.hits
