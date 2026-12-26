import std/syncio
import "../../../src/nim_statemodel/marks"

type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    tries: range[0..3]

proc initGate(): Gate =
  result = Gate(tries: 0)

func fewTries(g: Gate): bool {.mustHold.} =
  g.tries <= 2

proc fail(g: var Gate) =
  if g.tries < 3: inc g.tries
