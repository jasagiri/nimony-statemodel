import std/[unittest, os, strutils]
import nim_statemodel
import ../../examples/reservation/reservation_models
import support_light

const golden = currentSourcePath().parentDir.parentDir / "golden"

suite "TLC configuration":
  # SPEC: SM-5
  test "Given the reservation models, When written, Then the cfg equals the golden file":
    for m in [buggyReservation(), fixedReservation()]:
      let r = toCfg(m)
      check r.ok
      check r.text == readFile(golden / (m.name & ".cfg"))

  # SPEC: SM-5
  test "Given generated and hand-written invariants, When written, Then all names are listed in that order":
    var m = fixedReservation()
    m.invariants.add Invariant(name: "FromModel", body: tru())
    let r = toCfg(m)
    check r.ok
    check r.text == "SPECIFICATION Spec\nCONSTANTS\n    Users = {A, B}\n" &
      "INVARIANT TypeOK\nINVARIANT FromModel\nINVARIANT AtMostOneConfirmed\n" &
      "CHECK_DEADLOCK FALSE\n"

  # SPEC: SM-5
  test "Given a model that opts into the deadlock check, When written, Then CHECK_DEADLOCK is absent":
    var m = fixedReservation()
    m.checkDeadlock = true
    check "CHECK_DEADLOCK" notin toCfg(m).text

  # SPEC: SM-5
  test "Given a model without constants, When written, Then the CONSTANTS section is absent":
    check toCfg(lightModel()).text ==
      "SPECIFICATION Spec\nINVARIANT TypeOK\nCHECK_DEADLOCK FALSE\n"
