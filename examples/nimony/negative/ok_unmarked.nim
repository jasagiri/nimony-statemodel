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

func offOrOn(g: Gate): bool {.mustHold.} =
  g.mode == Off or g.mode == On

# none of these is a rule: other modules read the first, and this one calls the others
func isReady*(g: Gate): bool = g.ready

func isOn(g: Gate): bool = g.mode == On

func isOff(g: Gate): bool = g.mode == Off

func isShut(g: Gate): bool = not g.ready

template idle*(g: Gate): bool = isOff(g)

func changed(a, b: Gate): bool = a.mode != b.mode

proc open(g: var Gate) =
  g.mode = On

proc close(g: var Gate) =
  g.ready = false

var g = initGate()
let shut = isShut
open g
if isOn(g) and not shut(g): echo "ok_unmarked"
