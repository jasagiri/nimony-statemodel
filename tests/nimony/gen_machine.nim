## Writes a random state machine as a nimony program, twice: real.nim runs the procs
## themselves and prints every state they reach, model.nim has the same procs under the
## plugin. tools/check_extraction.sh compares the two. SPEC: DF-1
## next.nim is a second version of model.nim, and pair.nim runs the procs of the first
## version and then, from every state they reached, those of the second.
## SPEC: DF-2
##
##   gen_machine <seed> <dir>
import std/[os, random, strutils]

var r: Rand
var depth = 0

proc pick(xs: varargs[string]): string = xs[r.rand(xs.high)]

type Scope = object
  users: seq[string]     # names of index values
  modes: seq[string]     # names of Mode values: let variables
  inLoop: string         # the loop's name, "" outside

proc mode(s: Scope): string =
  case r.rand(5)
  of 0: "g.mode"
  of 1:
    if s.users.len > 0: "g.st[" & pick(s.users) & "]" else: "g.mode"
  of 2:
    if s.modes.len > 0: pick(s.modes) else: pick("Red", "Green", "Blue")
  else: pick("Red", "Green", "Blue")

proc cond(s: Scope, d = 0): string =
  let k = r.rand(if d > 1: 7 else: 11)
  case k
  of 0: "g.flag"
  of 1: "not g.flag"
  of 2:
    if s.users.len > 0: "g.has[" & pick(s.users) & "]" else: "g.flag"
  of 3: "g.mode == " & mode(s)
  of 4: "g.mode != " & mode(s)
  of 5: "g.n " & pick("<", "<=", "==", ">", ">=", "!=") & " " & $r.rand(2)
  of 6:
    if s.users.len > 0: "g.st[" & pick(s.users) & "] == " & mode(s) else: "g.mode in {Red, Blue}"
  of 7:
    if s.users.len > 1: pick(s.users) & pick(" == ", " != ") & pick(s.users) else: "isRed(g)"
  of 8, 9: "(" & cond(s, d + 1) & pick(" and ", " or ") & cond(s, d + 1) & ")"
  of 10: "not (" & cond(s, d + 1) & ")"
  else: "g.mode in {" & pick("Red, Green", "Blue", "Green, Blue") & "}"

proc pad(): string = repeat("  ", depth)

proc statement(s: var Scope, last: bool): string

proc body(s: Scope, most: int): string =
  inc depth
  var inner = s
  result = ""
  let n = 1 + r.rand(most - 1)
  for i in 1 .. n: result.add statement(inner, i == n)
  dec depth

proc statement(s: var Scope, last: bool): string =
  let p = pad()
  let looped = s.inLoop.len > 0
  case r.rand(if depth > 3: 6 else: 13)
  of 0:
    if looped: p & "g.has[" & s.inLoop & "] = " & cond(s) & "\n"
    else: p & "g.flag = " & cond(s) & "\n"
  of 1, 2:
    if s.users.len > 0:
      p & "g.st[" & (if looped: s.inLoop else: pick(s.users)) & "] = " & mode(s) & "\n"
    else: p & "g.mode = " & mode(s) & "\n"
  of 3:
    if looped: p & "discard\n" else: p & "g.mode = " & mode(s) & "\n"
  of 4:
    if s.users.len > 0:
      p & "g.has[" & (if looped: s.inLoop else: pick(s.users)) & "] = " & pick("true", "false", cond(s)) & "\n"
    else: p & "g.flag = " & pick("true", "false") & "\n"
  of 5:
    if looped: p & "discard\n"
    else: p & pick("if g.n < 2: inc g.n", "if g.n > 0: dec g.n", "g.n = " & $r.rand(2)) & "\n"
  of 6:
    let name = "old" & $r.rand(1_000_000)
    let v = mode(s)
    s.modes.add name
    p & "let " & name & " {.used.} = " & v & "\n"
  of 7, 8:
    p & "if " & cond(s) & ":\n" & body(s, 3)
  of 9:
    p & "if " & cond(s) & ":\n" & body(s, 2) & p & "else:\n" & body(s, 2)
  of 10:
    p & "if " & cond(s) & ":\n" & body(s, 2) & p & "elif " & cond(s) & ":\n" & body(s, 2) &
      (if r.rand(1) == 0: p & "else:\n" & body(s, 2) else: "")
  of 11:
    p & "case " & pick("g.mode", (if s.users.len > 0: "g.st[" & pick(s.users) & "]" else: "g.mode")) & "\n" &
      p & "of Red:\n" & body(s, 2) & p & "of Green:\n" & (if r.rand(1) == 0: p & "  discard\n" else: body(s, 2)) &
      p & "else:\n" & body(s, 1)
  of 12:
    if looped: p & "discard\n"
    elif last: p & "return\n"
    else: p & "if " & cond(s) & ": return\n"
  else:
    if looped: p & "discard\n"
    else:
      var inner = s
      inner.inLoop = "w" & $r.rand(1_000_000)
      inner.users.add inner.inLoop
      p & "for " & inner.inLoop & " in Users:\n" & body(inner, 2)

