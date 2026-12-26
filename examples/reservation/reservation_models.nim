## Meeting-room reservation example: one slot, users A and B.
## Held means a tentative hold, Confirmed means the payment arrived.
import nim_statemodel

func reservationModel*(name: string, confirmNeedsHeld: bool): Model =
  let u = param("u")
  let statusOfU = at("status", u)
  let confirmGuard =
    if confirmNeedsHeld: some(eq(statusOfU, lit("Held")))
    else: none[Expr]()
  Model(
    name: name,
    constants: @[ConstSet(name: "Users", elems: @["A", "B"])],
    vars: @[
      StateVar(name: "status",
               domain: enumDomain(@["None", "Held", "Confirmed"]),
               indexedBy: "Users"),
      StateVar(name: "slotFree", domain: boolDomain(), indexedBy: "")],
    init: @[
      VarInit(varName: "status", value: lit("None")),
      VarInit(varName: "slotFree", value: tru())],
    transitions: @[
      Transition(
        name: "Hold",
        params: @[Param(name: "u", setName: "Users")],
        guard: some(conj(eq(stateVar("slotFree"), tru()),
                         eq(statusOfU, lit("None")))),
        updates: @[assignAt("status", u, lit("Held")),
                   assign("slotFree", fls())]),
      Transition(
        name: "Expire",
        params: @[Param(name: "u", setName: "Users")],
        guard: some(eq(statusOfU, lit("Held"))),
        updates: @[assignAt("status", u, lit("None")),
                   assign("slotFree", tru())]),
      Transition(
        name: "PaymentNotify",
        params: @[Param(name: "u", setName: "Users")],
        guard: confirmGuard,
        updates: @[assignAt("status", u, lit("Confirmed"))])],
    propsInvariants: @["AtMostOneConfirmed"])

func buggyReservation*(): Model = reservationModel("ReservationBuggy", false)
func fixedReservation*(): Model = reservationModel("ReservationFixed", true)
