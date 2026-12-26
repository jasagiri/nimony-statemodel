import std/[syncio, assertions, locks, rawthreads]
import "../../../src/nim_statemodel/marks"

type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool = true

proc initGate(): Gate =
  result = Gate(mode: Off, ready: true)

func onIsReady(g: Gate): bool {.mustHold.} =
  g.ready or g.mode == Off

proc open(g: var Gate) =
  g.mode = On

var
  g = initGate()
  guard = default(Lock)
initLock guard

proc work(arg: pointer) {.nimcall.} =
  withLock guard:
    {.cast(assumeSync).}:
      open g

proc main() {.raises.} =
  var a, b: RawThread
  create(a, work, nil)
  create(b, work, nil)
  join a
  join b
try: main()
except: quit 1
withLock guard:
  {.cast(assumeSync).}:
    doAssert g.mode == On
echo "ok_threads"
