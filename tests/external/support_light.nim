## A scalar-variable fixture: a light with a counter. Not a test file.
import nim_statemodel

func lightModel*(): Model =
  Model(
    name: "Light",
    vars: @[
      StateVar(name: "light", domain: enumDomain(@["Red", "Green"])),
      StateVar(name: "t", domain: rangeDomain(0, 2))],
    init: @[VarInit(varName: "light", value: lit("Red")),
            VarInit(varName: "t", value: num(0))],
    transitions: @[
      Transition(name: "Go",
                 guard: some(eq(stateVar("light"), lit("Red"))),
                 updates: @[assign("light", lit("Green"))]),
      Transition(name: "Stop",
                 guard: some(conj(eq(stateVar("light"), lit("Green")),
                                  ge(stateVar("t"), num(1)))),
                 updates: @[assign("light", lit("Red")), assign("t", num(0))]),
      Transition(name: "Tick",
                 guard: some(lt(stateVar("t"), num(2))),
                 updates: @[assign("t", plus(stateVar("t"), num(1)))])])
