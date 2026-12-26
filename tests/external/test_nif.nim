import std/[unittest, strutils, os]
import nim_statemodel
import ../../examples/reservation/reservation_models
import support_light

const golden = currentSourcePath().parentDir.parentDir / "golden"
const propsDir = currentSourcePath().parentDir.parentDir.parentDir / "examples" / "reservation" / "props"

proc nifOf(m: Model): Rendered =
  toNif(m, readProps(m, readFile(propsDir / (m.name & "_props.tla"))).invariants)

suite "tlanif specification":
  # SPEC: NF-1
  test "Given the buggy reservation, When written, Then the specification equals the golden file":
    let r = nifOf(buggyReservation())
    check r.ok
    check r.text == readFile(golden / "ReservationBuggy.nif")

  # SPEC: NF-1
  test "Given the fixed reservation, When written, Then the specification equals the golden file":
    let r = nifOf(fixedReservation())
    check r.ok
    check r.text == readFile(golden / "ReservationFixed.nif")

  # SPEC: NF-4
  test "Given enum values, When written, Then they are model values of one pool and no string is written":
    let r = nifOf(fixedReservation())
    check "(constants :Users.0. :Atoms_.0.)" in r.text
    check "(models Atoms_.0. :s_None.0. :s_Held.0. :s_Confirmed.0.)" in r.text
    check "\"" notin r.text

  # SPEC: NF-4
  test "Given an invariant named like the final check, When written, Then the collision is reported and nothing is written":
    var m = fixedReservation()
    m.propsInvariants = @[]
    m.invariants.add Invariant(name: "CheckAll", body: tru())
    let r = toNif(m, @[])
    check not r.ok
    check "collides" in r.problems[0]
    check r.text.len == 0

  # SPEC: NF-5
  test "Given an indexed variable, When written, Then TypeOK checks each index and no function set is written":
    let r = nifOf(fixedReservation())
    check "(forall :i_.0 Users.0." in r.text
    check "(in (apply status.0. i_.0) (set s_None.0. s_Held.0. s_Confirmed.0.))" in r.text
    check "(in slotFree.0. (bool))" in r.text

  # SPEC: NF-5
  test "Given a range variable, When written, Then its domain is a range":
    let r = toNif(lightModel(), @[])
    check r.ok
    check "(in t.0. (range 0 2))" in r.text

  # SPEC: NF-6
  test "Given invariants of the model and of the props file, When written, Then one check covers all of them and ends the file":
    var m = fixedReservation()
    m.invariants.add Invariant(name: "SlotIsBool", body: eq(stateVar("slotFree"), stateVar("slotFree")))
    let r = nifOf(m)
    check r.ok
    check "(def :CheckAll.0. (and TypeOK.0. SlotIsBool.0. AtMostOneConfirmed.0.))" in r.text
    check r.text.endsWith("  (check CheckAll.0.)\n)\n")
    check r.text.count("(check ") == 1

  # SPEC: NF-6
  test "Given only TypeOK, When written, Then the check still names a definition":
    let r = toNif(lightModel(), @[])
    check "(def :CheckAll.0. TypeOK.0.)" in r.text
    check r.text.endsWith("  (check CheckAll.0.)\n)\n")

  # SPEC: NF-7
  test "Given three transitions with a parameter, When written, Then each is a definition with an exists and Next is their disjunction":
    let r = nifOf(fixedReservation())
    for n in ["Hold", "Expire", "PaymentNotify"]:
      check "(def :" & n & ".0." in r.text
    check "(def :Next.0. (or Hold.0. Expire.0. PaymentNotify.0.))" in r.text
    check r.text.count("(exists :u.0 Users.0.") == 3
    check "(unchanged slotFree.0.)" in r.text

  # SPEC: NF-7
  test "Given a transition without guard or update, When written, Then it keeps every variable":
    var m = lightModel()
    m.transitions = @[Transition(name: "Idle")]
    let r = toNif(m, @[])
    check "(def :Idle.0. (unchanged light.0. t.0.))" in r.text
    check "(def :Next.0. Idle.0.)" in r.text

  # SPEC: NF-7
  test "Given a model without transitions, When written, Then Next is false":
    var m = lightModel()
    m.transitions = @[]
    let r = toNif(m, @[])
    check "(def :Next.0. (false))" in r.text

  # SPEC: NF-3
  test "Given a hand-written invariant that nothing defines, When written, Then it is reported":
    let r = toNif(fixedReservation(), @[])
    check not r.ok
    check "'AtMostOneConfirmed'" in r.problems[0]

  # SPEC: NF-2
  test "Given the props text, When planned, Then the specification is the fourth file":
    let m = fixedReservation()
    let p = planModelFiles(m, readFile(propsDir / "ReservationFixed_props.tla"))
    check p.problems.len == 0
    check p.nifProblems.len == 0
    check p.files.len == 6
    check p.files[3].name == "ReservationFixed.nif"
    check p.files[3].text == readFile(golden / "ReservationFixed.nif")
    check not p.files[3].keepIfExists

  # SPEC: NF-9
  test "Given a model with invariants, When planned, Then TypeOK and each invariant have a file that equals the golden":
    for m in [buggyReservation(), fixedReservation()]:
      let p = planModelFiles(m, readFile(propsDir / (m.name & "_props.tla")))
      check p.nifProblems.len == 0
      var names: seq[string] = @[]
      for f in p.files:
        if f.name.endsWith(".nif"):
          names.add f.name
          check f.text == readFile(golden / f.name)
      check names == @[m.name & ".nif", m.name & ".TypeOK.nif", m.name & ".AtMostOneConfirmed.nif"]

  # SPEC: NF-9
  test "Given a file of one invariant, When read, Then it checks that invariant and TypeOK and defines no other":
    let m = fixedReservation()
    let p = planModelFiles(m, readFile(propsDir / "ReservationFixed_props.tla"))
    for f in p.files:
      if f.name == "ReservationFixed.AtMostOneConfirmed.nif":
        check "(def :CheckAll.0. (and TypeOK.0. AtMostOneConfirmed.0.))" in f.text
        check f.text.endsWith("  (check CheckAll.0.)\n)\n")
      if f.name == "ReservationFixed.TypeOK.nif":
        check "(def :CheckAll.0. TypeOK.0.)" in f.text
        check "AtMostOneConfirmed" notin f.text

  # SPEC: NF-9
  test "Given a name that is no invariant, When written for it, Then it is reported":
    let m = fixedReservation()
    let r = toNif(m, readProps(m, readFile(propsDir / "ReservationFixed_props.tla")).invariants, "Nope")
    check not r.ok
    check "'Nope'" in r.problems[0]

  # SPEC: NF-2
  test "Given no props text, When planned, Then the other files are listed and the reason is given":
    let p = planModelFiles(fixedReservation())
    check p.problems.len == 0
    check p.files.len == 3
    check p.nifProblems.len == 1
    check "not defined in the props file" in p.nifProblems[0]

  # SPEC: NF-2
  test "Given a props invariant outside the read subset, When planned, Then the module is still planned and the construct is named":
    let p = planModelFiles(fixedReservation(), "AtMostOneConfirmed ==\n    CHOOSE x \\in Users : TRUE\n")
    check p.problems.len == 0
    check p.files.len == 3
    check p.nifProblems.len > 0
    check "AtMostOneConfirmed" in p.nifProblems[0]