proc invariant(): string =
  ## Weak ones, so that a good part of them holds.
  let no = Scope(users: @[], modes: @[], inLoop: "")
  let u = Scope(users: @["u"], modes: @[], inLoop: "")
  let uw = Scope(users: @["u", "w"], modes: @[], inLoop: "")
  case r.rand(4)
  of 0: "  " & cond(no) & " or " & cond(no) & " or " & cond(no) & "\n"
  of 1:
    "  for u in Users:\n    if " & cond(u) & " and " & cond(u) & " and " & cond(u) & ": return false\n  result = true\n"
  of 2:
    "  for u in Users:\n    for w in Users:\n      if u != w and " & cond(uw) & " and " & cond(uw) & " and " & cond(uw) &
      ": return false\n  result = true\n"
  of 3:
    "  var n = 0\n  for u in Users:\n    if " & cond(u) & ": inc n\n  result = n " &
      pick("<= 1", ">= 0", "<= 2", "!= 1") & " or " & cond(no) & "\n"
  else:
    "  if " & cond(no) & ": return " & cond(no) & "\n  for u in Users:\n    if " & cond(u) & ": return true\n  result = " & cond(no) & "\n"

const driver = """
var seen: seq[string] = @[]
var todo: seq[Gate] = @[]
var good = true

proc text(g: Gate): string =
  result = ""
  for u in Users:
    result.add $g.st[u]
    result.add " "
  for u in Users:
    result.add $g.has[u]
    result.add " "
  result.add $g.mode
  result.add " "
  result.add $g.flag
  result.add " "
  result.add $g.n

proc visit(g: Gate) =
  let t = text(g)
  for s in seen:
    if s == t: return
  seen.add t
  todo.add g
  if not wanted(g): good = false

proc run() =
  visit initGate()
  var at = 0
  while at < todo.len:
    let cur = todo[at]
    inc at
"""

const finish = """
run()
for s in seen: echo "state ", s
if good: echo "holds" else: echo "broken"
"""

proc main() =
  let seed = parseInt(paramStr(1))
  let dir = paramStr(2)
  r = initRand(seed)
  createDir dir
  let root = currentSourcePath().parentDir.parentDir.parentDir
  var procs = ""
  var calls = ""
  var nextProcs = ""       # the same signatures, other bodies
  var nextCalls = ""
  for i in 0 .. 1 + r.rand(2):
    let np = r.rand(2)
    let users = @["a", "b"][0 ..< np]
    let s = Scope(users: users, modes: @[], inLoop: "")
    let head = "(g: var Gate" & (if np > 0: "; " & users.join(", ") & ": Users" else: "") & ") =\n"
    let old = head & body(s, 4) & "\n"
    procs.add pick("proc", "func") & " step" & $i & old
    # One proc in three stays as it is.
    nextProcs.add "proc step" & $i & (if r.rand(2) == 0: old else: head & body(s, 4) & "\n")
    var one = ""
    var ind = "    "
    for u in users:
      one.add ind & "for " & u & " in Users:\n"
      ind.add "  "
    one.add ind & "block:\n" & ind & "  var t = cur\n" & ind & "  step" & $i & "(t" &
      (if np > 0: ", " & users.join(", ") else: "") & ")\n" & ind & "  visit t\n"
    calls.add one
    nextCalls.add one.replace("step" & $i, "next" & $i)
  let mode0 = pick("Red", "Green")
  let flag0 = pick("true", "false")
  let common = "    st: array[Users, Mode]\n    has: array[Users, bool]\n    mode: Mode = " & mode0 & "\n    flag: bool = " & flag0 &
    "\n    n: range[0..2]\n"
  let types = "import std/syncio\nimport \"" & root & "/src/nim_statemodel/marks\"\ntype\n  Users = enum\n    A, B\n" &
    "  Mode = enum\n    Red, Green, Blue\n"
  let start = "\ntemplate isRed(g: Gate): bool = g.mode == Red\n\nproc initGate(): Gate =\n" &
    "  result = Gate(st: [Red, Red], has: [false, false], mode: " & mode0 & ", flag: " & flag0 & ", n: 0)\n\n"
  let inv = invariant()
  writeFile dir / "model.nim", types & "  Gate {.plugin: \"" & root & "/plugins/nimony/statechart\".} = object\n" &
    common & start & "func wanted(g: Gate): bool {.mustHold.} =\n" & inv & "\n" & procs
  writeFile dir / "real.nim", "{.feature: \"assumeSync\".}\n" & types & "  Gate = object\n" & common & start & "func wanted(g: Gate): bool =\n" & inv &
    "\n" & procs & driver & calls & "\n" & finish
  writeFile dir / "next.nim", types & "  Gate {.plugin: \"" & root & "/plugins/nimony/statechart\".} = object\n" &
    common & start & "func wanted(g: Gate): bool {.mustHold.} =\n" & inv & "\n" & nextProcs
  writeFile dir / "pair.nim", "{.feature: \"assumeSync\".}\n" & types & "  Gate = object\n" & common & start &
    "func wanted(g: Gate): bool =\n" & inv & "\n" & procs & nextProcs.replace("proc step", "proc next") & driver & calls &
    "\nproc runNext() =\n  var at = 0\n  while at < todo.len:\n    let cur = todo[at]\n    inc at\n" & nextCalls &
    "\nrun()\nrunNext()\nfor s in seen: echo \"state \", s\nif good: echo \"holds\" else: echo \"broken\"\n"

main()
