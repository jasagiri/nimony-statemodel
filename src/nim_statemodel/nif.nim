## tlanif's NIF dialect, written from the same IR as the TLA+ module.
## Decisions: docs/design.md
##
## tlanif has no strings, no function sets, one check, and no operators with
## parameters; this writer avoids each of them (NF-4 to NF-7).
import std/[options, strutils, sets]
import expr, model

const
  atomPool = "Atoms_"       ## the constant whose elements stand for the strings
  atomPrefix = "s_"         ## a string "None" is the model value s_None
  checkAllName = "CheckAll"
  binderPrefix = "i_"

type Sx = object
  ## An S-expression: a tag with children, or an atom when tag is empty.
  tag: string
  atom: string
  kids: seq[Sx]

func a(text: string): Sx {.raises: [].} =
  Sx(tag: "", atom: text, kids: @[])

func t(tag: string, kids: seq[Sx]): Sx {.raises: [].} =
  Sx(tag: tag, atom: "", kids: kids)

func sym(name: string): string {.raises: [].} = name & ".0."
func def(name: string): Sx {.raises: [].} = a(":" & name & ".0.")
func use(name: string): Sx {.raises: [].} = a(name & ".0.")
func binder(name: string): Sx {.raises: [].} = a(":" & name & ".0")
func bound(name: string): Sx {.raises: [].} = a(name & ".0")

func flat(s: Sx): string {.raises: [].} =
  if s.tag.len == 0: return s.atom
  result = "(" & s.tag
  for k in s.kids: result.add " " & flat(k)
  result.add ")"

func layout(s: Sx, indent: int, buf: var string) {.raises: [].} =
  ## One line when it fits; otherwise the tag and its leading atoms on the
  ## first line and each remaining child on a line of its own.
  let pad = repeat(' ', indent)
  let one = flat(s)
  if s.tag.len == 0 or indent + one.len <= 78:
    buf.add pad & one & "\n"
    return
  var head = "(" & s.tag
  var i = 0
  while i < s.kids.len and s.kids[i].tag.len == 0:
    head.add " " & s.kids[i].atom
    inc i
  buf.add pad & head
  if i >= s.kids.len:
    buf.add ")\n"
    return
  buf.add "\n"
  while i < s.kids.len:
    layout(s.kids[i], indent + 2, buf)
    inc i
  # the closing parenthesis joins the last line
  buf.setLen(buf.len - 1)
  buf.add ")\n"

func intSx(n: int): Sx {.raises: [].} =
  if n >= 0: a($n) else: t("minus", @[a("0"), a($(-n))])

func opTag(op: BinOp): string {.raises: [].} =
  case op
  of boEq: "eq"
  of boNeq: "neq"
  of boLt: "lt"
  of boLe: "le"
  of boGt: "gt"
  of boGe: "ge"
  of boAnd: "and"
  of boOr: "or"
  of boImplies: "implies"
  of boAdd: "plus"
  of boSub: "minus"

func atomOf(name: string): Sx {.raises: [].} = use(atomPrefix & name)

func exprSx(e: Expr): Sx {.raises: [].}

func chainSx(e: Expr, op: BinOp, parts: var seq[Sx]) {.raises: [].} =
  ## A repeated and, or is written as one n-ary node.
  if e.kind == ekBin and e.op == op and e.args.len == 2:
    chainSx(e.args[0], op, parts)
    chainSx(e.args[1], op, parts)
  else:
    parts.add exprSx(e)

func argSx(e: Expr, i: int): Sx {.raises: [].} =
  if i < e.args.len: exprSx(e.args[i]) else: t("true", @[])

func exprSx(e: Expr): Sx {.raises: [].} =
  case e.kind
  of ekBool: result = t(if e.boolVal: "true" else: "false", @[])
  of ekInt: result = intSx(e.intVal)
  of ekStr: result = atomOf(e.name)
  of ekVar: result = use(e.name)
  of ekParam: result = bound(e.name)
  of ekIndex:
    result = use(e.name)
    for x in e.args: result = t("apply", @[result, exprSx(x)])
  of ekIf: result = t("if", @[argSx(e, 0), argSx(e, 1), argSx(e, 2)])
  of ekBin:
    if e.op in {boAnd, boOr}:
      var parts: seq[Sx] = @[]
      chainSx(e, e.op, parts)
      result = t(opTag(e.op), parts)
    else:
      result = t(opTag(e.op), @[argSx(e, 0), argSx(e, 1)])
  of ekNot: result = t("not", @[argSx(e, 0)])
  of ekCount:
    result = t("card", @[t("setcomp", @[binder(e.boundName), use(e.setName), argSx(e, 0)])])
  of ekForall:
    result = t("forall", @[binder(e.boundName), use(e.setName), argSx(e, 0)])
  of ekExists:
    result = t("exists", @[binder(e.boundName), use(e.setName), argSx(e, 0)])

