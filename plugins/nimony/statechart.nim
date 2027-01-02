## nimony type plugin: reads the state machine written in the module, builds
## the nim_statemodel IR and writes its files. The module itself is returned
## unchanged. Decisions: docs/design.md.
import std / [syncio, envvars, dirs, paths, os, strutils]
import plugins
import "../../src/nim_statemodel"
import extract, readtree

proc outDir(): string =
  result = getEnv("STATEMODEL_OUT")
  if result.len == 0: result = "statechart"

type Written = object
  paths: seq[string]
  error: string

proc writeAll(dir: string, files: seq[(string, string, bool)]): Written =
  result = Written(paths: @[], error: "")
  try:
    createDir path(dir)
    for (name, text, keep) in files:
      let full = dir & "/" & name
      if keep and fileExists(full):
        result.paths.add full
      else:
        writeFile(full, text)
        result.paths.add full
  except ErrorCode as e:
    result.error = "cannot write into " & dir & ": " & $e

proc invariantNames(sourceFile: string, machine: string): seq[string] =
  ## Hand-written invariant names: <dir of the source>/<machine>.invariants,
  ## one name per line. Reported with dependsOn so that editing it reruns us.
  result = @[]
  let f = sourceFile.parentDir & "/" & machine & ".invariants"
  if fileExists(f):
    dependsOn f
    try:
      for line in readFile(f).splitLines:
        let t = line.strip
        if t.len > 0: result.add t
    except ErrorCode as e:
      stderr.write "statechart: cannot read " & f & ": " & $e & "\n"

proc propsText(dir: string, machine: string): string =
  ## The hand-written props file next to the generated ones, "" when there is
  ## none. The tlanif specification needs its invariants; dependsOn reruns the
  ## plugin when it changes.
  result = ""
  let f = dir & "/" & machine & "_props.tla"
  if fileExists(f):
    dependsOn f
    try:
      result = readFile(f)
    except ErrorCode as e:
      stderr.write "statechart: cannot read " & f & ": " & $e & "\n"

proc failTree(msg: string, info: LineInfo): NifBuilder =
  ## The module must stay a (stmts ...), so the error is wrapped in one.
  result = createTree()
  result.withTree StmtsS, info:
    result.addTree errorTree(msg, info)

proc passThrough(n: NifCursor): NifBuilder =
  result = createTree()
  var c = n
  result.takeTree c

proc readText(path: string, problem: var string): string =
  result = ""
  try:
    result = readFile(path)
  except ErrorCode as e:
    problem = "cannot read " & path & ": " & $e

const startLine = "starts as:"

proc checksInvariants(report: string, start: var seq[string], problem: var string): bool =
  ## What the module that defines the machine wrote about it. That one is compiled first, so
  ## without its report nothing is known (its result came from a cache of another output directory).
  let text = readText(report, problem)
  result = "invariants checked while compiling" in text
  start = @[]
  for line in text.splitLines:
    if line.startsWith(startLine):
      for part in line.substr(startLine.len).split(' '):
        if part.len > 0: start.add part
  if problem.len == 0: dependsOn report

proc checkTakeover(ex: Extraction, dir: string): string =
  ## Lets the module compile only if its invariants hold, also when it replaces the
  ## version that is running (docs/design.md). Returns why not, or "".
  ##
  ## <machine>.running says in which states the running program may be. It is written by
  ## whoever starts and reloads the program (tools/live.sh). <machine>.pending is what it
  ## will have to say when this version has taken over.
  let running = dir & "/" & ex.model.name & ".running"
  let pending = dir & "/" & ex.model.name & ".pending"
  if not fileExists(running):
    # It has to exist from the first time on: only a file that was there when the plugin ran
    # can make its cached result stale.
    let w = writeAll(dir, @[(ex.model.name & ".running", toText(idle()), false)])
    if w.error.len > 0: return w.error
  dependsOn running
  var problem = ""
  var old = parseRunning(readText(running, problem), problem)
  if problem.len > 0: return "cannot tell what the running program does, " & running & ": " & problem
  if not old.live:
    # The type of the state may have had another name (docs/design.md).
    for c in ex.conversions:
      let before = dir & "/" & c.source.name & ".running"
      if not fileExists(before): continue
      dependsOn before
      let earlier = parseRunning(readText(before, problem), problem)
      if problem.len > 0: return "cannot tell what the running program does, " & before & ": " & problem
      if not earlier.live: continue
      if old.live and old.machine != earlier.machine:
        return "the running program has the machines '" & old.machine & "' and '" & earlier.machine &
          "', and both would become a '" & ex.model.name & "'"
      old = earlier
  if old.live and fileExists(pending):
    return "a version was allowed to take over and nobody said whether it did, see " & pending
  let t = takeover(old, ex.model, ex.signatures, defaultLimit, ex.harmless, ex.conversions)
  if t.problems.len > 0: return t.problems[0]
  let w = writeAll(dir, @[(ex.model.name & ".pending", toText(t.next), false)])
  if w.error.len > 0: return w.error
  dependsOn pending
  result = ""

