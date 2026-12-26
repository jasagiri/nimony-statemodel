import ok_importer_defs
import "../../../src/nim_statemodel/marks"

func neverOn(g: Gate): bool {.mustHold.} =
  g.mode == Off

var g = initGate()
turnOn g
