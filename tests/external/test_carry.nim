## May a new version take over when the type of the state changed?
import std/[unittest, options, strutils, sequtils]
import nim_statemodel
import support_booking

func says(t: Takeover, part: string): bool = t.problems.anyIt(part in it)
func running(m = booking(), s = steps): Running = takeover(idle(), m, s).next

func old(name: string): Expr = at("status", param(name))

func seats(): Model =
  ## The booking again, under another name: the values are called differently, and what
  ## slotFree said is now said by the field sold.
  result = overbooking()
  result.name = "Seats"
  result.vars = @[StateVar(name: "place", domain: enumDomain(@["Free", "Paid", "Held"]), indexedBy: "Users"),
                  StateVar(name: "sold", domain: boolDomain())]
  result.init = @[VarInit(varName: "place", value: lit("Free")), VarInit(varName: "sold", value: fls())]
  func place(u: string): Expr = at("place", param(u))
  result.transitions = @[
    Transition(name: "Take", params: @[Param(name: "u", setName: "Users")],
      guard: some(eq(place("u"), lit("Free"))), updates: @[assignAt("place", param("u"), lit("Held"))]),
    Transition(name: "Settle", params: @[Param(name: "u", setName: "Users")],
      guard: some(conj(eq(place("u"), lit("Held")), eq(stateVar("sold"), fls()))),
      updates: @[assignAt("place", param("u"), lit("Paid")), assign("sold", tru())])]
  result.invariants = @[Invariant(name: "OnePays",
    body: le(count("u", "Users", eq(place("u"), lit("Paid"))), num(1)))]

const seatSteps = @["take(Users)", "settle(Users)"]

func places(): Update =
  assignEach("place", @["x"], ifElse(eq(old("x"), lit("Confirmed")), lit("Paid"),
    ifElse(eq(old("x"), lit("Held")), lit("Held"), lit("Free"))))

func somebodyPaid(): Expr = exists("u", "Users", eq(old("u"), lit("Confirmed")))

func right(): Conversion = Conversion(source: booking(), values: @[places(), assign("sold", somebodyPaid())])
func forgetful(): Conversion = Conversion(source: booking(), values: @[places(), assign("sold", fls())])