proc process(inp: NifCursor, typesIn: NifCursor): NifBuilder =
  var stmts: seq[Node] = @[]
  var infos: seq[LineInfo] = @[]
  var body = firstChild(inp)
  while body.hasMore: readModule body, stmts, infos
  # the types that triggered us: bare symbols
  var triggers: seq[string] = @[]
  var tc = typesIn
  tc.into:
    while tc.hasMore:
      triggers.add tc.symText
      skip tc
  for trig in triggers:
    var declared = false
    var info = NoLineInfo
    for i, t in stmts:
      if t.kind == nkTag and t.text == "type" and t.kid0Text == trig:
        declared = true
        info = infos[i]
    let machine = baseName(trig)
    if not declared:             # an importer: the definition is not here
      for f in unreadInvariants(stmts, trig, false):
        return failTree("statechart " & machine & ": " & f.text, infos[f.at])
      for f in forgottenMarks(stmts, trig):
        return failTree("statechart " & machine & ": " & f.text, infos[f.at])
      var problem = ""
      var start: seq[string] = @[]
      let strict = checksInvariants(outDir() & "/" & machine & ".report.txt", start, problem)
      if problem.len > 0:
        return failTree("statechart " & machine & ": " & problem & "; compile again with an empty nimcache", infos[0])
      if strict:
        for f in scanImporter(trig, stmts, start):
          return failTree("statechart " & machine & ": " & f.text, infos[f.at])
      continue
    let inv = invariantNames(info.filePath, machine)
    let ex = extractMachine(trig, stmts, inv)
    if ex.problems.len > 0:
      return failTree("statechart " & machine & ": " & ex.problems[0], info)
    for d in ex.declined:
      var at = info
      for i, p in stmts:
        if p.isRoutine and procName(p) == d.name: at = infos[i]
      return failTree("statechart " & machine & ": proc '" & d.name &
        "' takes the machine by var but cannot be mapped: " & d.why, at)
    for f in ex.findings:
      return failTree("statechart " & machine & ": " & f.text, (if f.at >= 0: infos[f.at] else: info))
    let plan = planModelFiles(ex.model, propsText(outDir(), machine))
    if plan.problems.len > 0:
      return failTree("statechart " & machine & ": " & plan.problems[0], info)
    let tlaText = plan.files[0].text
    let cov = checkNextCoverage(ex.model, tlaText)
    # n1 = var-proc count; n2 = transitions + declined + unrecognised; n3 = IR; n4 = Next
    let n2 = ex.transitions + ex.declined.len + ex.unrecognised.len
    if ex.varProcs != n2 or ex.model.transitions.len != ex.transitions or cov.found != ex.transitions or not cov.ok:
      return failTree("statechart " & machine & ": transition counts disagree (procs " &
        $ex.varProcs & ", recognised " & $ex.transitions & ", IR " & $ex.model.transitions.len &
        ", Next " & $cov.found & ")", info)
    var report = "model: " & machine & "\n"
    report.add "procs taking var " & machine & ": " & $ex.varProcs & "\n"
    report.add "transitions recognised: " & $ex.transitions & "\n"
    report.add "IR transitions: " & $ex.model.transitions.len & "\n"
    report.add "Next disjuncts: " & $cov.found & "\n"
    report.add "not recognised as transitions: " & $ex.unrecognised.len & "\n"
    for u in ex.unrecognised:
      report.add "  " & u.name & ": " & u.why & "\n"
    if ex.model.invariants.len > 0:
      report.add "invariants checked while compiling: " & $ex.model.invariants.len & "\n"
      for i in ex.model.invariants: report.add "  " & i.name & "\n"
      report.add startLine
      for s in startOf(ex.model): report.add " " & s
      report.add "\n"
    else:
      report.add "no invariant is checked: no function has the mark mustHold\n"
    if ex.unmarked.len > 0:
      report.add "not marked mustHold: " & $ex.unmarked.len & "\n"
      for u in ex.unmarked: report.add "  " & u & "\n"
    if plan.nifProblems.len > 0:
      report.add "tlanif specification cannot be written:\n"
      for p in plan.nifProblems: report.add "  " & p & "\n"
    var files: seq[(string, string, bool)] = @[]
    for f in plan.files: files.add (f.name, f.text, f.keepIfExists)
    files.add (machine & ".report.txt", report, false)
    let mmd = toMermaid(ex.model)
    if mmd.ok: files.add (machine & ".mmd", mmd.text, false)
    let w = writeAll(outDir(), files)
    if w.error.len > 0:
      return failTree("statechart " & machine & ": " & w.error, info)
    for p in w.paths: dependsOn p
    # Same rule as a declined proc: a machine that fits the mapping but whose
    # specification cannot be written stops the compile, instead of leaving the
    # user with a .nif that is not there. The other files are written first, so
    # the props skeleton is there to be filled in.
    if plan.nifProblems.len > 0:
      return failTree("statechart " & machine & ": the tlanif specification " &
        "cannot be written: " & plan.nifProblems[0], info)
    if ex.model.invariants.len > 0:
      let refused = checkTakeover(ex, outDir())
      if refused.len > 0: return failTree("statechart " & machine & ": " & refused, info)
    if getEnv("STATEMODEL_MOVES").len > 0:
      # for whoever compares this with another model (docs/design.md)
      var problem = ""
      let moves = movesOf(ex.model, problem)
      if problem.len > 0: return failTree("statechart " & machine & ": " & problem, info)
      let m = writeAll(outDir(), @[(machine & ".moves", toText(moves), false)])
      if m.error.len > 0: return failTree("statechart " & machine & ": " & m.error, info)
  result = passThrough(inp)

var inp = loadPluginInput()
var typesIn = loadTypeDefinitions()
saveTree process(inp, typesIn)