func domainSx(d: Domain): Sx {.raises: [].} =
  case d.kind
  of dkBool: result = t("bool", @[])
  of dkEnum:
    var xs: seq[Sx] = @[]
    for v in d.values: xs.add atomOf(v)
    result = t("set", xs)
  of dkRange: result = t("range", @[intSx(d.lo), intSx(d.hi)])

func andOf(parts: seq[Sx]): Sx {.raises: [].} =
  if parts.len == 0: t("true", @[])
  elif parts.len == 1: parts[0]
  else: t("and", parts)

func defSx(name: string, body: Sx): Sx {.raises: [].} =
  t("def", @[def(name), body])

func collides(name: string): bool {.raises: [].} =
  name.startsWith(atomPrefix) or name == atomPool or name == checkAllName or
    name.startsWith(binderPrefix)

func collisionProblems(m: Model, extra: seq[Invariant]): seq[string] {.raises: [].} =
  result = @[]
  var names: seq[string] = @[]
  for c in m.constants:
    names.add c.name
    for el in c.elems: names.add el
  for v in m.vars: names.add v.name
  for tr in m.transitions: names.add tr.name
  for inv in m.invariants: names.add inv.name
  for inv in extra: names.add inv.name
  for p in m.probes: names.add p.name
  for n in names:
    if collides(n):
      result.add "name '" & n & "' collides with a name the NIF writer uses (" &
        "a name starting with " & atomPrefix & ", " & atomPool & ", " &
        checkAllName & " or a name starting with " & binderPrefix & ")"

func setsOf(m: Model, varName: string): seq[string] {.raises: [].} =
  result = @[]
  for v in m.vars:
    if v.name == varName: result = indexSets(v)

func nested(tag: string, binders, sets: seq[string], body: Sx): Sx {.raises: [].} =
  ## body under one binder per set, the first set outermost.
  result = body
  var k = sets.len - 1
  while k >= 0:
    result = t(tag, @[binder(binders[k]), use(sets[k]), result])
    dec k

func exceptSx(base: Sx, path: seq[Expr], at: int, value: Sx): Sx {.raises: [].} =
  ## base with the element at path[at..] replaced; (at) is the inner function.
  let v = if at == path.len - 1: value
          else: exceptSx(t("at", @[]), path, at + 1, value)
  t("except", @[base, t("mapsto", @[exprSx(path[at]), v])])

func unchangedSx(m: Model, t0: Transition): seq[Sx] {.raises: [].} =
  var kept: seq[Sx] = @[]
  for v in m.vars:
    var isUpdated = false
    for u in t0.updates:
      if u.varName == v.name: isUpdated = true
    if not isUpdated: kept.add use(v.name)
  if kept.len > 0: result = @[t("unchanged", kept)] else: result = @[]

func transitionBody(m: Model, t0: Transition): Sx {.raises: [].} =
  var parts: seq[Sx] = @[]
  if t0.guard.isSome:
    for c in flattenAnd(t0.guard.get):
      if not (c.kind == ekBool and c.boolVal): parts.add exprSx(c)
  for u in t0.updates:
    if u.binders.len > 0:
      parts.add t("prime", @[use(u.varName),
        nested("funof", u.binders, setsOf(m, u.varName), exprSx(u.value))])
    elif u.index.isSome:
      parts.add t("prime", @[use(u.varName),
        exceptSx(use(u.varName), indexes(u), 0, exprSx(u.value))])
    else:
      parts.add t("prime", @[use(u.varName), exprSx(u.value)])
  for k in unchangedSx(m, t0): parts.add k
  result = andOf(parts)
  var i = t0.params.len - 1
  while i >= 0:
    result = t("exists", @[binder(t0.params[i].name), use(t0.params[i].setName), result])
    dec i

func renamed(s: Sx, old, new: string): Sx {.raises: [].} =
  result = s
  if s.tag.len == 0 and s.atom == old: result.atom = new
  for i in 0 ..< s.kids.len: result.kids[i] = renamed(s.kids[i], old, new)

func initSx(m: Model): Sx {.raises: [].} =
  ## tlanif has no function sets, so a function is picked one element at a time and
  ## then bound as a whole. The condition reads those names: in Init there is no
  ## state yet that a variable could be read from.
  var parts: seq[Sx] = @[]
  var binds: seq[Sx] = @[]
  var names: seq[Sx] = @[]     # the picked names, each with its domain at the same place
  var domains: seq[Sx] = @[]
  var condition = t("true", @[])
  if m.initWhere.isSome: condition = exprSx(m.initWhere.get)
  for vi in m.init:
    let sets = setsOf(m, vi.varName)
    if vi.isAny:
      let whole = binderPrefix & vi.varName
      var domain = t("bool", @[])
      for v in m.vars:
        if v.name == vi.varName: domain = domainSx(v.domain)
      if sets.len == 0:
        names.add binder(whole)
        domains.add domain
      else:
        var cells: seq[Sx] = @[]
        for c in m.constants:
          if c.name == sets[0]:
            for key in members(c):
              let one = whole & "_" & $(cells.len + 1)
              names.add binder(one)
              domains.add domain
              let index = if c.isRange: a(key) else: use(key)
              cells.add t("mapsto", @[index, bound(one)])
        binds.add t("bind", @[binder(whole), t("fun", cells)])
      condition = renamed(condition, sym(vi.varName), whole & ".0")
      parts.add t("prime", @[use(vi.varName), bound(whole)])
    else:
      parts.add t("prime", @[use(vi.varName),
        nested("funof", initBinders(vi, sets.len), sets, exprSx(vi.value))])
  if m.initWhere.isSome:
    var all = @[condition]
    for p in parts: all.add p
    parts = all
  result = andOf(parts)
  var i = binds.len - 1
  while i >= 0:
    result = t("let", @[binds[i], result])
    dec i
  i = names.len - 1
  while i >= 0:
    result = t("exists", @[names[i], domains[i], result])
    dec i

