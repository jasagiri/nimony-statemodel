import std/[unittest, strutils]
import nim_statemodel
import ../../examples/reservation/reservation_models
import support_light

suite "Next coverage":
  # SPEC: SM-6
  test "Given the generated module, When counted, Then every transition has one disjunct":
    let m = buggyReservation()
    let rep = checkNextCoverage(m, toTla(m).text)
    check rep.ok
    check rep.expected == 3
    check rep.found == 3
    check rep.missing.len == 0

  # SPEC: SM-6
  test "Given a module whose Next dropped one transition, When counted, Then the dropped name is reported":
    let m = buggyReservation()
    var kept: seq[string]
    for line in toTla(m).text.splitLines:
      if "Expire(u)" notin line or "==" in line: kept.add line
    let rep = checkNextCoverage(m, kept.join("\n"))
    check not rep.ok
    check rep.expected == 3
    check rep.found == 2
    check rep.missing == @["Expire"]

  # SPEC: SM-6
  test "Given a Next that repeats a transition, When counted, Then the extra disjunct is reported":
    let m = buggyReservation()
    let text = toTla(m).text.replace(
      "    \\/ \\E u \\in Users : Expire(u)\n",
      "    \\/ \\E u \\in Users : Expire(u)\n    \\/ \\E u \\in Users : Expire(u)\n")
    let rep = checkNextCoverage(m, text)
    check not rep.ok
    check rep.found == 4
    check rep.extra == @["Expire"]

  # SPEC: SM-6
  test "Given transitions with and without parameters, When counted, Then names are read from both forms":
    let m = lightModel()
    let rep = checkNextCoverage(m, toTla(m).text)
    check rep.ok
    check rep.found == 3

  # SPEC: SM-6
  test "Given a model without transitions, When counted, Then both counts are zero":
    var m = lightModel()
    m.transitions = @[]
    let rep = checkNextCoverage(m, toTla(m).text)
    check rep.ok
    check rep.found == 0
