## Visits every state of a model, without an external checker. It is made for the small
## models that a compiler plugin can check while it compiles. A model that is too large is
## reported as not finished, never as checked. Decisions: docs/design.md.
import std/[options, tables]
import expr, model

const defaultLimit* = 200_000

type
  Known* = object
    cells*: seq[int]     # one value per element of every variable, see Layout
    trail*: string       # how it was reached: "Init, Hold(A), Expire(A)"

  Move* = object
    at*, to*: int        # positions among the states
    label*: string       # "Hold(A)"

  Exploration* = object
    problems*: seq[string]  # why the model cannot be explored
    finished*: bool         # false: stopped at the limit or at a violation
    states*: seq[Known]     # in the order they were found
    violated*: string       # "" or the name of the invariant; "TypeOK" for the domains
    witness*: Known         # the state that violates it
    moves*: seq[Move]       # what every step does in every state, when asked for

  VarPlace = object
    first: int           # the first cell
    dims: seq[int]       # positions in Layout.sets
    count: int

  SetInfo = object
    name: string
    lo, size: int        # a member is lo .. lo+size-1; lo is 0 unless it is a range
    elems: seq[string]

  Layout* = object
    ## Where the values of a model's variables are in Known.cells. A bool is 0 or 1, a
    ## number is itself, an enum value is its position in texts.
    vars: seq[VarPlace]
    sets: seq[SetInfo]
    texts: seq[string]
    cellCount*: int

  OpCode = enum
    ocConst, ocCell, ocSlot, ocBin, ocNot, ocIf, ocCount, ocForall, ocExists

  Node = object
    code: OpCode
    a, b: int            # ocConst: value. ocCell: variable. ocSlot: slot.
                         # quantifiers: slot and set. ocBin: ord of the operator
    kids: seq[int]

  Program = object
    nodes: seq[Node]
    problem: string

func findVarPos(m: Model, name: string): int =
  result = -1
  for i, v in m.vars:
    if v.name == name: return i

func setPos(l: Layout, name: string): int =
  result = -1
  for i, s in l.sets:
    if s.name == name: return i

func textId(l: var Layout, s: string): int =
  for i, t in l.texts:
    if t == s: return i
  l.texts.add s
  l.texts.len - 1

func initLayout*(m: Model): Layout =
  result = Layout(vars: @[], sets: @[], texts: @[], cellCount: 0)
  for c in m.constants:
    if c.isRange:
      result.sets.add SetInfo(name: c.name, lo: c.lo, size: c.hi - c.lo + 1, elems: members(c))
    else:
      result.sets.add SetInfo(name: c.name, lo: 0, size: c.elems.len, elems: c.elems)
  for v in m.vars:
    var p = VarPlace(first: result.cellCount, dims: @[], count: 1)
    for s in indexSets(v):
      let k = setPos(result, s)
      if k >= 0:
        p.dims.add k
        p.count = p.count * result.sets[k].size
    result.cellCount = result.cellCount + p.count
    result.vars.add p
    if v.domain.kind == dkEnum:
      for x in v.domain.values: discard textId(result, x)

func add(p: var Program, n: Node): int =
  p.nodes.add n
  p.nodes.len - 1

func slotOf(names: seq[string], name: string): int =
  result = -1
  for i, n in names:
    if n == name: result = i

func elemPos(s: SetInfo, name: string): int =
  result = -1
  for i, x in s.elems:
    if x == name: return i

