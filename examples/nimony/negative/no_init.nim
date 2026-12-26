type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes

proc open(g: var Gate) =
  g.mode = On
