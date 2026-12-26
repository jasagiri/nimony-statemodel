## Decides whether a new version may take over from a program that is running. The
## program is in a state that the versions before could reach, which the new version alone
## may never reach, so the new version is checked from there and not only from its own
## initial states. Decisions: docs/design.md and, for a state whose type
## changes, docs/design.md.
import std/strutils
import model, explore

type
  RunVar* = object
    name*: string
    indexes*: seq[string]   # the elements of each index set, joined by ","
    kind*: DomainKind
    values*: seq[string]    # dkEnum: in the order of the type
    lo*, hi*: int

  RunState = object
    cells: seq[string]
    trail: string

  Running* = object
    ## What is known about the program that runs: the states it may be in.
    live*: bool             # false: no program runs yet
    machine*: string
    replaces*: string       # the machine whose state was converted to get here, or ""
    vars*: seq[RunVar]
    steps*: seq[string]     # the signature of every transition
    states: seq[RunState]
    carried*: seq[(seq[string], seq[string])]  # what the conversion made of each state,
                            # both with the cells in the order of the fields

  Conversion* = object
    ## Turns the state of another version into the new type.
    source*: Model          # the old type as the new version has it: name, constants, vars
    values*: seq[Update]    # what every variable becomes; the values read those of source

  Takeover* = object
    problems*: seq[string]  # why the new version may not take over; empty: it may
    next*: Running          # what is known after it has

const header = "statemodel-running 1"

func idle*(): Running = Running(live: false, machine: "", replaces: "", vars: @[], steps: @[], states: @[], carried: @[])

func stateCount*(r: Running): int = r.states.len

func toText*(r: Running): string =
  result = header & "\n"
  if not r.live: return
  result.add "machine " & r.machine & "\n"
  if r.replaces.len > 0: result.add "replaces " & r.replaces & "\n"
  for v in r.vars:
    var d = "bool"
    if v.kind == dkEnum: d = "enum " & v.values.join(",")
    elif v.kind == dkRange: d = "range " & $v.lo & " " & $v.hi
    result.add "var " & v.name & "|" & v.indexes.join(";") & "|" & d & "\n"
  for s in r.steps: result.add "step " & s & "\n"
  for s in r.states: result.add "state " & s.cells.join(" ") & "|" & s.trail & "\n"
  for (was, now) in r.carried: result.add "carried " & was.join(" ") & "|" & now.join(" ") & "\n"
  result.add "end\n"

func number(s: string, ok: var bool): int =
  result = 0
  var i = 0
  let negative = s.len > 0 and s[0] == '-'
  if negative: i = 1
  if i >= s.len or s.len > 9: ok = false
  while i < s.len:
    if s[i] in {'0'..'9'}: result = result * 10 + (ord(s[i]) - ord('0'))
    else: ok = false
    inc i
  if negative: result = -result

func splitOn(s: string, sep: char): seq[string] =
  ## Like split, but nothing at all gives no parts.
  result = @[]
  if s.len == 0: return
  var part = ""
  for c in s:
    if c == sep:
      result.add part
      part = ""
    else: part.add c
  result.add part

func tail(s: string, start: int): string =
  result = ""
  for i in start ..< s.len: result.add s[i]

func parseRunning*(text: string, problem: var string): Running =
  ## Reads what toText wrote. Anything else is a problem: a file that was cut short must
  ## not pass for a program with fewer states.
  result = idle()
  problem = ""
  let lines = splitOn(text, '\n')
  if lines.len == 0 or lines[0] != header:
    problem = "it is not a file of this version"
    return
  var ended = false
  for i in 1 ..< lines.len:
    let line = lines[i]
    if line.len == 0: continue
    if ended: problem = "text after its end"
    result.live = true
    if line.startsWith("machine "): result.machine = tail(line, 8)
    elif line.startsWith("replaces "): result.replaces = tail(line, 9)
    elif line.startsWith("step "): result.steps.add tail(line, 5)
    elif line == "end": ended = true
    elif line.startsWith("carried "):
      let parts = splitOn(tail(line, 8), '|')
      if parts.len != 2:
        problem = "line " & $(i + 1) & " cannot be read"
        return
      result.carried.add (splitOn(parts[0], ' '), splitOn(parts[1], ' '))
    elif line.startsWith("var "):
      let parts = splitOn(tail(line, 4), '|')
      if parts.len != 3:
        problem = "line " & $(i + 1) & " cannot be read"
        return
      var v = RunVar(name: parts[0], indexes: splitOn(parts[1], ';'), kind: dkBool, values: @[], lo: 0, hi: 0)
      var ok = true
      if parts[2].startsWith("enum "):
        v.kind = dkEnum
        v.values = splitOn(tail(parts[2], 5), ',')
      elif parts[2].startsWith("range "):
        let ends = splitOn(tail(parts[2], 6), ' ')
        v.kind = dkRange
        if ends.len == 2:
          v.lo = number(ends[0], ok)
          v.hi = number(ends[1], ok)
        else: ok = false
      elif parts[2] != "bool": ok = false
      if not ok:
        problem = "line " & $(i + 1) & " cannot be read"
        return
      result.vars.add v
    elif line.startsWith("state "):
      let parts = splitOn(tail(line, 6), '|')
      if parts.len != 2:
        problem = "line " & $(i + 1) & " cannot be read"
        return
      result.states.add RunState(cells: splitOn(parts[0], ' '), trail: parts[1])
    else:
      problem = "line " & $(i + 1) & " cannot be read"
      return
  if result.live and not ended: problem = "its end is missing"

