## The built-in explorer.
import std/[unittest, options, strutils]
import nim_statemodel
import support_booking, support_light

suite "explore":
  # SPEC: EX-1
  test "Given a correct model, When explored, Then every state is visited once":
    let ex = explore(booking())
    check ex.problems.len == 0
    check ex.finished
    check ex.violated == ""
    # nobody, or one of two users who holds or has paid
    check ex.states.len == 5
    check ex.states[0].trail == "Init"

  # SPEC: EX-1
  test "Given a counter, When explored, Then arithmetic and comparisons count":
    # light x t, except (Green, 0) -> all reachable: Go keeps t
    check explore(lightModel()).states.len == 6

  # SPEC: EX-2
  test "Given a payment without a hold, When explored, Then the shortest way to two payments is told":
    var m = booking()
    m.transitions[1].guard = none[Expr]()
    let ex = explore(m)
    check ex.violated == "OnePays"
    check not ex.finished
    check ex.witness.trail == "Init, Pay(A), Pay(B)"
    check stateText(m, initLayout(m), ex.witness.cells) == "status[A]=Confirmed status[B]=Confirmed slotFree=true"

  # SPEC: EX-3
  test "Given a value that leaves its range, When explored, Then TypeOK is violated":
    var m = lightModel()
    m.transitions[2].guard = none[Expr]()
    let ex = explore(m)
    check ex.violated == "TypeOK"
    check ex.witness.trail == "Init, Tick, Tick, Tick"

  # SPEC: EX-4
  test "Given more states than the limit, When explored, Then it is a problem and not a result":
    let ex = explore(booking(), 3)
    check ex.problems == @["more than 3 states"]
    check not ex.finished

  # SPEC: EX-4
  test "Given an invariant written in TLA+, When explored, Then it is a problem and not skipped":
    var m = booking()
    m.propsInvariants = @["Mine"]
    check "'Mine' is written in TLA+" in explore(m).problems[0]

  # SPEC: EX-5
  test "Given free initial values and a condition, When explored, Then exactly those are starts":
    var m = booking()
    m.init = @[anyValue("status"), anyValue("slotFree")]
    m.initWhere = some(conj(eq(stateVar("slotFree"), fls()),
                            le(count("u", "Users", eq(at("status", param("u")), lit("None"))), num(0))))
    m.invariants = @[]
    m.transitions = @[]
    check explore(m).states.len == 4

  # SPEC: EX-6
  test "Given an update of all elements and a case distinction, When explored, Then the old values are read":
    var m = booking()
    m.invariants = @[]
    let i = param("i")
    m.transitions = @[Transition(name: "Shift", updates: @[
      assignEach("status", @["i"], ifElse(eq(at("status", i), lit("None")), lit("Held"), lit("None")))])]
    let ex = explore(m)
    check ex.states.len == 2
    check stateText(m, initLayout(m), ex.states[1].cells).startsWith "status[A]=Held status[B]=Held"
