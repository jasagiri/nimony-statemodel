## What the plugin cannot see, because it looks at one module and runs only where a machine
## is known: the whole program, as plain nodes. No nimony API here.
## The rules WP-1 to WP-7: docs/design.md.
import std / [strutils, tables]
import extract

type
  Module* = object
    id*: string           # ends the module's symbols
    stmts*: seq[Node]
    std*: bool            # of the standard library

  Problem* = object
    module*: int          # position among the modules
    at*: int              # position among its statements
    text*: string

  Program = object
    leads: Table[string, string]      # a type from which a machine can be reached: which machine
    types: Table[string, Node]        # of every global, routine result and field, by its symbol
    machines: seq[string]             # those with invariants, by their symbols
    routines: Table[string, int]      # position in bodies, by symbol
    bodies: seq[Body]

  Body = object
    decl: Node
    module: int

func isProcType(n: Node): bool = n.isTag("proctype") or n.isTag("itertype") or n.isTag("params")

func reached(t: Node, p: Program): string =
  ## The machine that a value of type t is, has in it, or leads to; "" if none.
  if t.kind == nkSym: return p.leads.getOrDefault(t.text, "")
  result = ""
  if t.isProcType: return
  for k in t.kids:
    let m = reached(k, p)
    if m.len > 0: return m

func fieldKey(name, module: string): string = name & "@" & module

func isVariable(n: Node): bool =
  n.isTag("param") or n.isTag("gvar") or n.isTag("glet") or n.isTag("tvar") or n.isTag("tlet") or
    n.isTag("var") or n.isTag("let") or n.isTag("cursor") or n.isTag("result") or n.isTag("const")

func collectTypes(n: Node, module: string, outp: var Table[string, Node]) =
  if n.isVariable: outp[n.kid(0).text] = n.kid(3)
  elif n.isRoutine: outp[n.kid(0).text] = n.kid(5)
  elif n.isTag("fld"): outp[fieldKey(n.kid(0).text, module)] = n.kid(3)
  for k in n.kids: collectTypes(k, module, outp)

func typeOf(n: Node, p: Program, locals: Table[string, Node], known: var bool): Node =
  ## The declared type of an expression, as far as the declarations say it.
  result = emptyNode()
  if n.kind == nkSym:
    if n.text in locals: result = locals.getOrDefault(n.text, emptyNode())
    elif n.text in p.types: result = p.types.getOrDefault(n.text, emptyNode())
    else: known = false
  elif n.isTag("dot") or n.isTag("ddot"):
    let key = fieldKey(n.kid(1).text, n.kid(3).text)
    if key in p.types: result = p.types.getOrDefault(key, emptyNode())
    else: known = false
  elif n.isTag("hderef") or n.isTag("haddr") or n.isTag("deref") or n.isTag("par"):
    result = typeOf(n.kid(0), p, locals, known)      # what it leads to is what counts
  elif calleeOf(n).kind == nkSym:
    result = typeOf(n.kid(0), p, locals, known)
  else: known = false

func machineAt(n: Node, p: Program, locals: Table[string, Node]): string =
  ## The machine that the expression n leads to; "" if none. Where the type is not known,
  ## a machine anywhere in the expression counts.
  var known = true
  let t = typeOf(n, p, locals, known)
  if known: return reached(t, p)
  result = ""
  if n.kind == nkSym:
    result = p.leads.getOrDefault(n.text, "")
  else:
    for k in n.kids:
      let m = machineAt(k, p, locals)
      if m.len > 0: return m

