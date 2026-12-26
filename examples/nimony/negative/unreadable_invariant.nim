import std/syncio
import "../../../src/nim_statemodel/marks"

type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool = true

proc initGate(): Gate =
  result = Gate(mode: Off, ready: true)

func helper(g: Gate): bool = g.ready

func fine(g: Gate): bool {.mustHold.} =
  helper(g)

proc open(g: var Gate) =
  g.mode = On