func compile(p: var Program, l: var Layout, m: Model, e: Expr, names: seq[string]): int =
  ## names: the bound names, by slot.
  case e.kind
  of ekBool: result = p.add Node(code: ocConst, a: (if e.boolVal: 1 else: 0), b: 0, kids: @[])
  of ekInt: result = p.add Node(code: ocConst, a: e.intVal, b: 0, kids: @[])
  of ekStr: result = p.add Node(code: ocConst, a: textId(l, e.name), b: 0, kids: @[])
  of ekParam:
    let s = slotOf(names, e.name)
    if s < 0: p.problem = "unbound name '" & e.name & "'"
    result = p.add Node(code: ocSlot, a: s, b: 0, kids: @[])
  of ekVar, ekIndex:
    let v = findVarPos(m, e.name)
    var kids: seq[int] = @[]
    for i, a in e.args:
      if a.kind == ekStr and v >= 0 and i < l.vars[v].dims.len:
        # one element, by its name
        let s = l.sets[l.vars[v].dims[i]]
        let pos = elemPos(s, a.name)
        if pos < 0: p.problem = "'" & a.name & "' is not in '" & s.name & "'"
        kids.add p.add Node(code: ocConst, a: s.lo + pos, b: 0, kids: @[])
      else: kids.add compile(p, l, m, a, names)
    if v < 0: p.problem = "unknown state variable '" & e.name & "'"
    elif kids.len != l.vars[v].dims.len: p.problem = "wrong number of indexes for '" & e.name & "'"
    result = p.add Node(code: ocCell, a: v, b: 0, kids: kids)
  of ekBin, ekNot, ekIf:
    var kids: seq[int] = @[]
    for a in e.args: kids.add compile(p, l, m, a, names)
    var n = Node(code: ocNot, a: 0, b: 0, kids: kids)
    if e.kind == ekBin:
      n.code = ocBin
      n.a = ord(e.op)
    elif e.kind == ekIf: n.code = ocIf
    result = p.add n
  of ekCount, ekForall, ekExists:
    var inner = names
    inner.add e.boundName
    let k = setPos(l, e.setName)
    if k < 0: p.problem = "unknown set '" & e.setName & "'"
    var kids: seq[int] = @[]
    for a in e.args: kids.add compile(p, l, m, a, inner)
    let code = if e.kind == ekCount: ocCount elif e.kind == ekForall: ocForall else: ocExists
    result = p.add Node(code: code, a: inner.len - 1, b: k, kids: kids)

func eval(p: Program, l: Layout, at: int, cells: seq[int], slots: var seq[int], bad: var bool): int

func cellAt(p: Program, l: Layout, v: int, kids: seq[int], cells: seq[int],
            slots: var seq[int], bad: var bool): int =
  ## The cell of variable v at the indexes kids; sets bad when an index is outside.
  let place = l.vars[v]
  var off = 0
  for i, k in kids:
    let s = l.sets[place.dims[i]]
    let pos = eval(p, l, k, cells, slots, bad) - s.lo
    if pos < 0 or pos >= s.size:
      bad = true
      return place.first
    off = off * s.size + pos
  place.first + off

func eval(p: Program, l: Layout, at: int, cells: seq[int], slots: var seq[int], bad: var bool): int =
  let n = p.nodes[at]
  result = 0
  case n.code
  of ocConst: result = n.a
  of ocSlot: result = slots[n.a]
  of ocCell: result = cells[cellAt(p, l, n.a, n.kids, cells, slots, bad)]
  of ocNot: result = 1 - eval(p, l, n.kids[0], cells, slots, bad)
  of ocIf:
    let c = eval(p, l, n.kids[0], cells, slots, bad)
    result = eval(p, l, (if c != 0: n.kids[1] else: n.kids[2]), cells, slots, bad)
  of ocBin:
    let x = eval(p, l, n.kids[0], cells, slots, bad)
    # and, or and implies decide on the left side alone when they can, as TLC does
    if n.a == ord(boAnd) and x == 0: return 0
    if n.a == ord(boOr) and x != 0: return 1
    if n.a == ord(boImplies) and x == 0: return 1
    let y = eval(p, l, n.kids[1], cells, slots, bad)
    if n.a == ord(boEq): result = ord(x == y)
    elif n.a == ord(boNeq): result = ord(x != y)
    elif n.a == ord(boLt): result = ord(x < y)
    elif n.a == ord(boLe): result = ord(x <= y)
    elif n.a == ord(boGt): result = ord(x > y)
    elif n.a == ord(boGe): result = ord(x >= y)
    elif n.a == ord(boAdd): result = x + y
    elif n.a == ord(boSub): result = x - y
    else: result = y
  of ocCount, ocForall, ocExists:
    let s = l.sets[n.b]
    while slots.len <= n.a: slots.add 0
    var hits = 0
    for i in 0 ..< s.size:
      slots[n.a] = s.lo + i
      if eval(p, l, n.kids[0], cells, slots, bad) != 0: inc hits
    if n.code == ocCount: result = hits
    elif n.code == ocForall: result = ord(hits == s.size)
    else: result = ord(hits > 0)