func scanProgram(n: Node, p: Program, locals: Table[string, Node], module, at: int, outp: var seq[Problem]) =
  var m = ""
  if n.isTag("addr"):
    m = machineAt(n.kid(0), p, locals)
    if m.len > 0:
      outp.add Problem(module: module, at: at, text: "statechart " & m & ": the address of something that leads to a " & m &
        " is taken, so another thread could change it at the same time; share it as a global and use it in 'withLock'")
  elif n.isTag("cast") or ((n.isTag("conv") or n.isTag("hconv")) and n.kid(0).isTag("pointer")):
    m = reached(n.kid(0), p)
    if m.len == 0 and not n.kid(1).isTag("addr"): m = machineAt(n.kid(1), p, locals)
    if m.len > 0:
      outp.add Problem(module: module, at: at, text: "statechart " & m & ": a pointer is turned into something that leads to a " & m &
        ", or the other way round, so nobody knows who else has it; share it as a global and use it in 'withLock'")
  elif n.isTag("emit") or n.isTag("asm"):
    outp.add Problem(module: module, at: at, text: "'" & n.text & "' in a program whose invariants are checked could change a " &
      "machine unseen, and the native backend leaves it out; put the C into a file of its own and use {.compile.}")
  if m.len > 0: return
  for k in n.kids: scanProgram(k, p, locals, module, at, outp)

func findMarks(n: Node, machines: Table[string, bool], module, at: int, outp: var seq[Problem], strict: var seq[string]) =
  if (n.isRoutine or n.isTag("template")) and hasPragma(n, "mustHold"):
    var found = false
    for q in n.kid(4).kids:
      if q.kid(3).kind == nkSym and q.kid(3).text in machines:
        found = true
        strict.add q.kid(3).text
    if not found:
      outp.add Problem(module: module, at: at, text: "nobody checks the invariant '" & procName(n) &
        "': it takes no machine, which is an object type with {.plugin: \"…/statechart\".}")
  for k in n.kids: findMarks(k, machines, module, at, outp, strict)

func isPassive(routine: Node): bool = hasPragma(routine, "passive")

func routineAt(callee: Node, p: Program): int =
  if callee.kind == nkSym: p.routines.getOrDefault(callee.text, -1) else: -1

func isMachineItself(t: Node, p: Program): bool =
  ## A machine, or what the compiler follows to one without being asked.
  if t.isTag("mut") or t.isTag("out") or t.isTag("lent") or t.isTag("sink") or t.isTag("ref"):
    return isMachineItself(t.kid(0), p)
  result = false
  if t.kind == nkSym:
    for m in p.machines:
      if m == t.text: return true

func writesInto(place: Node, p: Program, locals: Table[string, Node]): string =
  ## The machine of which the assigned place is a part; "" if none.
  var known = true
  let t = typeOf(place, p, locals, known)
  if known and isMachineItself(t, p): return reached(t, p)
  if place.kind != nkTag or calleeOf(place).kind == nkSym: return ""
  result = writesInto(place.kid(0), p, locals)

func handsOver(arg: Node, p: Program, locals: Table[string, Node]): string =
  ## The machine that a call may change through this argument; "" if none.
  result = ""
  if arg.isTag("haddr"): result = machineAt(arg.kid(0), p, locals)
  elif arg.kind == nkSym and locals.getOrDefault(arg.text, emptyNode()).isTag("mut"):
    result = machineAt(arg, p, locals)

