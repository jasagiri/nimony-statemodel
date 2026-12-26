## The intermediate representation: constants, state variables with finite
## domains, an initial value per variable, and guarded transitions.
import std/[options, sets, strutils]
import expr

type
  DomainKind* = enum dkBool, dkEnum, dkRange

  Domain* = object
    case kind*: DomainKind
    of dkBool: discard
    of dkEnum: values*: seq[string]
    of dkRange:
      lo*, hi*: int

  StateVar* = object
    name*: string
    domain*: Domain
    indexedBy*: string   # name of a constant set; "" for a scalar variable
    moreIndexes*: seq[string]  # further sets: v[i][j] has indexedBy i's, moreIndexes[0] j's

  ConstSet* = object
    name*: string
    elems*: seq[string]  # model values, e.g. the users A and B
    case isRange*: bool  # true: the integers lo..hi, and elems stays empty
    of true: lo*, hi*: int
    of false: discard

  VarInit* = object
    varName*: string
    value*: Expr         # for an indexed variable, the value at every index
    binders*: seq[string]  # names for the indexes, when value depends on them
    isAny*: bool           # instead of value: any value of the domain, at every index

  Param* = object
    name*: string
    setName*: string     # the transition is enabled for some member of the set

  Update* = object
    varName*: string
    index*: Option[Expr] # some(...) when one element of an indexed variable changes
    moreIndexes*: seq[Expr]    # one for each of the variable's moreIndexes
    binders*: seq[string]      # instead of index: value is given for every
                               # element, under one bound name per index set
    value*: Expr

  Transition* = object
    name*: string
    params*: seq[Param]
    guard*: Option[Expr] # none: always enabled
    updates*: seq[Update] # variables not listed keep their value

  Invariant* = object
    name*: string
    body*: Expr

  Model* = object
    name*: string
    constants*: seq[ConstSet]
    vars*: seq[StateVar]
    init*: seq[VarInit]
    initWhere*: Option[Expr]         # what the values picked by isAny have to meet
    transitions*: seq[Transition]
    invariants*: seq[Invariant]      # defined in the generated module
    propsInvariants*: seq[string]    # defined by hand in <name>_props.tla
    probes*: seq[Invariant]          # defined but not checked: each one says that
                                     # a situation never occurs, and must be violated
    checkDeadlock*: bool             # false: TLC is told not to report deadlock

  Rendered* = object
    text*: string
    problems*: seq[string]

func ok*(r: Rendered): bool {.raises: [].} = r.problems.len == 0

func boolDomain*(): Domain {.raises: [].} = Domain(kind: dkBool)
func enumDomain*(values: seq[string]): Domain {.raises: [].} =
  Domain(kind: dkEnum, values: values)
func rangeDomain*(lo, hi: int): Domain {.raises: [].} =
  Domain(kind: dkRange, lo: lo, hi: hi)

func anyValue*(varName: string): VarInit {.raises: [].} =
  ## The model starts once with every value of the variable's domain.
  VarInit(varName: varName, isAny: true)

func assign*(varName: string, value: Expr): Update {.raises: [].} =
  Update(varName: varName, value: value)
func assignAt*(varName: string, index, value: Expr): Update {.raises: [].} =
  Update(varName: varName, index: some(index), value: value)

func assignAt*(varName: string, outer, inner, value: Expr): Update {.raises: [].} =
  Update(varName: varName, index: some(outer), moreIndexes: @[inner], value: value)
func assignEach*(varName: string, binders: seq[string], value: Expr): Update {.raises: [].} =
  ## Every element of an indexed variable at once; value may use the binders.
  Update(varName: varName, binders: binders, value: value)

func rangeSet*(name: string, lo, hi: int): ConstSet {.raises: [].} =
  ConstSet(name: name, elems: @[], isRange: true, lo: lo, hi: hi)

func members*(c: ConstSet): seq[string] {.raises: [].} =
  ## The elements as they are written in a configuration.
  result = @[]
  if c.isRange:
    for i in c.lo .. c.hi: result.add $i
  else:
    for e in c.elems: result.add e

func indexBinders*(n: int): seq[string] {.raises: [].} =
  ## The bound names the writers use for n index sets: i_, i_2, i_3, ...
  result = @[]
  for k in 1 .. n: result.add(if k == 1: "i_" else: "i_" & $k)

