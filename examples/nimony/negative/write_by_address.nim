import std/syncio

type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool

proc initGate(): Gate =
  result = Gate(mode: Off, ready: true)

proc open(g: var Gate) =
  g.mode = On

var g = initGate()
let p = addr g.ready
p[] = false
