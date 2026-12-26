## Checks a whole program after nimony has compiled it (docs/design.md):
##   checkprogram <nimcache> <prog.nim>
## Exit code 0: nothing found. 1: found something, one line each. 2: cannot read it.
import std / [syncio, cmdline, dirs, paths, os, strutils]
import plugins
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
  let problems = checkProgram(modules)
  for p in problems:
    let info = sources[p.module].infos[p.at]
    let pos = info.lineCol
    stdout.write info.filePath & "(" & $pos.line & ", " & $(pos.col + 1) & ") Error: " & p.text & "\n"
  result = if problems.len > 0: 1 else: 0

if paramCount() != 2:
  stderr.write "usage: checkprogram <nimcache> <prog.nim>\n"
  quit 2
quit run(paramStr(1), paramStr(2))
