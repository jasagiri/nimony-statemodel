## What the plugin cannot see, because it looks at one module and runs only where a machine
## is known: the whole program, as plain nodes. No nimony API here.
## The rules WP-1 to WP-7: docs/design.md. WP-8: docs/design.md.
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
    decls: Table[string, Node]        # what a type stands for, by its symbol
    globals: seq[string]              # variables that every thread can reach
    shared: Table[string, bool]       # the types that a global leads to
    sharesAny: bool                   # a global leads to a closure, which may have captured anything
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

func bare(t: Node): Node =
  ## The type without how it is passed.
  result = t
  while result.isTag("mut") or result.isTag("out") or result.isTag("lent") or result.isTag("sink"): result = result.kid(0)

func fieldIn(t: Node, name: string, p: Program, depth: int): Node =
  ## The type of the field of that name in t, which may be a ref to the object. An instance
  ## of a generic is declared where it is used, so the module that the field names does not find it.
  let b = bare(t)
  if depth > 20: return emptyNode()
  if b.kind == nkSym: return fieldIn(p.decls.getOrDefault(b.text, emptyNode()), name, p, depth + 1)
  if b.isTag("ref") or b.isTag("ptr"): return fieldIn(b.kid(0), name, p, depth + 1)
  result = emptyNode()
  if b.isTag("fld") and b.kid(0).text == name: return b.kid(3)
  if b.kind == nkTag and not b.isTag("fld") and not b.isProcType:
    for k in b.kids:
      if k.kind == nkTag or (b.isTag("object") and k.kind == nkSym):
        result = fieldIn(k, name, p, depth + 1)
        if result.kind != nkEmpty: return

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
    var baseKnown = true
    let base = typeOf(n.kid(0), p, locals, baseKnown)
    if baseKnown: result = fieldIn(base, n.kid(1).text, p, 0)
    let key = fieldKey(n.kid(1).text, n.kid(3).text)
    if result.kind != nkEmpty: discard
    elif key in p.types: result = p.types.getOrDefault(key, emptyNode())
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

func owned(t: Node, p: Program, depth: int): string =
  ## The machine that belongs to a value of type t: in it or in its elements, but not behind a ref.
  result = ""
  let b = bare(t)
  if depth > 20 or b.isTag("ref") or b.isProcType: return
  if b.kind == nkSym:
    if b.text notin p.leads: return
    for m in p.machines:
      if m == b.text: return b.text.baseName
    return owned(p.decls.getOrDefault(b.text, emptyNode()), p, depth + 1)
  for k in b.kids:
    result = owned(k, p, depth + 1)
    if result.len > 0: return

func isRef(t: Node, p: Program, depth: int): bool =
  let b = bare(t)
  b.isTag("ref") or (b.kind == nkSym and depth < 20 and isRef(p.decls.getOrDefault(b.text, emptyNode()), p, depth + 1))

func isSharedRef(t: Node, p: Program): bool =
  ## A ref to something that a global leads to, so two threads may have it.
  if not isRef(t, p, 0): return false
  if p.sharesAny: return true
  var b = bare(t)
  if b.isTag("ref"): b = bare(b.kid(0))
  b.kind == nkSym and b.text in p.shared

func hasClosure(t: Node): bool =
  result = t.isTag("closure")
  for k in t.kids:
    if hasClosure(k): return true

func behind(t: Node, p: Program, depth: int): Node =
  ## What a ref of type t refers to; t itself if it is none.
  let b = bare(t)
  if b.isTag("ref"): return b.kid(0)
  if b.kind == nkSym and depth < 20 and isRef(b, p, 0): return behind(p.decls.getOrDefault(b.text, emptyNode()), p, depth + 1)
  result = b

func share(t: Node, p: var Program) =
  ## Notes every type that a value of type t leads to.
  if t.isTag("proctype") or t.isTag("itertype"):
    if hasClosure(t): p.sharesAny = true
  elif t.kind == nkSym:
    if t.text notin p.shared:
      p.shared[t.text] = true
      let d = p.decls.getOrDefault(t.text, emptyNode())
      share(d, p)
      var heirs: seq[string] = @[]      # may be behind the same ref
      for name, other in p.decls.pairs:
        var o = other
        if o.isTag("ref"): o = o.kid(0)
        if o.isTag("object") and o.kid(0).kind == nkSym and o.kid(0).text == t.text: heirs.add name
      for h in heirs: share(Node(kind: nkSym, text: h, ival: 0, kids: @[]), p)
  else:
    for k in t.kids: share(k, p)

