import std/[unittest, strutils, os]
import nim_statemodel
import ../../examples/reservation/reservation_models
import support_light

const golden = currentSourcePath().parentDir.parentDir / "golden"

suite "TLA+ module":
  # SPEC: SM-4
  test "Given the buggy reservation, When written, Then the module equals the golden file":
    let r = toTla(buggyReservation())
    check r.ok
    check r.text == readFile(golden / "ReservationBuggy.tla")

  # SPEC: SM-4
  test "Given the fixed reservation, When written, Then the confirm guard needs Held":
    let r = toTla(fixedReservation())
    check r.ok
    check r.text == readFile(golden / "ReservationFixed.tla")

  # SPEC: SM-4
  test "Given a range variable and arithmetic, When written, Then Naturals is extended and FiniteSets is not":
    let r = toTla(lightModel())
    check r.ok
    check "EXTENDS Naturals\n" in r.text
    check "FiniteSets" notin r.text
    check "    /\\ t \\in 0..2\n" in r.text
    check "    /\\ t' = t + 1\n" in r.text
    check "    /\\ UNCHANGED <<light>>\n" in r.text

  # SPEC: SM-4
  test "Given an invariant that counts, When written, Then FiniteSets is extended and the invariant is defined":
    var m = fixedReservation()
    m.invariants.add Invariant(name: "AtMostOneConfirmedIr",
      body: le(count("u", "Users", eq(at("status", param("u")), lit("Confirmed"))), num(1)))
    let r = toTla(m)
    check r.ok
    check "EXTENDS Naturals, FiniteSets\n" in r.text
    check "AtMostOneConfirmedIr ==\n    Cardinality({u \\in Users : status[u] = \"Confirmed\"}) <= 1\n" in r.text

  # SPEC: SM-4
  test "Given a transition without a guard or update, When written, Then it keeps every variable":
    var m = lightModel()
    m.transitions = @[Transition(name: "Idle")]
    let r = toTla(m)
    check r.ok
    check "Idle ==\n    /\\ UNCHANGED <<light, t>>\n" in r.text

  # SPEC: SM-4
  test "Given a model without transitions, When written, Then Next is FALSE":
    var m = lightModel()
    m.transitions = @[]
    let r = toTla(m)
    check r.ok
    check "Next == FALSE\n" in r.text