func initBinders*(vi: VarInit, dims: int): seq[string] {.raises: [].} =
  if vi.binders.len > 0: vi.binders else: indexBinders(dims)

func indexSets*(v: StateVar): seq[string] {.raises: [].} =
  ## The sets that index the variable, outermost first; empty for a scalar.
  result = @[]
  if v.indexedBy.len > 0: result.add v.indexedBy
  for s in v.moreIndexes: result.add s

func indexes*(u: Update): seq[Expr] {.raises: [].} =
  result = @[]
  if u.index.isSome: result.add u.index.get
  for e in u.moreIndexes: result.add e

const reservedNames = [
  "TRUE", "FALSE", "BOOLEAN", "STRING", "Nat", "Int", "Init", "Next", "Spec",
  "vars", "TypeOK", "Cardinality", "UNCHANGED", "EXCEPT", "EXTENDS", "MODULE",
  "VARIABLE", "VARIABLES", "CONSTANT", "CONSTANTS", "IF", "THEN", "ELSE", "LET",
  "IN", "CASE", "CHOOSE", "DOMAIN", "ENABLED", "SUBSET", "UNION", "INSTANCE",
  "LOCAL", "OTHER", "WITH", "LAMBDA", "i_"]

func isIdent(s: string): bool =
  if s.len == 0 or s[0] notin Letters: return false
  for c in s:
    if c notin Letters + Digits + {'_'}: return false
  true

func findVar(m: Model, name: string): int =
  result = -1
  for i, v in m.vars:
    if v.name == name: return i

func hasSet(m: Model, name: string): bool =
  result = false
  for c in m.constants:
    if c.name == name: return true

func literalProblem(d: Domain, e: Expr): string =
  ## "" when e fits d, or e is not a literal (TypeOK checks it at run time).
  case e.kind
  of ekStr:
    if d.kind == dkEnum and e.name in d.values: ""
    else: "value " & e.name
  of ekInt:
    if d.kind == dkRange and e.intVal >= d.lo and e.intVal <= d.hi: ""
    else: "value " & $e.intVal
  of ekBool:
    if d.kind == dkBool: "" else: "value " & (if e.boolVal: "TRUE" else: "FALSE")
  of ekIf:
    if e.args.len != 3: ""
    else:
      let p = literalProblem(d, e.args[1])
      if p.len > 0: p else: literalProblem(d, e.args[2])
  else: ""

func extended(xs: seq[string], x: string): seq[string] {.raises: [].} =
  result = xs
  result.add x

func checkExpr(m: Model, e: Expr, bound: seq[string], allowState: bool,
               ctx: string, problems: var seq[string]) =
  case e.kind
  of ekBool, ekInt, ekStr: discard
  of ekVar, ekIndex:
    let i = findVar(m, e.name)
    if not allowState:
      problems.add ctx & ": initial values cannot refer to state variable '" & e.name & "'"
    elif i < 0:
      problems.add ctx & ": unknown state variable '" & e.name & "'"
    elif e.kind == ekVar and indexSets(m.vars[i]).len > 0:
      problems.add ctx & ": state variable '" & e.name & "' is indexed by " &
        m.vars[i].indexedBy & ", so it needs an index"
    elif e.kind == ekIndex and indexSets(m.vars[i]).len == 0:
      problems.add ctx & ": state variable '" & e.name & "' is scalar and cannot be indexed"
    elif e.kind == ekIndex and e.args.len != indexSets(m.vars[i]).len:
      problems.add ctx & ": state variable '" & e.name & "' needs " &
        $indexSets(m.vars[i]).len & " indexes, not " & $e.args.len
    if e.kind == ekIndex:
      for a in e.args: checkExpr(m, a, bound, allowState, ctx, problems)
  of ekParam:
    if e.name notin bound:
      problems.add ctx & ": unbound name '" & e.name & "'"
  of ekBin:
    if e.args.len != 2:
      problems.add ctx & ": a binary operator needs exactly two arguments"
    else:
      for a in e.args: checkExpr(m, a, bound, allowState, ctx, problems)
      if e.op in {boEq, boNeq}:
        for k in 0 .. 1:
          let sv = e.args[k]
          let litE = e.args[1 - k]
          if sv.kind in {ekVar, ekIndex} and litE.kind in {ekStr, ekInt, ekBool}:
            let i = findVar(m, sv.name)
            if i >= 0:
              let p = literalProblem(m.vars[i].domain, litE)
              if p.len > 0:
                problems.add ctx & ": " & p & " is outside the domain of '" & sv.name & "'"
  of ekNot:
    if e.args.len != 1: problems.add ctx & ": not needs exactly one argument"
    else: checkExpr(m, e.args[0], bound, allowState, ctx, problems)
  of ekIf:
    if e.args.len != 3: problems.add ctx & ": IF needs a condition and two values"
    for a in e.args: checkExpr(m, a, bound, allowState, ctx, problems)
  of ekCount, ekForall, ekExists:
    if not hasSet(m, e.setName):
      problems.add ctx & ": quantifier over unknown set '" & e.setName & "'"
    if not isIdent(e.boundName):
      problems.add ctx & ": '" & e.boundName & "' is not a valid bound name"
    elif e.boundName in bound:
      problems.add ctx & ": bound name '" & e.boundName & "' hides an outer name"
    if e.args.len != 1: problems.add ctx & ": a quantifier needs exactly one body"
    else: checkExpr(m, e.args[0], extended(bound, e.boundName), allowState, ctx, problems)

