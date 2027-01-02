## Checks a whole program after nimony has compiled it (docs/design.md):
##   checkprogram <nimcache> <prog.nim>
## Exit code 0: nothing found. 1: found something, one line each. 2: cannot read it.
import std / [syncio, cmdline, envvars, dirs, paths, os, strutils]
import plugins
import "../../src/nim_statemodel"
import extract, readtree, program

type Source = object
  file: string
  infos: seq[LineInfo]

proc stdOf(stmts: seq[Node]): string =
  ## The directory of the standard library, without the way up that a relative path begins with.
  result = ""
  for s in stmts:
    if s.isTag("import"):
      for k in s.kids:
        let f = k.kid(1).text
        if f.endsWith("/system.nim"):
          result = f.substr(0, f.len - "system.nim".len - 1)
          while result.startsWith("../"): result = result.substr(3)
          return

proc importsOf(m: Module): seq[string] =
  result = @[]
  for s in m.stmts:
    if s.kind == nkTag and "import" in s.text:
      for k in s.kids:
        if k.isTag("kv"): result.add k.kid0Text

proc stdCache(cache, main: string): string =
  ## nimony keeps the modules of the standard library elsewhere and names that directory in
  ## the plan of the build. "" if it does not: then they are in the cache of the program.
  result = ""
  const option = "--stdcachedir"
  var plan = ""
  try:
    plan = readFile(cache & "/" & main & ".build.nif")
  except ErrorCode as e:
    stderr.write "checkprogram: cannot read the plan of the build of " & main & ": " & $e & "\n"
    return
  let at = plan.find(option)
  if at < 0: return
  var i = at + option.len
  if plan.substr(i).startsWith("\\3A"): i = i + 3
  else: i = i + 1
  while i < plan.len and plan[i] != '"':
    result.add plan[i]
    inc i

proc startsStdThreads(modules: seq[Module], files: seq[string], mine: seq[bool], std: string, ok: var bool): bool =
  ## Does the program have std/rawthreads, also through other modules of the library? All
  ## threads of the library begin there.
  ok = true
  result = false
  var seen: seq[string] = @[]
  var todo: seq[string] = @[]
  for i in 0 ..< modules.len:
    if mine[i]:
      if files[i].endsWith("/std/rawthreads.nim"): return true
      for name in importsOf(modules[i]): todo.add name
  while todo.len > 0:
    let name = todo.pop
    var known = false
    for s in seen:
      if s == name: known = true
    for m in modules:
      if m.id == name: known = true
    if known: continue
    seen.add name
    let f = std & "/" & name & ".s.nif"
    if std.len == 0 or not fileExists(f):
      stderr.write "checkprogram: the module " & name & " is neither in the cache nor in " & std & "\n"
      ok = false
      return
    var inp = loadPluginInput(f)
    if inp.info.filePath.endsWith("/std/rawthreads.nim"): return true
    var head = firstChild(inp)
    if head.hasMore:
      for next in importsOf(Module(id: name, stmts: @[toNode(head)], std: true)): todo.add next

proc used(modules: seq[Module], main: int): seq[bool] =
  ## The cache still has the modules that an earlier version of the program imported.
  result = @[]
  for i in 0 ..< modules.len: result.add i == main
  var todo = @[main]
  while todo.len > 0:
    let at = todo.pop
    for name in importsOf(modules[at]):
      for i in 0 ..< modules.len:
        if modules[i].id == name and not result[i]:
          result[i] = true
          todo.add i

proc records(running, replaced: var seq[string]): bool =
  ## What tools/live.sh keeps in STATEMODEL_OUT: the machines of the program that runs, and
  ## those whose state a version that was just allowed converts.
  result = true
  let dir = getEnv("STATEMODEL_OUT")
  if dir.len == 0 or not dirExists(path(dir)): return
  var files: seq[string] = @[]
  try:
    for kind, f in walkDir(path(dir)): files.add $f
  except ErrorCode as e:
    stderr.write "checkprogram: cannot read " & dir & ": " & $e & "\n"
    return false
  for f in files:
    if not f.endsWith(".running") and not f.endsWith(".pending"): continue
    var problem = ""
    var r = idle()
    try:
      r = parseRunning(readFile(f), problem)
    except ErrorCode as e:
      problem = $e
    if problem.len > 0:
      stderr.write "checkprogram: cannot read " & f & ": " & problem & "\n"
      return false
    if f.endsWith(".pending"):
      if r.replaces.len > 0: replaced.add r.replaces
    elif r.live: running.add r.machine

proc run(cache, prog: string): int =
  var modules: seq[Module] = @[]
  var sources: seq[Source] = @[]
  var names: seq[string] = @[]
  try:
    for kind, f in walkDir(path(cache)):
      if ($f).endsWith(".s.nif"): names.add $f
  except ErrorCode as e:
    stderr.write "checkprogram: cannot read " & cache & ": " & $e & "\n"
    return 2
  if names.len == 0:
    stderr.write "checkprogram: no compiled module in " & cache & "\n"
    return 2
  for f in names:
    var stmts: seq[Node] = @[]
    var infos: seq[LineInfo] = @[]
    var inp = loadPluginInput(f)
    let file = inp.info.filePath
    var head = firstChild(inp)
    var first: seq[Node] = @[]
    if head.hasMore: first.add toNode(head)
    let trusted = stdOf(first)
    var body = firstChild(inp)
    while body.hasMore: readModule body, stmts, infos, trusted
    var id = f.substr(0, f.len - ".s.nif".len - 1)
    let slash = id.rfind('/')
    if slash >= 0: id = id.substr(slash + 1)
    modules.add Module(id: id, stmts: stmts, std: trusted.len > 0 and trusted in file)
    sources.add Source(file: file, infos: infos)
  var main = -1
  for i in 0 ..< sources.len:
    if sources[i].file == prog or sources[i].file.endsWith("/" & prog) or prog.endsWith("/" & sources[i].file):
      if main >= 0:
        stderr.write "checkprogram: more than one module is " & prog & "\n"
        return 2
      main = i
  if main < 0:
    stderr.write "checkprogram: " & prog & " is not in " & cache & "\n"
    return 2
  let mine = used(modules, main)
  for i in 0 ..< modules.len:
    if not mine[i]: modules[i].stmts = @[]
  var files: seq[string] = @[]
  for s in sources: files.add s.file
  var found = false
  let threads = startsStdThreads(modules, files, mine, stdCache(cache, modules[main].id), found)
  if not found: return 2
  let problems = checkProgram(modules, threads)
  for p in problems:
    let info = sources[p.module].infos[p.at]
    let pos = info.lineCol
    stdout.write info.filePath & "(" & $pos.line & ", " & $(pos.col + 1) & ") Error: " & p.text & "\n"
  var running: seq[string] = @[]
  var replaced: seq[string] = @[]
  if not records(running, replaced): return 2
  let lost = lostMachines(modules, running, replaced)
  for m in lost:
    stdout.write sources[main].file & " Error: the running program has the machine '" & m & "' with invariants, " &
      "and this version does not say what becomes of it; keep it, or write next to the new type a proc that " &
      "takes a " & m & " and returns the new type\n"
  result = if problems.len > 0 or lost.len > 0: 1 else: 0

if paramCount() != 2:
  stderr.write "usage: checkprogram <nimcache> <prog.nim>\n"
  quit 2
quit run(paramStr(1), paramStr(2))
