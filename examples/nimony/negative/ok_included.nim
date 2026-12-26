import std/[syncio, assertions]
import "../../../src/nim_statemodel/marks"
type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool = true
proc initGate(): Gate =
  result = Gate(mode: Off, ready: true)
proc open(g: var Gate) =
  g.mode = On
include "invariant_defs.nim"

var g = initGate()
open g
doAssert g.ready
echo "ok_included"