type
  UpdateCode = object
    v: int
    index: seq[int]
    each: bool
    value: int

  StepCode = object
    name: string
    params: seq[int]     # positions in Layout.sets
    guard: int           # -1: always enabled
    updates: seq[UpdateCode]

  Machine = object
    p: Program
    steps: seq[StepCode]
    invs: seq[int]
    invNames: seq[string]

func allowed(m: Model, l: Layout, v, value: int): bool =
  let d = m.vars[v].domain
  case d.kind
  of dkBool: result = value == 0 or value == 1
  of dkRange: result = value >= d.lo and value <= d.hi
  of dkEnum:
    result = false
    if value >= 0 and value < l.texts.len:
      for x in d.values:
        if x == l.texts[value]: result = true

func domainValues*(m: Model, l: Layout, v: int): seq[int] =
  ## The values of variable v, in the order of its type.
  result = @[]
  let d = m.vars[v].domain
  case d.kind
  of dkBool:
    result.add 0
    result.add 1
  of dkRange:
    for i in d.lo .. d.hi: result.add i
  of dkEnum:
    for x in d.values:
      for i, t in l.texts:
        if t == x: result.add i

func advance(at: var seq[int], sizes: seq[int]): bool =
  ## The next combination, false after the last one.
  var k = at.len - 1
  while k >= 0:
    inc at[k]
    if at[k] < sizes[k]: return true
    at[k] = 0
    dec k
  false

func placeOfVar*(l: Layout, v: int): int = l.vars[v].first
func cellsOfVar*(l: Layout, v: int): int = l.vars[v].count

func cellText*(m: Model, l: Layout, v, value: int): string =
  case m.vars[v].domain.kind
  of dkBool: result = if value != 0: "true" else: "false"
  of dkRange: result = $value
  of dkEnum: result = if value >= 0 and value < l.texts.len: l.texts[value] else: "?"

func parseCell*(m: Model, l: Layout, v: int, text: string): int =
  ## The value that cellText wrote, or -1 for a text the variable cannot have.
  ## -1 is not ambiguous: numbers are compared by their text.
  result = -1
  for x in domainValues(m, l, v):
    if cellText(m, l, v, x) == text: return x

func cellName*(m: Model, l: Layout, v, offset: int): string =
  ## "slotFree", or "status[B]" for one element.
  result = m.vars[v].name
  var parts: seq[string] = @[]
  var rest = offset
  var k = l.vars[v].dims.len - 1
  while k >= 0:
    let s = l.sets[l.vars[v].dims[k]]
    parts.add s.elems[rest mod s.size]
    rest = rest div s.size
    dec k
  k = parts.len - 1
  while k >= 0:
    result.add "[" & parts[k] & "]"
    dec k

func stateText*(m: Model, l: Layout, cells: seq[int]): string =
  ## "status[A]=Held status[B]=None slotFree=false"
  result = ""
  for v in 0 ..< m.vars.len:
    for i in 0 ..< l.vars[v].count:
      if result.len > 0: result.add " "
      result.add cellName(m, l, v, i) & "=" & cellText(m, l, v, cells[l.vars[v].first + i])

