import std/[unittest, strutils, os]
import nim_statemodel
import ../../examples/reservation/reservation_models
import support_light

const golden = currentSourcePath().parentDir.parentDir / "golden"


suite "Mermaid stateDiagram":
  # SPEC: SM-2
  test "Given the buggy reservation, When written, Then the golden diagram shows the unguarded confirm":
    let r = toMermaid(buggyReservation())
    check r.ok
    check r.text == readFile(golden / "ReservationBuggy.mmd")

  # SPEC: SM-2
  test "Given the fixed reservation, When written, Then only Held leads to Confirmed":
    let r = toMermaid(fixedReservation())
    check r.ok
    check r.text == readFile(golden / "ReservationFixed.mmd")

  # SPEC: SM-2
  test "Given a scalar enum variable, When written, Then guards become bracketed notes":
    let r = toMermaid(lightModel())
    check r.ok
    check r.text == "stateDiagram-v2\n" &
      "    [*] --> Red\n" &
      "    Red --> Green : Go\n" &
      "    Green --> Red : Stop [t >= 1]\n" &
      "    %% Tick does not change light\n"

  # SPEC: SM-3
  test "Given two enum variables, When written, Then the model is refused with the reason":
    var m = lightModel()
    m.vars.add StateVar(name: "mode", domain: enumDomain(@["Auto", "Manual"]))
    m.init.add VarInit(varName: "mode", value: lit("Auto"))
    let r = toMermaid(m)
    check not r.ok
    check r.text.len == 0
    check "exactly one enum variable" in r.problems[0]

  # SPEC: SM-3
  test "Given no enum variable, When written, Then the model is refused":
    var m = lightModel()
    m.vars.delete(0)
    m.init.delete(0)
    m.transitions.delete(0)
    m.transitions.delete(0)
    let r = toMermaid(m)
    check not r.ok
    check "exactly one enum variable" in r.problems[0]
