import std/syncio

type
  Modes = enum
    Off, On
  Users = enum
    A, B
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    held: array[Users, bool]
    ready: bool

proc initGate(): Gate =
  result = Gate(held: [false, false], ready: true)

proc open(g: var Gate) =
  g.held[A] = true