func initialCells*(m: Model, l0: Layout, limit: int, problems: var seq[string]): seq[seq[int]] =
  ## Every initial state.
  var l = l0
  var zero: seq[int] = @[]
  for i in 0 ..< l.cellCount: zero.add 0
  result = @[]
  result.add zero
  for vi in m.init:
    let v = findVarPos(m, vi.varName)
    let place = l.vars[v]
    if vi.isAny:
      let choices = domainValues(m, l, v)
      for c in 0 ..< place.count:
        var next: seq[seq[int]] = @[]
        for s in result:
          for x in choices:
            var t = s
            t[place.first + c] = x
            next.add t
        result = next
        if result.len > limit:
          problems.add "more than " & $limit & " initial states"
          return
    else:
      var p = Program(nodes: @[], problem: "")
      let names = initBinders(vi, place.dims.len)
      let code = compile(p, l, m, vi.value, names)
      if p.problem.len > 0:
        problems.add p.problem
        return
      var at: seq[int] = @[]
      var sizes: seq[int] = @[]
      for d in place.dims:
        at.add 0
        sizes.add l.sets[d].size
      var cell = place.first
      while true:
        var slots: seq[int] = @[]
        for i, d in place.dims: slots.add l.sets[d].lo + at[i]
        var bad = false
        let x = eval(p, l, code, zero, slots, bad)
        for i in 0 ..< result.len: result[i][cell] = x
        inc cell
        if not advance(at, sizes): break
  if m.initWhere.isSome:
    var p = Program(nodes: @[], problem: "")
    let code = compile(p, l, m, m.initWhere.get, @[])
    if p.problem.len > 0:
      problems.add p.problem
      return
    var kept: seq[seq[int]] = @[]
    for s in result:
      var slots: seq[int] = @[]
      var bad = false
      if eval(p, l, code, s, slots, bad) != 0: kept.add s
    result = kept

func buildMachine(m: Model, l: var Layout): Machine =
  result = Machine(p: Program(nodes: @[], problem: ""), steps: @[], invs: @[], invNames: @[])
  for t in m.transitions:
    var s = StepCode(name: t.name, params: @[], guard: -1, updates: @[])
    var names: seq[string] = @[]
    for q in t.params:
      s.params.add setPos(l, q.setName)
      names.add q.name
    if t.guard.isSome: s.guard = compile(result.p, l, m, t.guard.get, names)
    for u in t.updates:
      var uc = UpdateCode(v: findVarPos(m, u.varName), index: @[], each: u.binders.len > 0, value: 0)
      for ix in indexes(u): uc.index.add compile(result.p, l, m, ix, names)
      var inner = names
      for b in u.binders: inner.add b
      uc.value = compile(result.p, l, m, u.value, inner)
      s.updates.add uc
    result.steps.add s
  for inv in m.invariants:
    result.invs.add compile(result.p, l, m, inv.body, @[])
    result.invNames.add inv.name

func keyOf(cells: seq[int]): string =
  result = ""
  for x in cells:
    result.add $x
    result.add ' '

func brokenBy(m: Model, l: Layout, mc: Machine, cells: seq[int]): string =
  for v in 0 ..< m.vars.len:
    for i in 0 ..< l.vars[v].count:
      if not allowed(m, l, v, cells[l.vars[v].first + i]): return "TypeOK"
  for i, inv in mc.invs:
    var slots: seq[int] = @[]
    var bad = false
    if eval(mc.p, l, inv, cells, slots, bad) == 0 or bad: return mc.invNames[i]
  ""

