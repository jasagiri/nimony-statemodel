type
  Modes* = enum
    Off, On
  Gate* {.plugin: "../../../plugins/nimony/statechart".} = object
    mode*: Modes

proc initGate*(): Gate =
  result = Gate(mode: Off)

proc turnOn*(g: var Gate) =
  case g.mode
  of Off:
    g.mode = On
  else:
    discard
