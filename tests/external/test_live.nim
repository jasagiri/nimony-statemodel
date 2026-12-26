## May a new version take over from a program that runs?
import std/[unittest, options, strutils, sequtils]
import nim_statemodel
import support_booking

func running(m = booking(), s = steps): Running = takeover(idle(), m, s).next

func says(t: Takeover, part: string): bool = t.problems.anyIt(part in it)

suite "taking over from a running program":
  # SPEC: LV-1
  test "Given two versions that are both right, When the second takes over, Then a state only the first could reach breaks it":
    check takeover(idle(), booking(), steps).problems.len == 0
    check takeover(idle(), overbooking(), steps).problems.len == 0
    let t = takeover(running(), overbooking(), steps)
    check t.problems == @["the running program could break 'OnePays': " &
      "Init, Hold(A), Pay(A), RELOAD, Hold(B), Pay(B) leads to " &
      "status[A]=Confirmed status[B]=Confirmed slotFree=false sold=true"]
    check not t.next.live

  # SPEC: LV-1
  test "Given a new version that respects the old field, When it takes over, Then it may, and more states are known":
    var m = overbooking()
    m.transitions[0].guard = some(conj(m.transitions[0].guard.get, eq(stateVar("slotFree"), tru())))
    let t = takeover(running(), m, steps)
    check t.problems.len == 0
    # Paid with sold = false: only a program that was reloaded can be there.
    check t.next.stateCount > takeover(idle(), m, steps).next.stateCount

  # SPEC: LV-2
  test "Given three versions, When the third takes over, Then states of the first still count":
    var second = overbooking()
    second.transitions[0].guard = some(conj(second.transitions[0].guard.get, eq(stateVar("slotFree"), tru())))
    let afterTwo = takeover(running(), second, steps)
    check afterTwo.problems.len == 0
    check takeover(running(second), overbooking(), steps).problems.len == 0   # it was started as the second
    check takeover(afterTwo.next, overbooking(), steps).says("Pay(A), RELOAD, RELOAD, Hold(B), Pay(B)")

  # SPEC: LV-3
  test "Given a stricter invariant, When the state may already violate it, Then the reload is refused":
    var m = booking()
    m.transitions = m.transitions[0 .. 0] & Transition(name: "Pay", params: m.transitions[1].params,
      guard: some(fls()), updates: m.transitions[1].updates)
    m.invariants.add Invariant(name: "NobodyPaid",
      body: forall("u", "Users", neq(at("status", param("u")), lit("Confirmed"))))
    check takeover(idle(), m, steps).problems.len == 0
    check takeover(running(), m, steps).says("break 'NobodyPaid': Init, Hold(A), Pay(A), RELOAD leads to")

  # SPEC: LV-4
  test "Given a new field that starts true, When it is taken over, Then false is considered, too":
    var m = booking()
    m.vars.add StateVar(name: "open", domain: boolDomain())
    m.init.add VarInit(varName: "open", value: tru())
    m.invariants.add Invariant(name: "Open", body: eq(stateVar("open"), tru()))
    check takeover(idle(), m, steps).problems.len == 0
    check takeover(running(), m, steps).says("break 'Open': Init, RELOAD leads to")
    # and the initial value, which a constant initializer of the global gives it
    m.invariants[^1] = Invariant(name: "Shut", body: disj(eq(stateVar("open"), fls()), eq(stateVar("slotFree"), tru())))
    m.transitions[0].updates.add assign("open", fls())
    check takeover(idle(), m, steps).problems.len == 0
    check takeover(running(), m, steps).says("break 'Shut': Init, Hold(A), RELOAD leads to")

  # SPEC: LV-5
  test "Given a changed type, When it takes over, Then the reason is named":
    var m = booking()
    m.vars[0].domain = enumDomain(@["None", "Confirmed", "Held"])
    check takeover(running(), m, steps).says("the values that 'status' had do not come first")
    m = booking()
    m.vars[0].domain = enumDomain(@["None", "Held", "Confirmed", "Late"])
    check takeover(running(), m, steps).problems.len == 0
    m = booking()
    m.constants[0].elems = @["A", "B", "C"]
    check takeover(running(), m, steps).says("the index type of 'status' changed")
    m = overbooking()
    m.vars[2].domain = rangeDomain(0, 1)
    m.init[2].value = num(0)
    m.transitions[1].guard = some(eq(at("status", param("u")), lit("Held")))
    m.transitions[1].updates = m.transitions[1].updates[0 .. 0]
    m.transitions[0].guard = booking().transitions[0].guard
    check takeover(running(m), booking(), steps).says("the field 'sold' is gone")

  # SPEC: LV-6
  test "Given a transition that is gone, When it takes over, Then it is refused, as running code can still call it":
    var m = booking()
    m.transitions.setLen 1
    check takeover(running(), m, steps[0 .. 0]).says("'pay(Users)' is gone or has another signature")
    check takeover(running(), booking(), @["hold(Users)", "pay(Users, bool)"]).says("'pay(Users)' is gone")

  # SPEC: LV-6
  test "Given a transition that does nothing any more, When it takes over, Then it may, and the next version may drop it":
    var m = booking()
    m.transitions.setLen 1
    let emptied = takeover(running(), m, steps[0 .. 0], harmless = steps[1 .. 1])
    check emptied.problems.len == 0
    check takeover(emptied.next, m, steps[0 .. 0]).problems.len == 0

  # SPEC: LV-7
  test "Given the record of a program, When written and read, Then the same decision comes out":
    var problem = ""
    let back = parseRunning(toText(running()), problem)
    check problem == ""
    check toText(back) == toText(running())
    check takeover(back, overbooking(), steps).problems == takeover(running(), overbooking(), steps).problems
    check not parseRunning(toText(idle()), problem).live
    check problem == ""

  # SPEC: LV-7
  test "Given a record that was cut short or is something else, When read, Then it is a problem":
    let whole = toText(running())
    var problem = ""
    for cut in [whole[0 ..< whole.len - 5], "", "statemodel-running 2\n", whole & "state x|y\n"]:
      discard parseRunning(cut, problem)
      check problem != ""
    # cut inside of a state line and closed again
    let states = whole.splitLines
    var bad = states[0 ..< states.len - 3]
    bad[^1] = "state Held|Init"
    let r = parseRunning(bad.join("\n") & "\nend\n", problem)
    check problem == ""
    check takeover(r, booking(), steps).says("the record of the running program is damaged")

  # SPEC: LV-8
  test "Given a version that cannot be checked, When it takes over, Then it is refused":
    var m = booking()
    check takeover(running(), m, steps, limit = 3).says("it cannot be checked: more than 3 states")
    m.propsInvariants = @["Mine"]
    check takeover(running(), m, steps).says("it cannot be checked: 'Mine' is written in TLA+")
