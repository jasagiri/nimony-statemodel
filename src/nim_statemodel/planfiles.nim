## The files a model produces, as names and text, before anything touches a
## disk. Pure, so it compiles under Nim 2 and nimony alike; writers live next
## to the I/O of their compiler (files.nim for Nim 2, the nimony plugin).
import std/strutils
import model, tla, check, nif, props

type
  ModelFile* = object
    name*: string
    text*: string
    keepIfExists*: bool   # hand-written files: written once, then left alone

  FilePlan* = object
    files*: seq[ModelFile]
    problems*: seq[string]
    nifProblems*: seq[string]  # why <name>.nif is not among the files; the others are

func joinNames(xs: seq[string]): string {.raises: [].} =
  "{" & xs.join(", ") & "}"

func planModelFiles*(m: Model, propsText: string = ""): FilePlan {.raises: [].} =
  ## The module, the cfg, the props skeleton and the tlanif specification, or the
  ## problems that stop them. propsText is the text of the hand-written props
  ## file ("" when there is none); the tlanif specification needs the
  ## invariants named in m.propsInvariants, and when they cannot be read the
  ## other files are still returned and nifProblems says why.
  result = FilePlan(files: @[], problems: @[], nifProblems: @[])
  let tlaOut = toTla(m)
  let cfgOut = toCfg(m)
  if not tlaOut.ok:
    result.problems = tlaOut.problems
    return
  if not cfgOut.ok:
    result.problems = cfgOut.problems
    return
  let cov = checkNextCoverage(m, tlaOut.text)
  if not cov.ok:
    result.problems.add "Next covers " & $cov.found & " of " & $cov.expected &
      " transitions; missing " & joinNames(cov.missing) & ", extra " & joinNames(cov.extra)
    return
  result.files.add ModelFile(name: m.name & ".tla", text: tlaOut.text, keepIfExists: false)
  result.files.add ModelFile(name: m.name & ".cfg", text: cfgOut.text, keepIfExists: false)
  result.files.add ModelFile(name: m.name & "_props.tla", text: toPropsSkeleton(m), keepIfExists: true)
  let read = readProps(m, propsText)
  if read.problems.len > 0:
    result.nifProblems = read.problems
    return
  let nifOut = toNif(m, read.invariants)
  if not nifOut.ok:
    result.nifProblems = nifOut.problems
    return
  result.files.add ModelFile(name: m.name & ".nif", text: nifOut.text, keepIfExists: false)
  # One file per property, because tlanif counts only the last check. The list
  # grows with the invariants; callers write what planModelFiles returns.
  var scopes: seq[string] = @["TypeOK"]
  for inv in m.invariants: scopes.add inv.name
  for inv in read.invariants: scopes.add inv.name
  for s in scopes:
    let one = toNif(m, read.invariants, s)
    if not one.ok:
      result.nifProblems = one.problems
      result.files.setLen 3
      return
    result.files.add ModelFile(name: m.name & "." & s & ".nif", text: one.text, keepIfExists: false)
