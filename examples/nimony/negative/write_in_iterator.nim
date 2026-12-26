import std/syncio

type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool

proc initGate(): Gate =
  result = Gate(mode: Off, ready: true)

iterator each(g: var Gate): int =
  g.ready = false
  yield 1

proc open(g: var Gate) =
  g.mode = On
