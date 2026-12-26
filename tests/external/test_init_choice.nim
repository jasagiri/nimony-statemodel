## Several initial states: a variable that starts with any value of its domain, and the
## condition the picked values have to meet.
import std/[unittest, options, strutils]
import nim_statemodel

func pair(): Model =
  ## Two operands of any kind; a "ref" operand only below a call.
  Model(
    name: "Pair",
    constants: @[rangeSet("N", 1, 2)],
    vars: @[StateVar(name: "kind", domain: enumDomain(@["plain", "ref"]), indexedBy: "N"),
            StateVar(name: "parent", domain: enumDomain(@["call", "op"])),
            StateVar(name: "seen", domain: boolDomain())],
    init: @[anyValue("kind"), anyValue("parent"), VarInit(varName: "seen", value: fls())],
    initWhere: some(implies(exists("j", "N", eq(at("kind", param("j")), lit("ref"))),
                            eq(stateVar("parent"), lit("call")))),
    transitions: @[Transition(name: "Look", updates: @[assign("seen", tru())])])

func hasProblem(m: Model, part: string): bool =
  for p in validate(m):
    if part in p: return true

func flatNif(m: Model): string = toNif(m, @[]).text.splitWhitespace.join(" ")

suite "several initial states":
  # SPEC: IC-1
  test "Given a variable that starts anywhere, When written as TLA+, Then Init picks from its type and then asks the condition":
    check validate(pair()).len == 0
    let init = toTla(pair()).text.split("Init ==\n")[1].split("\n\n")[0]
    check init.splitLines == @[
      "    /\\ kind \\in [N -> {\"plain\", \"ref\"}]",
      "    /\\ parent \\in {\"call\", \"op\"}",
      "    /\\ seen = FALSE",
      "    /\\ (\\E j \\in N : kind[j] = \"ref\") => parent = \"call\""]

  # SPEC: IC-2
  test "Given a variable that starts anywhere, When written as NIF, Then one name is bound for each element":
    let n = flatNif(pair())
    check "(exists :i_kind_1.0 (set s_plain.0. s_ref.0.) (exists :i_kind_2.0 (set s_plain.0. s_ref.0.) (exists :i_parent.0 (set s_call.0. s_op.0.)" in n
    check "(let (bind :i_kind.0 (fun (mapsto 1 i_kind_1.0) (mapsto 2 i_kind_2.0)))" in n
    check "(implies (exists :j.0 N.0. (eq (apply i_kind.0 j.0) s_ref.0.)) (eq i_parent.0 s_call.0.))" in n
    check "(prime kind.0. i_kind.0) (prime parent.0. i_parent.0) (prime seen.0. (false))" in n

  # SPEC: IC-2
  test "Given a set of model values as the index, When written as NIF, Then its elements are the keys":
    var m = pair()
    m.constants = @[ConstSet(name: "N", elems: @["A", "B"])]
    check "(fun (mapsto A.0. i_kind_1.0) (mapsto B.0. i_kind_2.0))" in flatNif(m)

  # SPEC: IC-5
  test "Given a whole variable set to a truth value, When written as TLA+, Then the value is in parentheses":
    # Without them TLA+ reads seen' = seen \/ x as (seen' = seen) \/ x.
    var m = pair()
    let isCall = eq(stateVar("parent"), lit("call"))
    m.transitions[0].updates = @[assign("seen", disj(stateVar("seen"), isCall))]
    check "/\\ seen' = (seen \\/ parent = \"call\")\n" in toTla(m).text
    m.transitions[0].updates = @[assign("seen", isCall)]
    check "/\\ seen' = (parent = \"call\")\n" in toTla(m).text
    m.init[2].value = conj(tru(), fls())
    check "/\\ seen = (TRUE /\\ FALSE)\n" in toTla(m).text

  # SPEC: IC-3
  test "Given a condition on a variable with a fixed start, When validated, Then it is reported":
    var m = pair()
    m.initWhere = some(eq(stateVar("seen"), fls()))
    check hasProblem(m, "initial condition: 'seen' has a fixed initial value")
    m.initWhere = some(eq(stateVar("gone"), fls()))
    check hasProblem(m, "initial condition: unknown state variable 'gone'")

  # SPEC: IC-3
  test "Given a free start with names or with two indexes, When validated, Then it is reported":
    var m = pair()
    m.init[0].binders = @["k"]
    check hasProblem(m, "initial value of 'kind': any value takes no bound names")
    m = pair()
    m.vars[0].moreIndexes = @["N"]
    m.initWhere = none[Expr]()
    check hasProblem(m, "initial value of 'kind': any value is written for at most one index")

  # SPEC: IC-4
  test "Given a free start, When drawn, Then no arrow claims one initial state":
    var m = pair()
    m.vars.delete 0
    m.init.delete 0
    m.initWhere = none[Expr]()
    let t = toMermaid(m).text
    check "[*]" notin t
    check "%% parent starts with any of its values" in t
