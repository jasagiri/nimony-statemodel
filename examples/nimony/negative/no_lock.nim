import std/[syncio, rawthreads]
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

var g = initGate()

proc work(arg: pointer) {.nimcall.} =
  {.cast(assumeSync).}:
    open g
work(nil)
