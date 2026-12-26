## Writing the files (Nim 2). The generated module and cfg are rewritten every
## time; the hand-written props file is created once and then left alone. What
## is written is decided by planfiles; nimony has its own writer in its plugin.
import std/os
import model, planfiles

type WriteResult* = object
  written*: seq[string]
  kept*: seq[string]      # existing hand-written files that were not touched
  problems*: seq[string]
  nifProblems*: seq[string]  # why the tlanif specification was not written; the rest was

proc writeModelFiles*(m: Model, dir: string): WriteResult {.raises: [].} =
  var propsText = ""
  try:
    let propsPath = dir / (m.name & "_props.tla")
    if fileExists(propsPath): propsText = readFile(propsPath)
  except CatchableError as e:
    return WriteResult(problems: @["cannot read the props file in " & dir & ": " & e.msg])
  let plan = planModelFiles(m, propsText)
  if plan.problems.len > 0: return WriteResult(problems: plan.problems)
  result.nifProblems = plan.nifProblems
  try:
    createDir(dir)
    for f in plan.files:
      let path = dir / f.name
      if f.keepIfExists and fileExists(path):
        result.kept.add path
      else:
        writeFile(path, f.text)
        result.written.add path
  except CatchableError as e:
    result.problems.add "cannot write into " & dir & ": " & e.msg