func explore*(m: Model, starts: seq[Known], limit: int, withMoves = false): Exploration =
  ## Every state the transitions reach from starts. Stops at the first state that
  ## violates an invariant or leaves a domain.
  result = Exploration(problems: validate(m), finished: false, states: @[], violated: "",
                       witness: Known(cells: @[], trail: ""), moves: @[])
  if m.propsInvariants.len > 0:
    result.problems.add "'" & m.propsInvariants[0] & "' is written in TLA+, which only an external checker reads"
  if result.problems.len > 0: return
  var l = initLayout(m)
  let mc = buildMachine(m, l)
  if mc.p.problem.len > 0:
    result.problems.add mc.p.problem
    return
  var seen = initTable[string, int]()
  for s in starts:
    let k = keyOf(s.cells)
    if seen.hasKey(k): continue
    seen[k] = result.states.len
    result.states.add s
    result.violated = brokenBy(m, l, mc, s.cells)
    if result.violated.len > 0:
      result.witness = s
      return
  var at = 0
  while at < result.states.len:
    let cur = result.states[at]
    inc at
    for step in mc.steps:
      var pos: seq[int] = @[]
      var sizes: seq[int] = @[]
      for d in step.params:
        pos.add 0
        sizes.add l.sets[d].size
      while true:
        var slots: seq[int] = @[]
        for i, d in step.params: slots.add l.sets[d].lo + pos[i]
        var bad = false
        if step.guard < 0 or eval(mc.p, l, step.guard, cur.cells, slots, bad) != 0:
          var next = cur.cells
          for u in step.updates:
            let place = l.vars[u.v]
            if u.each:
              var ip: seq[int] = @[]
              var isz: seq[int] = @[]
              for d in place.dims:
                ip.add 0
                isz.add l.sets[d].size
              var cell = place.first
              while true:
                var inner: seq[int] = @[]
                for i in 0 ..< step.params.len: inner.add slots[i]
                for i, d in place.dims: inner.add l.sets[d].lo + ip[i]
                next[cell] = eval(mc.p, l, u.value, cur.cells, inner, bad)
                inc cell
                if not advance(ip, isz): break
            else:
              let cell = cellAt(mc.p, l, u.v, u.index, cur.cells, slots, bad)
              next[cell] = eval(mc.p, l, u.value, cur.cells, slots, bad)
          if bad:
            result.problems.add "an index in " & step.name & " is outside its set"
            return
          let k = keyOf(next)
          let isNew = not seen.hasKey(k)
          if isNew or withMoves:
            var label = step.name
            if step.params.len > 0:
              label.add "("
              for i, d in step.params:
                if i > 0: label.add " "
                label.add l.sets[d].elems[pos[i]]
              label.add ")"
            if withMoves:
              result.moves.add Move(at: at - 1, to: (if isNew: result.states.len else: seen.getOrDefault(k, 0)), label: label)
            if not isNew:
              if not advance(pos, sizes): break
              continue
            seen[k] = result.states.len
            let known = Known(cells: next, trail: cur.trail & ", " & label)
            result.states.add known
            result.violated = brokenBy(m, l, mc, next)
            if result.violated.len > 0:
              result.witness = known
              return
            if result.states.len > limit:
              result.problems.add "more than " & $limit & " states"
              return
        if not advance(pos, sizes): break
  result.finished = true

func explore*(m: Model, limit = defaultLimit, withMoves = false): Exploration =
  ## Every state the model reaches from its initial states.
  var problems = validate(m)
  var starts: seq[Known] = @[]
  if problems.len == 0:
    for c in initialCells(m, initLayout(m), limit, problems): starts.add Known(cells: c, trail: "Init")
  if problems.len > 0:
    return Exploration(problems: problems, finished: false, states: @[], violated: "",
                       witness: Known(cells: @[], trail: ""), moves: @[])
  explore(m, starts, limit, withMoves)

# ---- from one type to another ----

type
  Converter* = object
    ## Values for the variables of a model, computed from the state of another one.
    problem*: string     # why it cannot be read
    source: Model        # its sets and those of the model that gets the values
    layout: Layout
    p: Program
    cells: seq[int]      # for each cell of the model that gets the values: the node ...
    slots: seq[seq[int]] # ... and the values of the bound names

