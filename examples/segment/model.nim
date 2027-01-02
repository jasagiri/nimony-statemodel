## Two threads allocate from one shared segment of 8 bytes: A wants 5, B wants 3. A call reads
## `next`, checks that its block fits, and writes `next`. Another thread can come between any two
## of these steps. `SegmentRechecked` writes only if `next` is still what it read.
##
##   nim r --path:../../src model.nim <dir>      then ../../tools/check.sh <dir> ...
import std/[options, os]
import nim_statemodel

const size = 8

func call(name: string; want: int; recheck: bool): seq[Transition] =
  let step = stateVar("step" & name)
  let seen = stateVar("seen" & name)
  let next = stateVar("next")
  let fits = le(plus(seen, num(want)), num(size))
  let mayWrite = if recheck: conj(eq(step, lit("Write")), eq(next, seen)) else: eq(step, lit("Write"))
  result = @[
    Transition(name: "Read" & name, guard: some(eq(step, lit("Read"))),
      updates: @[assign("seen" & name, next), assign("step" & name, lit("Check"))]),
    Transition(name: "Fits" & name, guard: some(conj(eq(step, lit("Check")), fits)),
      updates: @[assign("step" & name, lit("Write"))]),
    Transition(name: "Full" & name,
      guard: some(conj(eq(step, lit("Check")), gt(plus(seen, num(want)), num(size)))),
      updates: @[assign("step" & name, lit("Refused"))]),
    Transition(name: "Write" & name, guard: some(mayWrite),
      updates: @[assign("next", plus(seen, num(want))), assign("step" & name, lit("Got"))])]
  if recheck:
    result.add Transition(name: "Again" & name,
      guard: some(conj(eq(step, lit("Write")), neq(next, seen))),
      updates: @[assign("step" & name, lit("Read"))])

func segment(name: string; recheck: bool): Model =
  let steps = enumDomain(@["Read", "Check", "Write", "Got", "Refused"])
  let place = rangeDomain(0, size)
  let bothGot = conj(eq(stateVar("stepA"), lit("Got")), eq(stateVar("stepB"), lit("Got")))
  Model(name: name,
    vars: @[StateVar(name: "next", domain: place),
            StateVar(name: "stepA", domain: steps), StateVar(name: "seenA", domain: place),
            StateVar(name: "stepB", domain: steps), StateVar(name: "seenB", domain: place)],
    init: @[VarInit(varName: "next", value: num(0)),
            VarInit(varName: "stepA", value: lit("Read")), VarInit(varName: "seenA", value: num(0)),
            VarInit(varName: "stepB", value: lit("Read")), VarInit(varName: "seenB", value: num(0))],
    transitions: call("A", 5, recheck) & call("B", 3, recheck),
    invariants: @[
      Invariant(name: "Inside", body: le(stateVar("next"), num(size))),
      Invariant(name: "NoOverlap", body: implies(bothGot,
        disj(le(plus(stateVar("seenA"), num(5)), stateVar("seenB")),
             le(plus(stateVar("seenB"), num(3)), stateVar("seenA")))))])

if paramCount() != 1: quit "usage: model <dir>"
for m in [segment("SegmentAsWritten", false), segment("SegmentRechecked", true)]:
  let written = writeModelFiles(m, paramStr(1))
  if written.problems.len > 0: quit m.name & ": " & $written.problems
