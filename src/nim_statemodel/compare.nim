## Do two models do the same? One is what is wanted, the other for example what the plugin read
## in the code. They are followed side by side from the beginning, so the first difference is
## the one with the fewest steps before it. Decisions: docs/design.md.
import std/[strutils, tables]
import model, explore

type
  Moves* = object
    ## All that a model can do, without how it says it.
    cells*: seq[string]        # "status[A]", "slotFree"
    states*: seq[seq[string]]  # the value of every cell
    starts*: int               # so many of the states are initial ones
    moves*: seq[Move]          # only those that change something

  Difference* = object
    same*: bool
    unlike*: string            # not empty: the states themselves are of another kind
    path*: seq[string]         # the steps from the beginning to state
    state*: string
    step*: string              # what differs there; empty: the beginning itself does
    wanted*, found*: seq[string]  # the state after it. None: nothing changes

const header = "statemodel-moves 1"

func movesOf*(m: Model, problem: var string, acts: seq[string] = @[], limit = defaultLimit): Moves =
  ## acts: for every transition the name of the act that it is a part of, when several
  ## transitions say together what one act does. Else each is an act of its own.
  result = Moves(cells: @[], states: @[], starts: 0, moves: @[])
  problem = ""
  if acts.len > 0 and acts.len != m.transitions.len:
    problem = "there are " & $acts.len & " names for " & $m.transitions.len & " transitions"
    return
  for p in validate(m): problem = p
  if problem.len > 0: return
  let l = initLayout(m)
  var ignored: seq[string] = @[]
  var starts: seq[Known] = @[]
  for c in initialCells(m, l, limit, ignored): starts.add Known(cells: c, trail: "Init")
  for p in ignored: problem = p
  if problem.len > 0: return
  let e = explore(m, starts, limit, true)
  if e.problems.len > 0:
    problem = e.problems[0]
    return
  if e.violated.len > 0:
    problem = "'" & e.violated & "' does not always hold: " & e.witness.trail
    return
  var cellVar: seq[int] = @[]
  for v in 0 ..< m.vars.len:
    for i in 0 ..< cellsOfVar(l, v):
      result.cells.add cellName(m, l, v, i)
      cellVar.add v
  for s in e.states:
    var row: seq[string] = @[]
    for i, x in s.cells: row.add cellText(m, l, cellVar[i], x)
    result.states.add row
    if s.trail == "Init": inc result.starts
  for x in e.moves:
    if x.at == x.to: continue
    var y = x
    for i, t in m.transitions:
      if i < acts.len and (x.label == t.name or x.label.startsWith(t.name & "(")):
        y.label = acts[i] & x.label.substr(t.name.len)
        break
    result.moves.add y

func toText*(v: Moves): string =
  result = header & "\ncells " & v.cells.join(" ") & "\nstarts " & $v.starts & "\n"
  for s in v.states: result.add "state " & s.join(" ") & "\n"
  for x in v.moves: result.add "move " & $x.at & " " & $x.to & " " & x.label & "\n"
  result.add "end\n"

func position(s: string, below: int): int =
  ## -1 for anything that is not the position of a state.
  result = 0
  if s.len == 0 or s.len > 9: return -1
  for c in s:
    if c notin {'0'..'9'}: return -1
    result = result * 10 + (ord(c) - ord('0'))
  if result >= below: result = -1

func parseMoves*(text: string, problem: var string): Moves =
  ## Reads what toText wrote; anything else is a problem.
  result = Moves(cells: @[], states: @[], starts: 0, moves: @[])
  problem = ""
  let lines = text.split('\n')
  if lines.len < 4 or lines[0] != header or not lines[1].startsWith("cells ") or not lines[2].startsWith("starts "):
    problem = "it does not say what a model does"
    return
  result.cells = lines[1].substr(6).split(' ')
  var ended = false
  for i in 3 ..< lines.len:
    let line = lines[i]
    if line.len == 0 and i == lines.len - 1: continue
    let bad = "line " & $(i + 1) & " cannot be read"
    if ended: problem = bad
    elif line == "end": ended = true
    elif line.startsWith("state "):
      result.states.add line.substr(6).split(' ')
      if result.states[result.states.len - 1].len != result.cells.len: problem = bad
    elif line.startsWith("move "):
      let parts = line.split(' ')
      if parts.len < 4: problem = bad
      else:
        let x = Move(at: position(parts[1], result.states.len), to: position(parts[2], result.states.len),
                     label: line.substr(7 + parts[1].len + parts[2].len))
        if x.at < 0 or x.to < 0: problem = bad
        result.moves.add x
    else: problem = bad
    if problem.len > 0: return
  result.starts = position(lines[2].substr(7), result.states.len + 1)
  if not ended or result.starts < 1: problem = "its end is missing"

