import std/unittest
import nim_statemodel

func cmpN(name: string, n: int): Expr = eq(stateVar(name), num(n))

suite "expression rendering":
  # SPEC: SM-9
  test "Given and over or, When rendered to TLA+, Then the inner operator is parenthesized":
    let e = conj(cmpN("a", 1), disj(cmpN("b", 2), cmpN("c", 3)))
    check toTlaExpr(e) == "a = 1 /\\ (b = 2 \\/ c = 3)"

  # SPEC: SM-9
  test "Given and under or, When rendered to TLA+, Then mixing /\\ and \\/ is parenthesized":
    let e = disj(conj(cmpN("a", 1), cmpN("b", 2)), cmpN("c", 3))
    check toTlaExpr(e) == "(a = 1 /\\ b = 2) \\/ c = 3"

  # SPEC: SM-9
  test "Given a chain of one operator, When rendered, Then no parentheses are added":
    let e = conj(conj(cmpN("a", 1), cmpN("b", 2)), cmpN("c", 3))
    check toTlaExpr(e) == "a = 1 /\\ b = 2 /\\ c = 3"

  # SPEC: SM-9
  test "Given a subtraction on the right of an addition, When rendered, Then it is parenthesized":
    let e = eq(plus(stateVar("a"), minus(stateVar("b"), num(1))), num(4))
    check toTlaExpr(e) == "a + (b - 1) = 4"

  # SPEC: SM-9
  test "Given a negated comparison, When rendered, Then both styles keep the operand together":
    let e = neg(cmpN("a", 1))
    check toTlaExpr(e) == "~(a = 1)"
    check toText(e) == "not (a = 1)"

  # SPEC: SM-9
  test "Given a quantifier as an operand, When rendered to TLA+, Then it is parenthesized":
    let q = forall("u", "Users", eq(at("status", param("u")), lit("None")))
    check toTlaExpr(conj(cmpN("a", 1), q)) ==
      "a = 1 /\\ (\\A u \\in Users : status[u] = \"None\")"

  # SPEC: SM-9
  test "Given a count of a set, When rendered, Then TLA+ uses Cardinality and text says count":
    let c = count("u", "Users", eq(at("status", param("u")), lit("Confirmed")))
    let e = le(c, num(1))
    check toTlaExpr(e) ==
      "Cardinality({u \\in Users : status[u] = \"Confirmed\"}) <= 1"
    check toText(e) == "count(u in Users where status[u] = Confirmed) <= 1"

  # SPEC: SM-9
  test "Given an implication of a conjunction, When rendered, Then no extra parentheses appear":
    let e = implies(conj(cmpN("a", 1), cmpN("b", 2)), cmpN("c", 3))
    check toTlaExpr(e) == "a = 1 /\\ b = 2 => c = 3"
