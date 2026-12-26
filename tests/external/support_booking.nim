## Two versions of a booking, both correct on their own. Not a test file.
import std/options
import nim_statemodel

func status(name: string): Expr = at("status", param(name))

func booking*(): Model =
  ## The slot is taken as soon as somebody holds it.
  Model(
    name: "Booking",
    constants: @[ConstSet(name: "Users", elems: @["A", "B"])],
    vars: @[StateVar(name: "status", domain: enumDomain(@["None", "Held", "Confirmed"]), indexedBy: "Users"),
            StateVar(name: "slotFree", domain: boolDomain())],
    init: @[VarInit(varName: "status", value: lit("None")), VarInit(varName: "slotFree", value: tru())],
    transitions: @[
      Transition(name: "Hold", params: @[Param(name: "u", setName: "Users")],
                 guard: some(conj(eq(stateVar("slotFree"), tru()), eq(status("u"), lit("None")))),
                 updates: @[assignAt("status", param("u"), lit("Held")), assign("slotFree", fls())]),
      Transition(name: "Pay", params: @[Param(name: "u", setName: "Users")],
                 guard: some(eq(status("u"), lit("Held"))),
                 updates: @[assignAt("status", param("u"), lit("Confirmed"))])],
    invariants: @[Invariant(name: "OnePays",
      body: le(count("u", "Users", eq(status("u"), lit("Confirmed"))), num(1)))])

func overbooking*(): Model =
  ## Everybody may hold, and the first to pay gets the slot, which the new field sold says.
  ## Started afresh this is right. A program that has already sold the slot gets the new
  ## field with the value false.
  result = booking()
  result.vars.add StateVar(name: "sold", domain: boolDomain())
  result.init.add VarInit(varName: "sold", value: fls())
  result.transitions[0].guard = some(eq(status("u"), lit("None")))
  result.transitions[1].guard = some(conj(eq(status("u"), lit("Held")), eq(stateVar("sold"), fls())))
  result.transitions[1].updates.add assign("sold", tru())

const steps* = @["hold(Users)", "pay(Users)"]