func changes(n: Node, p: Program, locals: seq[Table[string, Node]], module: int, passiveToo: bool,
             seen: var seq[string], by: var string): string =
  ## The machine that running n changes; "" if none is found. by: the routine called in n that
  ## does it, "" when n does it itself. What a .passive proc does counts only with passiveToo.
  result = ""
  if n.kind != nkTag or n.isRoutine or n.isTag("type") or n.isTag("template") or n.isTag("delay"): return
  if n.isTag("asgn"): result = writesInto(n.kid(0), p, locals[module])
  elif n.isTag("inc") or n.isTag("dec"): result = writesInto(n.kid(1), p, locals[module])
  if result.len > 0: return
  let callee = calleeOf(n)
  if callee.kind == nkSym:
    if callee.text.baseName == "delay": return        # starts a task of its own
    let at = routineAt(callee, p)
    let passive = at >= 0 and isPassive(p.bodies[at].decl)
    if passive == passiveToo:
      for a in n.kids:
        result = handsOver(a, p, locals[module])
        if result.len > 0:
          if passive: by = callee.text.baseName
          return
    if at >= 0 and (passiveToo or not passive) and callee.text notin seen:
      seen.add callee.text
      var inner = ""
      # behind the .passive call everything counts, before it only what leads there
      for k in p.bodies[at].decl.kids:
        result = changes(k, p, locals, p.bodies[at].module, passiveToo, seen, inner)
        if result.len == 0 and passive:
          var fresh: seq[string] = @[]
          result = changes(k, p, locals, p.bodies[at].module, false, fresh, inner)
        if result.len > 0:
          by = callee.text.baseName
          return
  for k in n.kids:
    result = changes(k, p, locals, module, passiveToo, seen, by)
    if result.len > 0: return

func jumps(n: Node, outp: var seq[string], labels: var seq[string]): bool =
  ## Collects where n jumps to and the labels in it. Result: it returns from its routine.
  result = false
  if n.isRoutine: return
  if n.isTag("ret"): return true
  if n.isTag("jmp"): outp.add n.kid0Text
  elif n.isTag("lab"): labels.add n.kid0Text
  for k in n.kids:
    if jumps(k, outp, labels): result = true

func takesOver(n: Node): bool =
  ## Calls maybeHotCodeReload, here and not in a routine that it calls.
  result = false
  if n.isRoutine: return
  let callee = calleeOf(n)
  if callee.kind == nkSym and callee.text.baseName == "maybeHotCodeReload": return true
  for k in n.kids:
    if takesOver(k): return true

func mentionsReload(n: Node): bool =
  ## Like takesOver, also in the routines in it.
  if takesOver(n): return true
  result = false
  for k in n.kids:
    if mentionsReload(k): return true

func outlivesVersion(loop: Node): bool =
  ## Nothing leaves the loop, or a new version takes over in it: then its own code may be
  ## that of an older version than the one that runs.
  if takesOver(loop): return true
  var targets: seq[string] = @[]
  var labels: seq[string] = @[]
  result = not jumps(loop, targets, labels)
  for t in targets:
    var inside = false
    for l in labels:
      if l == t: inside = true
    if not inside: result = false

func scanLoops(n: Node, p: Program, locals: seq[Table[string, Node]], module, at: int, passive: bool,
               outp: var seq[Problem]) =
  if n.isRoutine:
    if hasPragma(n, "lifted") or n.kid(3).isTag("typevars"): return
    for k in n.kids: scanLoops(k, p, locals, module, at, isPassive(n), outp)
    return
  if n.isTag("template") or n.isTag("type"): return
  if n.isTag("loop") and outlivesVersion(n):
    const why = ". A new version is certain to take over only where a .passive proc calls a .passive one; "
    var seen: seq[string] = @[]
    var by = ""
    var m = ""
    for k in n.kids:
      if m.len == 0: m = changes(k, p, locals, module, false, seen, by)
    if m.len > 0:
      outp.add Problem(module: module, at: at, text: "statechart " & m & ": a loop that goes on across versions changes a " & m &
        (if by.len == 0: " itself" & why & "move what the loop does into a .passive proc"
         else: " through '" & by & "'" & why & "make '" & by & "' .passive"))
      return
    if not passive:
      seen = @[]
      for k in n.kids:
        if m.len == 0: m = changes(k, p, locals, module, true, seen, by)
      if m.len > 0:
        outp.add Problem(module: module, at: at, text: "statechart " & m & ": a loop that goes on across versions changes a " & m &
          " through '" & by & "', but is not in a .passive proc itself" & why & "put the loop into a .passive proc")
        return
  for k in n.kids: scanLoops(k, p, locals, module, at, passive, outp)

