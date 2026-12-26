import std/[unittest, strutils, os]
import nim_statemodel
import ../../examples/reservation/reservation_models

const propsDir = currentSourcePath().parentDir.parentDir.parentDir / "examples" / "reservation" / "props"

func withProps(names: varargs[string]): Model =
  result = fixedReservation()
  result.propsInvariants = @names

suite "reading the hand-written invariants":
  # SPEC: NF-3
  test "Given the reservation props file, When read, Then the invariant is a count over the users":
    let m = fixedReservation()
    let rd = readProps(m, readFile(propsDir / "ReservationFixed_props.tla"))
    check rd.problems.len == 0
    check rd.invariants.len == 1
    check rd.invariants[0].name == "AtMostOneConfirmed"
    check toTlaExpr(rd.invariants[0].body) == "Cardinality({u \\in Users : status[u] = \"Confirmed\"}) <= 1"

  # SPEC: NF-3
  test "Given membership in a listed set, When read, Then it is a disjunction of equalities":
    let rd = readProps(withProps("P"), "P ==\n    \\A u \\in Users : status[u] \\in {\"Held\", \"Confirmed\"}\n")
    check rd.problems.len == 0
    check rd.invariants.len == 1
    check toTlaExpr(rd.invariants[0].body) == "\\A u \\in Users : status[u] = \"Held\" \\/ status[u] = \"Confirmed\""

  # SPEC: NF-3
  test "Given not-in a listed set, When read, Then it is a conjunction of inequalities":
    let rd = readProps(withProps("P"), "P == \\A u \\in Users : status[u] \\notin {\"Held\", \"Confirmed\"}\n")
    check rd.problems.len == 0
    check toTlaExpr(rd.invariants[0].body) == "\\A u \\in Users : status[u] # \"Held\" /\\ status[u] # \"Confirmed\""

  # SPEC: NF-3
  test "Given an implication with a negation, When read, Then the negation covers the comparison":
    let rd = readProps(withProps("P"), "P ==\n    \\A u \\in Users : slotFree => ~ (status[u] = \"Held\")\n")
    check rd.problems.len == 0
    check toTlaExpr(rd.invariants[0].body) == "\\A u \\in Users : slotFree => ~(status[u] = \"Held\")"

  # SPEC: NF-3
  test "Given a bulleted conjunction whose item holds a disjunction, When read, Then the items are the conjuncts":
    let text = "P ==\n    /\\ slotFree\n    /\\ \\A u \\in Users : status[u] = \"None\" \\/ status[u] = \"Held\"\n    /\\ Cardinality({u \\in Users : status[u] = \"None\"}) <= 2\n"
    let rd = readProps(withProps("P"), text)
    check rd.problems.len == 0
    check toTlaExpr(rd.invariants[0].body) == "slotFree /\\ (\\A u \\in Users : status[u] = \"None\" \\/ status[u] = \"Held\") /\\ Cardinality({u \\in Users : status[u] = \"None\"}) <= 2"

  # SPEC: NF-3
  test "Given a definition that another uses, When read, Then it is expanded":
    let text = "Q(u) == status[u] = \"Held\"\nNoneAll == \\A u \\in Users : status[u] = \"None\"\nP == NoneAll \\/ ~NoneAll\n"
    let rd = readProps(withProps("P"), text)
    check rd.problems.len == 0
    check toTlaExpr(rd.invariants[0].body) == "(\\A u \\in Users : status[u] = \"None\") \\/ ~(\\A u \\in Users : status[u] = \"None\")"

  # SPEC: NF-3
  test "Given a quantifier, When read, Then the bound name is usable in its body":
    let rd = readProps(withProps("P"), "P == \\A u \\in Users : status[u] # \"Confirmed\" \\/ slotFree = FALSE\n")
    check rd.problems.len == 0
    check rd.invariants[0].body.kind == ekForall

  # SPEC: NF-3
  test "Given /\\ and \\/ mixed without parentheses, When read, Then the invariant is refused with its name":
    let rd = readProps(withProps("P"), "P == slotFree /\\ slotFree \\/ slotFree\n")
    check rd.invariants.len == 0
    check rd.problems.len == 1
    check "'P'" in rd.problems[0]
    check "mixed" in rd.problems[0]

  # SPEC: NF-3
  test "Given an operator with parameters, When it is used, Then the invariant is refused":
    let rd = readProps(withProps("P"), "Q(u) == status[u] = \"None\"\nP == \\A u \\in Users : Q(u)\n")
    check rd.invariants.len == 0
    check "parameters" in rd.problems[0]

  # SPEC: NF-3
  test "Given a name that nothing defines, When read, Then the invariant is refused and names it":
    let rd = readProps(withProps("P"), "P == mystery = 1\n")
    check rd.invariants.len == 0
    check "'mystery'" in rd.problems[0]

  # SPEC: NF-3
  test "Given a definition that refers to itself, When read, Then the cycle is refused":
    let rd = readProps(withProps("P"), "P == ~P\n")
    check rd.invariants.len == 0
    check "refers to itself" in rd.problems[0]

  # SPEC: NF-3
  test "Given a listed invariant that is not defined, When read, Then it is reported":
    let rd = readProps(withProps("Missing"), "Other == TRUE\n")
    check rd.invariants.len == 0
    check "'Missing' is not defined" in rd.problems[0]

  # SPEC: NF-3
  test "Given one unreadable and one readable invariant, When read, Then the readable one is kept":
    let rd = readProps(withProps("Bad", "Good"), "Bad == CHOOSE x \\in Users : TRUE\nGood == slotFree\n")
    check rd.invariants.len == 1
    check rd.invariants[0].name == "Good"
    check rd.problems.len == 1
    check "'Bad'" in rd.problems[0]

  # SPEC: NF-3
  test "Given an invariant that compares with a value outside the domain, When written, Then the IR validation refuses it":
    let m = withProps("P")
    let rd = readProps(m, "P == \\A u \\in Users : status[u] = \"Cancelled\"\n")
    let r = toNif(m, rd.invariants)
    check not r.ok
    check "Cancelled" in r.problems[0]

  # SPEC: NF-3
  test "Given no listed invariants, When read, Then nothing is read and nothing is reported":
    var m = fixedReservation()
    m.propsInvariants = @[]
    let rd = readProps(m, "this is not TLA+ ((((")
    check rd.invariants.len == 0
    check rd.problems.len == 0