suite "taking over with a conversion":
  # SPEC: MG-1
  test "Given another type with other values, When the conversion keeps the meaning, Then it may take over":
    check takeover(idle(), seats(), seatSteps).problems.len == 0
    let t = takeover(running(), seats(), seatSteps, conversions = @[right()])
    check t.problems == newSeq[string]()
    check t.next.machine == "Seats"
    check t.next.replaces == "Booking"

  # SPEC: MG-1
  # SPEC: MG-4
  test "Given a conversion that forgets the sale, When it takes over, Then the whole way to the second sale is told":
    let t = takeover(running(), seats(), seatSteps, conversions = @[forgetful()])
    check t.problems == @["the running program could break 'OnePays': Init, Hold(A), Pay(A), RELOAD " &
      "(now place[A]=Paid place[B]=Free sold=false), Take(B), Settle(B) leads to " &
      "place[A]=Paid place[B]=Paid sold=true"]
    check not t.next.live

  # SPEC: MG-1
  test "Given an element more in the index type, When the conversion fills it, Then it may take over":
    var m = booking()
    m.name = "Three"
    m.constants = @[ConstSet(name: "Guests", elems: @["A", "B", "C"])]
    m.vars[0].indexedBy = "Guests"
    for t in m.transitions.mitems: t.params[0].setName = "Guests"
    m.invariants[0].body = le(count("u", "Guests", eq(old("u"), lit("Confirmed"))), num(1))
    let given = Conversion(source: booking(), values: @[
      assignAt("status", lit("A"), at("status", lit("A"))), assignAt("status", lit("B"), at("status", lit("B"))),
      assignAt("status", lit("C"), lit("None")), assign("slotFree", stateVar("slotFree"))])
    check takeover(running(), m, @["hold(Guests)", "pay(Guests)"], conversions = @[given]).problems == newSeq[string]()
    # the values that the conversion gives are the ones that are looked at
    var third = given
    third.values[2].value = lit("Confirmed")
    check takeover(running(), m, @["hold(Guests)", "pay(Guests)"], conversions = @[third]).says(
      "Pay(A), RELOAD (now status[A]=Confirmed status[B]=None status[C]=Confirmed slotFree=false) leads to")

  # SPEC: MG-1
  test "Given the same name and another type, When a conversion is given, Then the type may change":
    var m = booking()
    m.vars[1].domain = rangeDomain(0, 1)
    m.init[1].value = num(1)
    m.transitions[0].guard = some(conj(eq(stateVar("slotFree"), num(1)), eq(old("u"), lit("None"))))
    m.transitions[0].updates[1].value = num(0)
    check takeover(running(), m, steps).says("the type of 'slotFree' changed")
    let given = Conversion(source: booking(), values: @[assignEach("status", @["x"], old("x")),
      assign("slotFree", ifElse(eq(stateVar("slotFree"), tru()), num(1), num(0)))])
    check takeover(running(), m, steps, conversions = @[given]).problems == newSeq[string]()

  # SPEC: MG-2
  test "Given no conversion for what runs, When another machine takes over, Then it is refused":
    check takeover(running(), seats(), seatSteps).problems == @["the running program has the machine 'Booking', and nothing says how to turn it into a 'Seats'"]
    var other = right()
    other.source.name = "Older"
    check takeover(running(), seats(), seatSteps, conversions = @[other]).says("has the machine 'Booking'")
    # a program that starts with this version needs none
    check takeover(idle(), seats(), seatSteps, conversions = @[right()]).problems.len == 0

  # SPEC: MG-2
  test "Given a conversion that is not needed any more, When the next version takes over, Then the usual rules hold":
    let second = takeover(running(), seats(), seatSteps, conversions = @[right()]).next
    check takeover(second, seats(), seatSteps, conversions = @[right()]).problems.len == 0
    check takeover(second, seats(), seatSteps[0 .. 0], conversions = @[right()]).says("'settle(Users)' is gone")

  # SPEC: MG-3
  test "Given a state for which the conversion gives no value, When it takes over, Then the state is named":
    var c = right()
    c.values[1].value = tru()
    c.values[0].value = ifElse(eq(old("x"), lit("Held")), lit("Reserved"), lit("Free"))
    check takeover(running(), seats(), seatSteps, conversions = @[c]).problems == @[
      "the conversion gives 'place[A]' the value Reserved, which its type does not have, for Init, Hold(A)"]
    c = right()
    c.values.setLen 1
    check takeover(running(), seats(), seatSteps, conversions = @[c]).problems == @["the conversion does not say what 'sold' becomes"]
    c = right()
    c.values[1].value = stateVar("sold")
    check takeover(running(), seats(), seatSteps, conversions = @[c]).says("the conversion cannot be read: unknown state variable 'sold'")
    c = right()
    c.values.add assign("price", num(1))
    check takeover(running(), seats(), seatSteps, conversions = @[c]).says("the conversion gives a value to 'price', which is no field")
    c = right()
    c.values.add c.values[1]
    check takeover(running(), seats(), seatSteps, conversions = @[c]).says("the conversion says twice what 'sold' becomes")

  # SPEC: MG-3
  test "Given a number that leaves its range, When converted, Then it is refused and not cut":
    var m = seats()
    m.vars.add StateVar(name: "left", domain: rangeDomain(0, 1))
    m.init.add VarInit(varName: "left", value: num(0))
    var c = right()
    c.values.add assign("left", count("u", "Users", eq(old("u"), lit("None"))))
    check takeover(running(), m, seatSteps, conversions = @[c]).problems == @[
      "the conversion gives 'left' the value 2, which its type does not have, for Init"]

  # SPEC: MG-5
  test "Given a conversion from another type than the running one, When it takes over, Then it is refused":
    var c = right()
    c.source.vars[0].domain = enumDomain(@["None", "Confirmed", "Held"])
    check takeover(running(), seats(), seatSteps, conversions = @[c]).problems == @[
      "the conversion takes a 'Booking' that is not the one the running program has: 'status' differs"]
    c = right()
    c.source.vars.setLen 1
    check takeover(running(), seats(), seatSteps, conversions = @[c]).says("not the one the running program has: the fields differ")
    check takeover(running(), seats(), seatSteps, conversions = @[right(), forgetful()]).says("there are 2 conversions from 'Booking'")

  # SPEC: MG-7
  test "Given three versions, When the third takes over, Then what the first did before the conversion still counts":
    let second = takeover(running(), seats(), seatSteps, conversions = @[right()])
    check second.problems.len == 0
    var m = seats()
    m.transitions[1].guard = some(eq(at("place", param("u")), lit("Held")))
    m.transitions[0].guard = some(conj(eq(at("place", param("u")), lit("Free")),
      forall("v", "Users", eq(at("place", param("v")), lit("Free")))))
    check takeover(idle(), m, seatSteps).problems.len == 0
    # nobody can hold twice in m, but the second version let two hold at once
    check takeover(second.next, m, seatSteps).says("leads to place[A]=Paid place[B]=Paid")
    # and a third type goes on from the converted states, not from fresh ones
    var third = overbooking()
    third.name = "Third"
    let back = Conversion(source: seats(), values: @[
      assignEach("status", @["x"], ifElse(eq(at("place", param("x")), lit("Paid")), lit("Confirmed"), lit("None"))),
      assign("slotFree", fls()), assign("sold", fls())])
    check takeover(second.next, third, steps, conversions = @[back]).says("Pay(A), RELOAD (now place[A]=Paid place[B]=Free sold=true), RELOAD (now status[A]=Confirmed")

  # SPEC: MG-7
  test "Given the record after a conversion, When written and read, Then it says what it replaced":
    let next = takeover(running(), seats(), seatSteps, conversions = @[right()]).next
    var problem = ""
    let back = parseRunning(toText(next), problem)
    check problem == ""
    check back.replaces == "Booking"
    check back.carried.len == running().stateCount
    check (@["Confirmed", "None", "false"], @["Paid", "Free", "true"]) in back.carried
    check toText(back) == toText(next)

  # SPEC: MG-1
  test "Given two index sets of the same name with other elements, When converted, Then it is refused":
    var m = booking()
    m.name = "Three"
    m.constants[0].elems = @["A", "B", "C"]
    let c = Conversion(source: booking(), values: @[assignEach("status", @["x"], old("x")), assign("slotFree", stateVar("slotFree"))])
    check takeover(running(), m, steps, conversions = @[c]).says("the conversion cannot be read: 'Users' means two things")

  # SPEC: MG-3
  test "Given an element that is not in the index type, When converted, Then it is refused":
    var c = right()
    c.values = @[assignAt("place", lit("A"), lit("Free")), assignAt("place", lit("Z"), lit("Free")), assign("sold", fls())]
    check takeover(running(), seats(), seatSteps, conversions = @[c]).says("the conversion cannot be read")
    c.values = @[assignAt("place", lit("A"), lit("Free")), assign("sold", fls())]
    check takeover(running(), seats(), seatSteps, conversions = @[c]).problems == @["the conversion does not say what 'place[B]' becomes"]
    c.values = @[places(), assign("sold", eq(at("status", lit("Z")), lit("Held")))]
    check takeover(running(), seats(), seatSteps, conversions = @[c]).says("'Z' is not in 'Users'")