func plainName(label: string): string =
  ## Names of acts count without case and underscores, as Nim compares them; elements as they are.
  result = ""
  var inName = true
  for c in label:
    if c == '(': inName = false
    if not inName: result.add c
    elif c != '_': result.add toLowerAscii(c)

type Side = object
  text: seq[string]                      # of every state, its cells in the order of the first side
  after: seq[seq[(string, string, int)]] # of every state: the act, how it is written, where it leads

func side(v: Moves, cells: seq[string]): Side =
  result = Side(text: @[], after: @[])
  var order: seq[int] = @[]
  for c in cells:
    for i, d in v.cells:
      if d == c: order.add i
  for s in v.states:
    var parts: seq[string] = @[]
    for i, at in order: parts.add cells[i] & "=" & s[at]
    result.text.add parts.join(" ")
    result.after.add @[]
  for x in v.moves: result.after[x.at].add (plainName(x.label), x.label, x.to)

func leadsTo(s: Side, at: int, act: string): seq[string] =
  ## Every state after the act, each once and in one order.
  result = @[]
  for (name, label, to) in s.after[at]:
    if name != act: continue
    var i = 0
    while i < result.len and result[i] < s.text[to]: inc i
    if i < result.len and result[i] == s.text[to]: continue
    var more: seq[string] = @[]          # nimony has no insert
    for k in 0 ..< i: more.add result[k]
    more.add s.text[to]
    for k in i ..< result.len: more.add result[k]
    result = more

func has(list: seq[string], x: string): bool =
  result = false
  for y in list:
    if x == y: result = true

func difference*(wanted, found: Moves): Difference =
  ## The first one that shows, or same.
  result = Difference(same: false, unlike: "", path: @[], state: "", step: "", wanted: @[], found: @[])
  for c in wanted.cells:
    if not has(found.cells, c): result.unlike = "'" & c & "' is only in the first"
  for c in found.cells:
    if not has(wanted.cells, c): result.unlike = "'" & c & "' is only in the second"
  if result.unlike.len > 0: return
  let a = side(wanted, wanted.cells)
  let b = side(found, wanted.cells)
  var theirs = initTable[string, int]()
  for i, t in b.text: theirs[t] = i
  for i in 0 ..< wanted.starts: result.wanted.add a.text[i]
  for i in 0 ..< found.starts: result.found.add b.text[i]
  for x in result.wanted:
    if not has(result.found, x): return
  for x in result.found:
    if not has(result.wanted, x): return
  result.wanted = @[]
  result.found = @[]
  # As long as nothing differs, both are in the same state, and it is known where the other has it.
  var queue: seq[int] = @[]
  var parent = initTable[int, (int, string)]()
  for i in 0 ..< wanted.starts:
    queue.add i
    parent[i] = (-1, "")
  var next = 0
  while next < queue.len:
    let at = queue[next]
    let there = theirs.getOrDefault(a.text[at], 0)
    inc next
    var labels: seq[(string, string)] = @[]
    for (name, label, to) in a.after[at]: labels.add (name, label)
    for (name, label, to) in b.after[there]: labels.add (name, label)
    for (name, label) in labels:
      let x = leadsTo(a, at, name)
      let y = leadsTo(b, there, name)
      if x == y: continue
      result.step = label
      result.state = a.text[at]
      result.wanted = x
      result.found = y
      var backwards: seq[string] = @[]
      var back = at
      while back >= 0:
        let (before, by) = parent.getOrDefault(back, (-1, ""))
        if before >= 0: backwards.add by
        back = before
      for k in 0 ..< backwards.len: result.path.add backwards[backwards.len - 1 - k]
      return
    for (name, label, to) in a.after[at]:
      if not parent.hasKey(to):
        parent[to] = (at, label)
        queue.add to
  result.same = true
