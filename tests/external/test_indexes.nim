## Range sets, several indexes, IF, updates of every element and probes.
import std/[unittest, options, strutils]
import nim_statemodel

func grid(): Model =
  ## Cells of a 2 by 3 grid count up to 2; Reset clears a row.
  let r = param("r")
  let c = param("c")
  Model(
    name: "Grid",
    constants: @[rangeSet("Rows", 0, 1), rangeSet("Cols", 1, 3)],
    vars: @[StateVar(name: "cell", domain: rangeDomain(0, 2), indexedBy: "Rows",
                     moreIndexes: @["Cols"]),
            StateVar(name: "last", domain: rangeDomain(0, 3), indexedBy: "Rows")],
    init: @[VarInit(varName: "cell", value: num(0)),
            VarInit(varName: "last", binders: @["k"],
                    value: ifElse(eq(param("k"), num(0)), num(1), num(0)))],
    transitions: @[
      Transition(name: "Up", params: @[Param(name: "r", setName: "Rows"),
                                       Param(name: "c", setName: "Cols")],
        guard: some(lt(at("cell", r, c), num(2))),
        updates: @[assignAt("cell", r, c, plus(at("cell", r, c), num(1))),
                   assignAt("last", r, c)]),
      Transition(name: "Reset", params: @[Param(name: "r", setName: "Rows")],
        updates: @[assignEach("cell", @["x", "y"],
          ifElse(eq(param("x"), r), num(0), at("cell", param("x"), param("y"))))])],
    invariants: @[Invariant(name: "Small", body: forall("r", "Rows", forall("c", "Cols",
      le(at("cell", r, c), num(2)))))],
    probes: @[Invariant(name: "NeverTwo", body: forall("r", "Rows",
      neq(at("cell", r, num(1)), num(2))))])

func hasProblem(m: Model, part: string): bool =
  for p in validate(m):
    if part in p: return true

suite "indexes, ranges and probes":
  # SPEC: IX-1
  test "Given a set of integers, When written, Then the cfg lists it and the NIF assigns a range":
    check validate(grid()).len == 0
    check "    Cols = {1, 2, 3}\n" in toCfg(grid()).text
    check "(assign Cols.0. (range 1 3))" in toNif(grid(), @[]).text

  # SPEC: IX-2
  test "Given a variable with two indexes, When written, Then its type, initial value and update name both":
    let t = toTla(grid()).text
    check "cell \\in [Rows -> [Cols -> 0..2]]" in t
    check "cell = [i_ \\in Rows |-> [i_2 \\in Cols |-> 0]]" in t
    check "cell' = [cell EXCEPT ![r][c] = cell[r][c] + 1]" in t
    let n = toNif(grid(), @[]).text.splitWhitespace.join(" ")
    check "(in (apply (apply cell.0. i_.0) i_2.0) (range 0 2))" in n
    check "(except cell.0. (mapsto r.0 (except (at) (mapsto c.0 (plus (apply (apply cell.0. r.0) c.0) 1)))))" in n

  # SPEC: IX-3
  test "Given an update of every element, When written, Then the whole variable is a new function":
    check "cell' = [x \\in Rows |-> [y \\in Cols |-> IF x = r THEN 0 ELSE cell[x][y]]]" in toTla(grid()).text
    let n = toNif(grid(), @[]).text.splitWhitespace.join(" ")
    check "(funof :x.0 Rows.0. (funof :y.0 Cols.0. (if (eq x.0 r.0) 0 (apply (apply cell.0. x.0) y.0))))" in n

  # SPEC: IX-3
  test "Given an initial value that depends on the index, When written, Then the bound name is the model's":
    check "last = [k \\in Rows |-> IF k = 0 THEN 1 ELSE 0]" in toTla(grid()).text
    check "(funof :k.0 Rows.0. (if (eq k.0 0) 1 0))" in toNif(grid(), @[]).text

  # SPEC: IX-4
  test "Given IF as an operand, When written, Then it is in parentheses":
    let e = plus(ifElse(tru(), num(1), num(2)), num(3))
    check toTlaExpr(e) == "(IF TRUE THEN 1 ELSE 2) + 3"
    check toTlaExpr(neg(ifElse(tru(), fls(), tru()))) == "~(IF TRUE THEN FALSE ELSE TRUE)"
    check toText(e) == "(if TRUE then 1 else 2) + 3"

  # SPEC: IX-5
  test "Given a probe, When written, Then it is defined and never checked":
    check "NeverTwo ==\n" in toTla(grid()).text
    check "NeverTwo" notin toCfg(grid()).text
    let n = toNif(grid(), @[]).text
    check "(def :NeverTwo.0." in n
    check "(def :CheckAll.0. (and TypeOK.0. Small.0.))" in n

  # SPEC: IX-6
  test "Given a wrong number of indexes or names, When validated, Then it is reported":
    var m = grid()
    m.invariants[0].body = eq(at("cell", num(0)), num(0))
    check hasProblem(m, "'cell' needs 2 indexes, not 1")
    m = grid()
    m.transitions[0].updates[0] = assignAt("cell", param("r"), num(0))
    check hasProblem(m, "transition Up: state variable 'cell' needs 2 indexes, not 1")
    m = grid()
    m.transitions[1].updates[0].binders = @["x"]
    check hasProblem(m, "binds 1 names for 2 indexes")
    m = grid()
    m.transitions[1].updates[0].binders = @["r", "y"]
    check hasProblem(m, "bound name 'r' hides another name")
    m = grid()
    m.transitions[1].updates[0].index = some(num(0))
    check hasProblem(m, "has both an index and bound names")
    m = grid()
    m.init[1].binders = @["k", "l"]
    check hasProblem(m, "2 bound names for 1 indexes")

  # SPEC: IX-6
  test "Given an unknown second set, an empty range or a value outside in a branch, When validated, Then it is reported":
    var m = grid()
    m.vars[0].moreIndexes = @["Depths"]
    check hasProblem(m, "'cell' is indexed by unknown set 'Depths'")
    m = grid()
    m.constants[0] = rangeSet("Rows", 1, 0)
    check hasProblem(m, "'Rows' is an empty range")
    m = grid()
    m.init[1].value = ifElse(tru(), num(1), num(9))
    check hasProblem(m, "value 9 is outside the domain")
    m = grid()
    m.probes[0].name = "Small"
    check hasProblem(m, "duplicate name 'Small'")

  # SPEC: IX-7
  test "Given a props file with two indexes and IF, When read, Then it is the same expression":
    var m = grid()
    m.propsInvariants = @["P"]
    let r = readProps(m, "P == \\A r \\in Rows : cell[r][1] = IF last[r] = 0 THEN 0 ELSE cell[r][1]\n")
    check r.problems.len == 0
    check toTlaExpr(r.invariants[0].body) ==
      "\\A r \\in Rows : cell[r][1] = (IF last[r] = 0 THEN 0 ELSE cell[r][1])"
    check "needs 2 indexes" in readProps(m, "P == \\A r \\in Rows : cell[r] = 0\n").problems[0]
    check "expected ELSE" in readProps(m, "P == IF TRUE THEN TRUE\n").problems[0]
