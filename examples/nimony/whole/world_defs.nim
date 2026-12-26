import "../../../src/nim_statemodel/marks"

type
  Modes* = enum
    Off, On
  Gate* {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool = true
  World* = object
    gate: Gate
    hits*: int

proc initGate*(): Gate =
  result = Gate(mode: Off, ready: true)

func onIsReady(g: Gate): bool {.mustHold.} =
  g.ready or g.mode == Off

proc open(g: var Gate) =
  g.mode = On

proc initWorld*(): World = World(gate: initGate(), hits: 0)

proc step*(w: var World) =
  open w.gate
  inc w.hits
