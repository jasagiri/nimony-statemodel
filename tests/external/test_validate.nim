import std/[unittest, options, strutils]
import nim_statemodel
import ../../examples/reservation/reservation_models

func hasProblem(m: Model, part: string): bool =
  for p in validate(m):
    if part in p: return true

suite "model validation":
  # SPEC: SM-1
  test "Given the reservation models, When validated, Then there are no problems":
    check validate(buggyReservation()).len == 0
    check validate(fixedReservation()).len == 0

  # SPEC: SM-1
  test "Given two transitions with one name, When validated, Then the duplicate is reported":
    var m = fixedReservation()
    m.transitions[0].name = "Expire"
    check hasProblem(m, "duplicate name 'Expire'")

  # SPEC: SM-1
  test "Given a guard naming an unknown variable, When validated, Then it is reported":
    var m = fixedReservation()
    m.transitions[0].guard = some(eq(stateVar("nope"), tru()))
    check hasProblem(m, "transition Hold: unknown state variable 'nope'")

  # SPEC: SM-1
  test "Given an update outside the domain, When validated, Then it is reported":
    var m = fixedReservation()
    m.transitions[0].updates[0].value = lit("Typo")
    check hasProblem(m, "transition Hold: value Typo is outside the domain of 'status'")

  # SPEC: SM-1
  test "Given a comparison with a value outside the domain, When validated, Then it is reported":
    var m = fixedReservation()
    m.transitions[1].guard = some(eq(at("status", param("u")), lit("Typo")))
    check hasProblem(m, "transition Expire: value Typo is outside the domain of 'status'")

  # SPEC: SM-1
  test "Given an update of an indexed variable without an index, When validated, Then it is reported":
    var m = fixedReservation()
    m.transitions[0].updates[0] = assign("status", lit("Held"))
    check hasProblem(m, "transition Hold: state variable 'status' is indexed by Users")

  # SPEC: SM-1
  test "Given a name that no parameter binds, When validated, Then it is reported":
    var m = fixedReservation()
    m.transitions[0].guard = some(eq(at("status", param("w")), lit("None")))
    check hasProblem(m, "transition Hold: unbound name 'w'")

  # SPEC: SM-1
  test "Given a parameter over an unknown set, When validated, Then it is reported":
    var m = fixedReservation()
    m.transitions[0].params[0].setName = "Rooms"
    check hasProblem(m, "transition Hold: parameter u ranges over unknown set 'Rooms'")

  # SPEC: SM-1
  test "Given a variable without an initial value, When validated, Then it is reported":
    var m = fixedReservation()
    m.init.setLen(1)
    check hasProblem(m, "state variable 'slotFree' has no initial value")

  # SPEC: SM-1
  test "Given an invalid model, When written in any format, Then no text is produced":
    var m = fixedReservation()
    m.transitions[0].name = "Expire"
    for r in [toTla(m), toCfg(m), toMermaid(m)]:
      check not r.ok
      check r.text.len == 0
      check r.problems.len > 0
