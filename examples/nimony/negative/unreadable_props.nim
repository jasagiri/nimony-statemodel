import std/syncio

type
  Modes = enum
    Off, On
  Latch {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool

proc initLatch(): Latch =
  result = Latch(mode: Off, ready: true)

proc open(l: var Latch) =
  l.mode = On