func toNif*(m: Model, extra: seq[Invariant], only: string = ""): Rendered {.raises: [].} =
  ## The model as a tlanif specification. `extra` are the invariants read from
  ## the hand-written props file; every name in m.propsInvariants must be one.
  ## `only` picks what the final check covers: "" is TypeOK and every invariant,
  ## "TypeOK" is TypeOK alone, any other name is TypeOK and that invariant.
  ## tlanif counts only the last check, so one file per invariant is the way to
  ## learn which one a model breaks; every file is complete and is read as is.
  var checked = m
  checked.propsInvariants = @[]
  for inv in extra: checked.invariants.add inv
  var problems = validate(checked)
  if only.len > 0 and only != "TypeOK":
    var known = false
    for inv in checked.invariants:
      if inv.name == only: known = true
    if not known: problems.add "no invariant '" & only & "' to write a check for"
  for n in m.propsInvariants:
    var found = false
    for inv in extra:
      if inv.name == n: found = true
    if not found:
      problems.add "hand-written invariant '" & n & "' has no definition to write"
  for p in collisionProblems(m, extra): problems.add p
  if problems.len > 0: return Rendered(problems: problems)

  var top: seq[Sx] = @[]
  # constants and their model values
  var constNames: seq[Sx] = @[]
  for c in m.constants: constNames.add def(c.name)
  var atoms: seq[string] = @[]
  var seenAtom = initHashSet[string]()
  for v in m.vars:
    if v.domain.kind == dkEnum:
      for x in v.domain.values:
        if x notin seenAtom:
          seenAtom.incl x
          atoms.add x
  if atoms.len > 0: constNames.add def(atomPool)
  if constNames.len > 0: top.add t("constants", constNames)
  for c in m.constants:
    if c.isRange:
      top.add t("assign", @[use(c.name), t("range", @[intSx(c.lo), intSx(c.hi)])])
    else:
      var kids: seq[Sx] = @[use(c.name)]
      for el in c.elems: kids.add def(el)
      top.add t("models", kids)
  if atoms.len > 0:
    var kids: seq[Sx] = @[use(atomPool)]
    for x in atoms: kids.add def(atomPrefix & x)
    top.add t("models", kids)
  var vnames: seq[Sx] = @[]
  for v in m.vars: vnames.add def(v.name)
  top.add t("variables", vnames)

  # TypeOK
  var typeParts: seq[Sx] = @[]
  for v in m.vars:
    let sets = indexSets(v)
    let names = indexBinders(sets.len)
    var element = use(v.name)
    for n in names: element = t("apply", @[element, bound(n)])
    typeParts.add nested("forall", names, sets, t("in", @[element, domainSx(v.domain)]))
  top.add defSx("TypeOK", andOf(typeParts))

  var allNames: seq[string] = @["TypeOK"]
  for inv in checked.invariants:
    if only.len == 0 or inv.name == only:
      top.add defSx(inv.name, exprSx(inv.body))
      allNames.add inv.name

  for p in checked.probes: top.add defSx(p.name, exprSx(p.body))

  # Init
  top.add defSx("Init", initSx(m))

  # one definition per transition, then Next
  var nextParts: seq[Sx] = @[]
  for tr in m.transitions:
    top.add defSx(tr.name, transitionBody(m, tr))
    nextParts.add use(tr.name)
  if nextParts.len == 0: top.add defSx("Next", t("false", @[]))
  elif nextParts.len == 1: top.add defSx("Next", nextParts[0])
  else: top.add defSx("Next", t("or", nextParts))

  var conj: seq[Sx] = @[]
  for n in allNames: conj.add use(n)
  top.add defSx(checkAllName, andOf(conj))

  var vtuple: seq[Sx] = @[]
  for v in m.vars: vtuple.add use(v.name)
  top.add t("spec", @[t("always-stutter", @[use("Init"), use("Next"), t("tuple", vtuple)])])
  top.add t("check", @[use(checkAllName)])

  var text = "(stmts\n"
  for s in top: layout(s, 2, text)
  text.add ")\n"
  Rendered(text: text)
