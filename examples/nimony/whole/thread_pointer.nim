import std/[syncio, rawthreads]
import world_defs

proc work(p: pointer) {.nimcall.} =
  # the cast is what is tested: a thread gets nothing but a pointer
  step cast[ptr World](p)[]

proc main() {.raises.} =
  var w = initWorld()
  var t: RawThread
  create(t, work, addr w)
  join t
try: main()
except: quit 1
