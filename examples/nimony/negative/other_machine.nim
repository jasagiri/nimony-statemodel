import std/syncio

type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool

proc initGate(): Gate =
  result = Gate(mode: Off, ready: true)

var spare = initGate()

proc open(g: var Gate) =
  g.mode = On
  spare.ready = false
