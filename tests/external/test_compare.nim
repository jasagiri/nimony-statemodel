## Do two models do the same?
import std/[unittest, options, strutils]
import nim_statemodel
import support_booking

func movesOf(m: Model, acts: seq[string] = @[]): Moves =
  var problem = ""
  result = movesOf(m, problem, acts)
  doAssert problem.len == 0, problem

func expiring(paidToo: bool): Model =
  result = booking()
  let held = eq(at("status", param("u")), lit("Held"))
  result.transitions.add Transition(name: "Expire", params: @[Param(name: "u", setName: "Users")],
    guard: some(if paidToo: neq(at("status", param("u")), lit("None")) else: held),
    updates: @[assignAt("status", param("u"), lit("None")), assign("slotFree", tru())])

suite "comparing two models":
  # SPEC: GM-5
  test "Given the same model twice, When compared, Then they are the same":
    check difference(movesOf(expiring(false)), movesOf(expiring(false))).same

  # SPEC: GM-5
  test "Given code that also cancels what is paid, When compared, Then the shortest way there is told":
    let d = difference(movesOf(expiring(false)), movesOf(expiring(true)))
    check not d.same
    check d.path == @["Hold(A)", "Pay(A)"]
    check d.step == "Expire(A)"
    check d.state == "status[A]=Confirmed status[B]=None slotFree=false"
    check d.wanted.len == 0                      # nothing changes
    check d.found == @["status[A]=None status[B]=None slotFree=true"]
    let back = difference(movesOf(expiring(true)), movesOf(expiring(false)))
    check back.found.len == 0 and back.wanted == d.found and back.path == d.path

  # SPEC: GM-5
  test "Given code with an act more, When compared, Then the first state in which it does something is told":
    var m = booking()
    m.transitions.add Transition(name: "GiveAway", params: @[Param(name: "u", setName: "Users")],
      guard: some(eq(at("status", param("u")), lit("None"))), updates: @[assignAt("status", param("u"), lit("Confirmed"))])
    m.invariants = @[]
    let d = difference(movesOf(booking()), movesOf(m))
    check d.path.len == 0
    check d.step == "GiveAway(A)"

  # SPEC: GM-5
  test "Given an act written as two rules and names in another style, When compared, Then only what happens counts":
    var m = expiring(false)
    let pay = m.transitions[1]
    m.transitions[1].name = "pay2"
    m.transitions[1].guard = some(conj(pay.guard.get, eq(stateVar("slotFree"), fls())))
    m.transitions.add pay
    m.transitions[^1].guard = some(conj(pay.guard.get, eq(stateVar("slotFree"), tru())))
    # an act that is allowed and changes nothing is no difference either
    m.transitions.add Transition(name: "Look", params: @[], guard: none(Expr), updates: @[])
    check difference(movesOf(expiring(false)), movesOf(m, @["hold", "pay", "ex_pire", "pay", "look"])).same

  # SPEC: GM-5
  test "Given the fields and elements in another order, When compared, Then that is no difference":
    var m = expiring(false)
    swap(m.vars[0], m.vars[1])
    m.constants[0].elems = @["B", "A"]
    check difference(movesOf(expiring(false)), movesOf(m)).same

  # SPEC: GM-5
  test "Given another beginning, When compared, Then that is the difference":
    var m = booking()
    m.init[1].value = fls()
    let d = difference(movesOf(booking()), movesOf(m))
    check not d.same and d.step.len == 0
    check d.wanted == @["status[A]=None status[B]=None slotFree=true"]
    check d.found == @["status[A]=None status[B]=None slotFree=false"]

  # SPEC: GM-5
  test "Given other fields, When compared, Then no state is the same":
    check difference(movesOf(booking()), movesOf(overbooking())).unlike == "'sold' is only in the second"
    check difference(movesOf(overbooking()), movesOf(booking())).unlike == "'sold' is only in the first"

  # SPEC: GM-5
  test "Given the moves as text, When read, Then they are the same, and a text that was cut short is a problem":
    let a = movesOf(expiring(true))
    var problem = ""
    check difference(a, parseMoves(toText(a), problem)).same
    check problem == ""
    let whole = toText(a)
    for cut in [whole[0 ..< whole.len - 5], "", whole.replace("move 0 ", "move 99999 "), whole & "x"]:
      discard parseMoves(cut, problem)
      check problem != ""

  # SPEC: GM-5
  test "Given a model that cannot be looked at as a whole, When its moves are asked for, Then that is a problem":
    var problem = ""
    discard movesOf(booking(), problem, limit = 3)
    check "more than 3 states" in problem
    var m = booking()
    m.transitions[0].guard = none(Expr)
    discard movesOf(m, problem)
    check problem == "'OnePays' does not always hold: Init, Hold(A), Hold(B), Pay(A), Pay(B)"
