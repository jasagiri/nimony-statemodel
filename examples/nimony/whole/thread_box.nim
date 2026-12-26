import std/[syncio, rawthreads]
import world_defs
import outer_defs

proc work(p: pointer) {.nimcall.} =
  discard

proc main() {.raises.} =
  var b = Box[World](inner: initWorld())
  var t: RawThread
  create(t, work, addr b)
  join t
try: main()
except: quit 1