func describe(m: Model, v: StateVar): RunVar =
  result = RunVar(name: v.name, indexes: @[], kind: v.domain.kind, values: @[], lo: 0, hi: 0)
  for s in indexSets(v):
    for c in m.constants:
      if c.name == s: result.indexes.add members(c).join(",")
  case v.domain.kind
  of dkBool: discard
  of dkEnum: result.values = v.domain.values
  of dkRange:
    result.lo = v.domain.lo
    result.hi = v.domain.hi

func cellsOf(v: RunVar): int =
  result = 1
  for s in v.indexes: result = result * splitOn(s, ',').len

func remember(m: Model, steps: seq[string], states: seq[Known]): Running =
  result = Running(live: true, machine: m.name, replaces: "", vars: @[], steps: steps, states: @[], carried: @[])
  for v in m.vars: result.vars.add describe(m, v)
  let l = initLayout(m)
  for s in states:
    var r = RunState(cells: @[], trail: s.trail)
    for v in 0 ..< m.vars.len:
      for i in 0 ..< cellsOfVar(l, v): r.cells.add cellText(m, l, v, s.cells[placeOfVar(l, v) + i])
    result.states.add r

func startsWithAll(longer, shorter: seq[string]): bool =
  if shorter.len > longer.len: return false
  for i in 0 ..< shorter.len:
    if longer[i] != shorter[i]: return false
  true

func sameList(a, b: seq[string]): bool = a.len == b.len and startsWithAll(a, b)

func shapeProblems(old: Running, m: Model, steps, harmless: seq[string]): seq[string] =
  result = @[]
  for o in old.vars:
    var found = false
    for v in m.vars:
      if v.name != o.name: continue
      found = true
      let n = describe(m, v)
      if n.kind != o.kind: result.add "the type of '" & o.name & "' changed"
      elif not sameList(n.indexes, o.indexes): result.add "the index type of '" & o.name & "' changed"
      elif n.kind == dkEnum and not startsWithAll(n.values, o.values):
        result.add "the values that '" & o.name & "' had do not come first any more, in the same order"
    if not found: result.add "the field '" & o.name & "' is gone"
  # Code that is being executed goes on to call the version it knows of a proc that is
  # gone or has another signature. That version would work on states it was not checked on.
  for s in old.steps:
    var found = false
    for t in steps:
      if t == s: found = true
    for t in harmless:
      if t == s: found = true
    if not found: result.add "'" & s & "' is gone or has another signature, but code that is running can still call it"

func carryOver(old: Running, m: Model, l: Layout, problems: var seq[string]): seq[Known] =
  ## The states of old as the new version finds them. A new field is zeroed, or has its
  ## initial value if that is a constant; which one depends on the global, so both are taken.
  result = @[]
  var sources: seq[int] = @[]      # for each new variable the first cell in old, or -1
  for v in m.vars:
    var at = 0
    var source = -1
    for o in old.vars:
      if o.name == v.name: source = at
      at = at + cellsOf(o)
    sources.add source
  var ignored: seq[string] = @[]
  let inits = initialCells(m, l, defaultLimit, ignored)
  for s in old.states:
    var base: seq[int] = @[]
    for i in 0 ..< l.cellCount: base.add 0
    for v in 0 ..< m.vars.len:
      for i in 0 ..< cellsOfVar(l, v):
        let cell = placeOfVar(l, v) + i
        if sources[v] >= 0:
          let text = s.cells[sources[v] + i]
          let x = parseCell(m, l, v, text)
          if cellText(m, l, v, x) != text:
            problems.add "'" & m.vars[v].name & "' can be " & text & " now, which its new type does not have"
            return
          base[cell] = x
        elif m.vars[v].domain.kind == dkEnum: base[cell] = domainValues(m, l, v)[0]
    result.add Known(cells: base, trail: s.trail & ", RELOAD")
    for start in inits:
      var c = base
      var differs = false
      for v in 0 ..< m.vars.len:
        if sources[v] >= 0: continue
        for i in 0 ..< cellsOfVar(l, v):
          let cell = placeOfVar(l, v) + i
          if c[cell] != start[cell]: differs = true
          c[cell] = start[cell]
      if differs: result.add Known(cells: c, trail: s.trail & ", RELOAD")

