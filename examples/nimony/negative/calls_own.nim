import std/syncio

type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool

proc initGate(): Gate =
  result = Gate(mode: Off, ready: true)

proc close(g: var Gate) =
  g.mode = Off

proc reset(g: var Gate) =
  g.ready = true
  close(g)