func isMachineDecl(n: Node): bool =
  result = false
  if n.isTag("type"):
    for k in n.kids:
      if k.isTag("pragmas"):
        for q in k.kids:
          if q.isTag("plugin") and q.kid(0).kind == nkStr and q.kid(0).text.endsWith("statechart"): result = true

func checkProgram*(modules: seq[Module]): seq[Problem] =
  ## Every place where a machine with invariants could change unseen, and every invariant
  ## that nobody checks.
  result = @[]
  var machines = initTable[string, bool]()
  for m in modules:
    for s in m.stmts:
      if isMachineDecl(s): machines[s.kid0Text] = true
  var strict: seq[string] = @[]
  for i, m in modules:
    if m.std: continue
    for k, s in m.stmts: findMarks(s, machines, i, k, result, strict)
  if strict.len == 0: return

  var p = Program(leads: initTable[string, string](), types: initTable[string, Node](), machines: strict,
    routines: initTable[string, int](), bodies: @[])
  for s in strict: p.leads[s] = s.baseName
  var more = true
  while more:
    more = false
    for m in modules:
      for s in m.stmts:
        if s.isTag("type") and s.kid0Text notin p.leads:
          let r = reached(s.lastKid, p)
          if r.len > 0:
            p.leads[s.kid0Text] = r
            more = true
  for m in modules:
    # a name without a module is a local one, and others have the same
    var all = initTable[string, Node]()
    for s in m.stmts: collectTypes(s, m.id, all)
    for name, t in all.pairs:
      if name.endsWith("." & m.id) or name.endsWith("@" & m.id): p.types[name] = t
  for i, m in modules:
    if m.std: continue
    var locals = initTable[string, Node]()
    for s in m.stmts: collectTypes(s, m.id, locals)
    var holders: seq[string] = @[]
    for name, t in locals.pairs:
      if reached(t, p).len > 0: holders.add name
    for name, t in p.types.pairs:
      if reached(t, p).len > 0: holders.add name
    for k, s in m.stmts:
      if s.isTag("type") or s.isTag("comment") or s.isTag("template"): continue
      if s.isRoutine and hasPragma(s, "lifted"): continue      # the compiler's own =destroy and =copy
      scanProgram(s, p, locals, i, k, result)
    for f in sharedUnlocked(m.stmts, strict[0].baseName, holders):
      result.add Problem(module: i, at: f.at, text: "statechart " & strict[0].baseName & ": " & f.text)

  # Loops count only in a program whose code can be replaced while it runs.
  var replaceable = false
  var perModule: seq[Table[string, Node]] = @[]
  for i, m in modules:
    var locals = initTable[string, Node]()
    for s in m.stmts:
      collectTypes(s, m.id, locals)
      if m.std: continue
      if mentionsReload(s): replaceable = true
      if s.isRoutine:
        p.routines[s.kid0Text] = p.bodies.len
        p.bodies.add Body(decl: s, module: i)
    perModule.add locals
  if not replaceable: return
  for i, m in modules:
    if m.std: continue
    for k, s in m.stmts: scanLoops(s, p, perModule, i, k, false, result)

func lostMachines*(modules: seq[Module], running, replaced: seq[string]): seq[string] =
  ## The machines that the running program has and of which this version says nothing: a
  ## machine whose type has another name now would else pass for a new one.
  ## running: what the program has. replaced: what a conversion of this version takes.
  result = @[]
  var machines = initTable[string, bool]()
  for m in modules:
    for s in m.stmts:
      if isMachineDecl(s): machines[s.kid0Text] = true
  var strict: seq[string] = @[]
  var unread: seq[Problem] = @[]
  for i, m in modules:
    if m.std: continue
    for k, s in m.stmts: findMarks(s, machines, i, k, unread, strict)
  for r in running:
    var known = false
    for s in strict:
      if s.baseName == r: known = true
    for s in replaced:
      if s == r: known = true
    if not known: result.add r
