type
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    count: int

proc initGate(): Gate =
  result = Gate(count: 0)