func readConversion*(source, m: Model, values: seq[Update]): Converter =
  ## values: what every variable of m becomes. They read the variables of source.
  result = Converter(problem: "", source: source, layout: Layout(vars: @[], sets: @[], texts: @[], cellCount: 0),
                     p: Program(nodes: @[], problem: ""), cells: @[], slots: @[])
  for c in m.constants:
    var known = false
    for d in source.constants:
      if d.name == c.name:
        known = true
        if members(d) != members(c):
          result.problem = "the conversion cannot be read: '" & c.name & "' means two things"
          return
    if not known: result.source.constants.add c
  result.layout = initLayout(result.source)
  let target = initLayout(m)
  for i in 0 ..< target.cellCount:
    result.cells.add -1
    result.slots.add @[]
  for u in values:
    let v = findVarPos(m, u.varName)
    if v < 0:
      result.problem = "the conversion gives a value to '" & u.varName & "', which is no field"
      return
    let place = target.vars[v]
    let code = compile(result.p, result.layout, result.source, u.value, u.binders)
    var fixed: seq[int] = @[]       # the position of a named element
    for i, ix in indexes(u):
      var pos = -1
      if ix.kind == ekStr and i < place.dims.len: pos = elemPos(target.sets[place.dims[i]], ix.name)
      if pos < 0 and result.p.problem.len == 0: result.p.problem = "an index of '" & u.varName & "' is not an element of its set"
      fixed.add pos
    if (fixed.len > 0 or u.binders.len == 0) and fixed.len != place.dims.len or
       u.binders.len > 0 and u.binders.len != place.dims.len:
      if result.p.problem.len == 0: result.p.problem = "wrong number of indexes for '" & u.varName & "'"
    if result.p.problem.len > 0:
      result.problem = "the conversion cannot be read: " & result.p.problem
      return
    var at: seq[int] = @[]
    var sizes: seq[int] = @[]
    for d in place.dims:
      at.add 0
      sizes.add target.sets[d].size
    var cell = place.first
    while true:
      var here = true
      for i, f in fixed:
        if at[i] != f: here = false
      if here:
        if result.cells[cell] >= 0:
          result.problem = "the conversion says twice what '" & cellName(m, target, v, cell - place.first) & "' becomes"
          return
        result.cells[cell] = code
        if u.binders.len > 0:
          for i, d in place.dims: result.slots[cell].add target.sets[d].lo + at[i]
      inc cell
      if not advance(at, sizes): break
  for v in 0 ..< m.vars.len:
    for i in 0 ..< target.vars[v].count:
      if result.cells[target.vars[v].first + i] < 0:
        result.problem = "the conversion does not say what '" & cellName(m, target, v, i) & "' becomes"
        return

func converted*(c: Converter, m: Model, l: Layout, cells: seq[int], problem: var string): seq[int] =
  ## The state of m, whose layout is l, for a state of the source.
  result = @[]
  for v in 0 ..< m.vars.len:
    for i in 0 ..< l.vars[v].count:
      let at = l.vars[v].first + i
      var slots = c.slots[at]
      var bad = false
      let x = eval(c.p, c.layout, c.cells[at], cells, slots, bad)
      if bad:
        problem = "the conversion of '" & cellName(m, l, v, i) & "' uses an index that is outside its set"
        return
      var text = $x
      if m.vars[v].domain.kind == dkBool and (x == 0 or x == 1): text = if x == 1: "true" else: "false"
      elif m.vars[v].domain.kind == dkEnum: text = if x >= 0 and x < c.layout.texts.len: c.layout.texts[x] else: "?"
      let y = parseCell(m, l, v, text)
      if cellText(m, l, v, y) != text:
        problem = "the conversion gives '" & cellName(m, l, v, i) & "' the value " & text & ", which its type does not have"
        return
      result.add y