func sharedPlace(n: Node, p: Program, locals: Table[string, Node]): string =
  ## The machine that n takes out of what threads share; "" if none.
  result = ""
  var known = true
  if n.kind == nkSym:
    for g in p.globals:
      if g == n.text: return owned(typeOf(n, p, locals, known), p, 0)
  elif n.isTag("dot") or n.isTag("ddot") or n.isTag("deref") or n.isTag("hderef"):
    let base = typeOf(n.kid(0), p, locals, known)
    if known and not isSharedRef(base, p): return
    let t = if n.isTag("dot") or n.isTag("ddot"): typeOf(n, p, locals, known) else: behind(base, p, 0)
    result = owned(t, p, 0)

func scanUnlocked(n: Node, p: Program, locals: Table[string, Node], module, at: int, locked: bool, outp: var seq[Problem]) =
  ## WP-8. A compiled module does not say that the feature "assumeSync" let it use globals
  ## freely, so this asks of every module of a program with threads.
  if not locked:
    let m = sharedPlace(n, p, locals)
    if m.len > 0:
      if outp.len == 0 or outp[outp.len - 1].at != at or outp[outp.len - 1].module != module:
        outp.add Problem(module: module, at: at, text: "statechart " & m & ": a " & m &
          " that threads may share is used without a lock; put it into 'withLock'")
      return
  var held = locked
  for i, k in n.kids:
    if i == 0 and n.isTag("kv"): continue       # the name of a field that is being given
    scanUnlocked(k, p, locals, module, at, held, outp)
    held = lockedAfter(n, k, held, locked)

func startsThreads(n: Node): bool =
  ## n declares a procedure of the system that begins a thread, or has one in it.
  result = false
  if n.isRoutine:
    for q in n.kid(6).kids:
      if q.isTag("importc"):
        let name = if q.kid(0).kind == nkStr: q.kid(0).text else: procName(n)
        if name in ["pthread_create", "thrd_create", "CreateThread", "_beginthreadex", "_beginthread"]: return true
  for k in n.kids:
    if k.kind == nkTag and startsThreads(k): return true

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

func checkProgram*(modules: seq[Module], stdThreads: bool): seq[Problem] =
  ## Every place where a machine with invariants could change unseen, and every invariant
  ## that nobody checks. stdThreads: the program has the module of the standard library that
  ## starts threads.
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
    decls: initTable[string, Node](), globals: @[], shared: initTable[string, bool](), sharesAny: false,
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
    for s in m.stmts:
      if s.isTag("type"): p.decls[s.kid0Text] = s.lastKid
  for m in modules:
    # a name without a module is a local one, and others have the same
    var all = initTable[string, Node]()
    for s in m.stmts: collectTypes(s, m.id, all)
    for name, t in all.pairs:
      if name.endsWith("." & m.id) or name.endsWith("@" & m.id): p.types[name] = t
  var threads = stdThreads
  for m in modules:
    for s in m.stmts:
      if startsThreads(s): threads = true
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
    if threads: continue      # WP-8 below asks more exactly
    for f in sharedUnlocked(m.stmts, strict[0].baseName, holders):
      result.add Problem(module: i, at: f.at, text: "statechart " & strict[0].baseName & ": " & f.text)

  if threads:
    for m in modules:
      if m.std: continue
      for s in m.stmts:
        if s.isTag("gvar") or s.isTag("glet"):
          p.globals.add s.kid0Text
          share(s.kid(3), p)
    for i, m in modules:
      if m.std: continue
      var held = false
      for k, s in m.stmts:
        if s.isTag("type") or s.isTag("comment") or s.isTag("template"): continue
        if s.isRoutine and hasPragma(s, "lifted"): continue
        var locals = initTable[string, Node]()
        collectTypes(s, m.id, locals)
        scanUnlocked(s, p, locals, i, k, held and not s.isRoutine, result)
        if s.isRoutine: continue
        if calls(s, "release"): held = false
        elif calleeOf(s).isSymbolLike and calleeOf(s).text.baseName == "acquire": held = true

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
