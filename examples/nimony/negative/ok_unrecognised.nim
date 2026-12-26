import std/syncio

type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool

proc initGate(): Gate =
  result = Gate(mode: Off, ready: true)

proc turnOn(g: var Gate) =
  case g.mode
  of Off:
    g.mode = On
  else:
    discard

proc isReady(g: var Gate): bool =
  g.ready

proc touch(g: var Gate) =
  discard

var g = initGate()
turnOn(g)
echo "ok_unrecognised"
