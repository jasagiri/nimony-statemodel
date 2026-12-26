## What the plugin cannot see, because it looks at one module and runs only where a machine
## is known: the whole program, as plain nodes. No nimony API here.
## Decisions: docs/design.md and 0013.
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
  elif n.isTag("dot"):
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

  var p = Program(leads: initTable[string, string](), types: initTable[string, Node]())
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
