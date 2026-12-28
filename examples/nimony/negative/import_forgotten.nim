import ok_importer_defs

func neverOn(g: Gate): bool = g.mode == Off

var g = initGate()
turnOn g