func fixedVars(m: Model, e: Expr, names: var seq[string]) {.raises: [].} =
  ## The state variables in e whose initial value is not picked.
  if e.kind in {ekVar, ekIndex}:
    for vi in m.init:
      if vi.varName == e.name and not vi.isAny and e.name notin names: names.add e.name
  for a in e.args: fixedVars(m, a, names)

func claimName(names: var HashSet[string], problems: var seq[string], name, what: string) {.raises: [].} =
  if not isIdent(name):
    problems.add what & " name '" & name & "' is not an identifier"
  elif name in reservedNames or name.startsWith("i_"):
    problems.add what & " name '" & name & "' is reserved"
  elif name in names:
    problems.add "duplicate name '" & name & "'"
  else:
    names.incl name

func validate*(m: Model): seq[string] {.raises: [].} =
  ## Every problem that would make the writers produce wrong or unreadable
  ## output. Empty means the model can be written.
  var problems: seq[string] = @[]
  var names = initHashSet[string]()

  if not isIdent(m.name) or m.name in reservedNames:
    problems.add "model name '" & m.name & "' is not a usable identifier"
  if m.vars.len == 0: problems.add "the model has no state variables"

  for c in m.constants:
    claimName(names, problems, c.name, "constant set")
  for c in m.constants:
    if c.isRange:
      if c.lo > c.hi: problems.add "constant set '" & c.name & "' is an empty range"
      if c.elems.len > 0:
        problems.add "constant set '" & c.name & "' has both a range and elements"
    elif c.elems.len == 0:
      problems.add "constant set '" & c.name & "' has no elements"
    for el in c.elems: claimName(names, problems, el, "element of '" & c.name & "'")
  for v in m.vars:
    claimName(names, problems, v.name, "state variable")
    case v.domain.kind
    of dkBool: discard
    of dkEnum:
      if v.domain.values.len == 0:
        problems.add "state variable '" & v.name & "' has an empty domain"
      var seen = initHashSet[string]()
      for x in v.domain.values:
        if not isIdent(x):
          problems.add "domain value '" & x & "' of '" & v.name & "' is not an identifier"
        elif x in seen:
          problems.add "domain of '" & v.name & "' repeats '" & x & "'"
        seen.incl x
    of dkRange:
      if v.domain.lo > v.domain.hi:
        problems.add "range of '" & v.name & "' is empty"
    if v.indexedBy.len > 0 and not hasSet(m, v.indexedBy):
      problems.add "state variable '" & v.name & "' is indexed by unknown set '" &
        v.indexedBy & "'"
    if v.moreIndexes.len > 0 and v.indexedBy.len == 0:
      problems.add "state variable '" & v.name & "' has further indexes but no first one"
    for s in v.moreIndexes:
      if not hasSet(m, s):
        problems.add "state variable '" & v.name & "' is indexed by unknown set '" & s & "'"
  for t in m.transitions: claimName(names, problems, t.name, "transition")
  for inv in m.invariants: claimName(names, problems, inv.name, "invariant")
  for n in m.propsInvariants: claimName(names, problems, n, "hand-written invariant")
  for p in m.probes: claimName(names, problems, p.name, "probe")

  var initSeen = initHashSet[string]()
  for vi in m.init:
    let i = findVar(m, vi.varName)
    if i < 0:
      problems.add "initial value for unknown state variable '" & vi.varName & "'"
      continue
    if vi.varName in initSeen:
      problems.add "state variable '" & vi.varName & "' has two initial values"
    initSeen.incl vi.varName
    let ctx = "initial value of '" & vi.varName & "'"
    if vi.binders.len > 0 and vi.binders.len != indexSets(m.vars[i]).len:
      problems.add ctx & ": " & $vi.binders.len & " bound names for " &
        $indexSets(m.vars[i]).len & " indexes"
    var inValue: seq[string] = @[]
    for b in vi.binders:
      if not isIdent(b) or b in reservedNames:
        problems.add ctx & ": '" & b & "' is not a valid bound name"
      elif b in names or b in inValue:
        problems.add ctx & ": bound name '" & b & "' hides another name"
      inValue.add b
    if vi.isAny:
      if vi.binders.len > 0: problems.add ctx & ": any value takes no bound names"
      if indexSets(m.vars[i]).len > 1:
        problems.add ctx & ": any value is written for at most one index"
    else:
      checkExpr(m, vi.value, inValue, false, ctx, problems)
      let p = literalProblem(m.vars[i].domain, vi.value)
      if p.len > 0: problems.add ctx & ": " & p & " is outside the domain"
  for v in m.vars:
    if v.name notin initSeen:
      problems.add "state variable '" & v.name & "' has no initial value"

  if m.initWhere.isSome:
    checkExpr(m, m.initWhere.get, @[], true, "initial condition", problems)
    var fixed: seq[string] = @[]
    fixedVars(m, m.initWhere.get, fixed)
    for name in fixed:
      problems.add "initial condition: '" & name & "' has a fixed initial value"

  for t in m.transitions:
    let ctx = "transition " & t.name
    var bound: seq[string] = @[]
    for p in t.params:
      if not hasSet(m, p.setName):
        problems.add ctx & ": parameter " & p.name & " ranges over unknown set '" &
          p.setName & "'"
      if not isIdent(p.name) or p.name in reservedNames:
        problems.add ctx & ": parameter name '" & p.name & "' is not a usable identifier"
      elif p.name in names or p.name in bound:
        problems.add ctx & ": parameter name '" & p.name & "' hides another name"
      bound.add p.name
    if t.guard.isSome:
      checkExpr(m, t.guard.get, bound, true, ctx, problems)
    var updated = initHashSet[string]()
    for u in t.updates:
      let i = findVar(m, u.varName)
      if i < 0:
        problems.add ctx & ": update of unknown state variable '" & u.varName & "'"
        continue
      if u.varName in updated:
        problems.add ctx & ": '" & u.varName & "' is updated twice"
      updated.incl u.varName
      let sv = m.vars[i]
      let dims = indexSets(sv).len
      var inValue = bound
      if u.binders.len > 0:
        if u.index.isSome or u.moreIndexes.len > 0:
          problems.add ctx & ": the update of '" & sv.name & "' has both an index and bound names"
        if u.binders.len != dims:
          problems.add ctx & ": the update of '" & sv.name & "' binds " & $u.binders.len &
            " names for " & $dims & " indexes"
        for b in u.binders:
          if not isIdent(b) or b in reservedNames:
            problems.add ctx & ": '" & b & "' is not a valid bound name"
          elif b in names or b in inValue:
            problems.add ctx & ": bound name '" & b & "' hides another name"
          inValue.add b
      elif sv.indexedBy.len > 0 and u.index.isNone:
        problems.add ctx & ": state variable '" & sv.name & "' is indexed by " &
          sv.indexedBy & ", so its update needs an index"
      elif sv.indexedBy.len == 0 and u.index.isSome:
        problems.add ctx & ": state variable '" & sv.name & "' is scalar, so its update takes no index"
      elif indexes(u).len != dims:
        problems.add ctx & ": state variable '" & sv.name & "' needs " & $dims &
          " indexes, not " & $indexes(u).len
      for ix in indexes(u): checkExpr(m, ix, bound, true, ctx, problems)
      checkExpr(m, u.value, inValue, true, ctx, problems)
      let p = literalProblem(sv.domain, u.value)
      if p.len > 0: problems.add ctx & ": " & p & " is outside the domain of '" & sv.name & "'"

  for inv in m.invariants:
    checkExpr(m, inv.body, @[], true, "invariant " & inv.name, problems)
  for p in m.probes:
    checkExpr(m, p.body, @[], true, "probe " & p.name, problems)
  problems