func sameVar(a, b: RunVar): bool =
  a.name == b.name and a.kind == b.kind and a.lo == b.lo and a.hi == b.hi and
    sameList(a.indexes, b.indexes) and sameList(a.values, b.values)

func convertAll(old: Running, given: Conversion, m: Model, l: Layout, carried: var seq[(seq[string], seq[string])],
                problems: var seq[string]): seq[Known] =
  ## The states of old as the conversion leaves them.
  result = @[]
  let other = "the conversion takes a '" & old.machine & "' that is not the one the running program has: "
  if given.source.vars.len != old.vars.len:
    problems.add other & "the fields differ"
    return
  for i, v in given.source.vars:
    if not sameVar(describe(given.source, v), old.vars[i]):
      problems.add other & "'" & old.vars[i].name & "' differs"
      return
  let conv = readConversion(given.source, m, given.values)
  if conv.problem.len > 0:
    problems.add conv.problem
    return
  let sl = initLayout(given.source)
  for s in old.states:
    var cells: seq[int] = @[]
    for v in 0 ..< given.source.vars.len:
      for i in 0 ..< cellsOfVar(sl, v):
        let text = s.cells[placeOfVar(sl, v) + i]
        let x = parseCell(given.source, sl, v, text)
        if cellText(given.source, sl, v, x) != text:
          problems.add "the record of the running program is damaged"
          return
        cells.add x
    var problem = ""
    let next = converted(conv, m, l, cells, problem)
    if problem.len > 0:
      problems.add problem & ", for " & s.trail
      return
    result.add Known(cells: next, trail: s.trail & ", RELOAD (now " & stateText(m, l, next) & ")")
    var texts: seq[string] = @[]
    for v in 0 ..< m.vars.len:
      for i in 0 ..< cellsOfVar(l, v): texts.add cellText(m, l, v, next[placeOfVar(l, v) + i])
    carried.add (s.cells, texts)

func takeover*(old: Running, m: Model, steps: seq[string], limit = defaultLimit,
               harmless: seq[string] = @[], conversions: seq[Conversion] = @[]): Takeover =
  ## May the version described by m and steps replace the program that old describes?
  ## harmless: the signatures of the routines that take the machine and leave it alone. A
  ## transition may become one, and be gone in the version after that.
  ## conversions: how the state of an older version becomes one of this. The one that takes
  ## the machine that runs is used; without it the type may only grow. Code that still runs
  ## the old transitions does so on a state that is not converted yet, so with a conversion
  ## they may be gone.
  ## Without a running program this is the check of the version itself.
  result = Takeover(problems: @[], next: idle())
  let fresh = explore(m, limit)
  for p in fresh.problems: result.problems.add "it cannot be checked: " & p
  if result.problems.len > 0: return
  let l = initLayout(m)
  if fresh.violated.len > 0:
    result.problems.add "'" & fresh.violated & "' does not always hold: " & fresh.witness.trail &
      " leads to " & stateText(m, l, fresh.witness.cells)
    return
  if not old.live:
    result.next = remember(m, steps, fresh.states)
    return
  var given = -1
  var many = 0
  for i, c in conversions:
    if c.source.name == old.machine:
      given = i
      inc many
  if many > 1: result.problems.add "there are " & $many & " conversions from '" & old.machine & "'"
  elif many == 0 and old.machine != m.name:
    result.problems.add "the running program has the machine '" & old.machine &
      "', and nothing says how to turn it into a '" & m.name & "'"
  for s in old.states:
    var want = 0
    for v in old.vars: want = want + cellsOf(v)
    if s.cells.len != want:
      result.problems.add "the record of the running program is damaged"
      break
  if many == 0 and old.machine == m.name:
    for p in shapeProblems(old, m, steps, harmless): result.problems.add p
  if result.problems.len > 0: return
  var carried: seq[(seq[string], seq[string])] = @[]
  var starts = if given >= 0: convertAll(old, conversions[given], m, l, carried, result.problems)
               else: carryOver(old, m, l, result.problems)
  if result.problems.len > 0: return
  # A value can also be created after the reload, so the initial states count, too.
  for s in fresh.states: starts.add s
  let ex = explore(m, starts, limit)
  for p in ex.problems: result.problems.add "it cannot be checked: " & p
  if result.problems.len > 0: return
  if ex.violated.len > 0:
    result.problems.add "the running program could break '" & ex.violated & "': " &
      ex.witness.trail & " leads to " & stateText(m, l, ex.witness.cells)
    return
  result.next = remember(m, steps, ex.states)
  if given >= 0:
    result.next.replaces = old.machine
    result.next.carried = carried
