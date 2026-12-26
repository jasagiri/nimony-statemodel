import std/syncio

proc paramless(): bool = true

type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool

proc initGate(): Gate =
  result = Gate(mode: Off, ready: true)
  result.ready = paramless()

proc open(g: var Gate) =
  g.mode = On
