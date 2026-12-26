## Gate: the core must compile and run under nimony, not only Nim 2.
## Decisions: docs/design.md.
import std/[syncio, assertions, strutils]
import nim_statemodel

let m = Model(
  name: "Light",
  vars: @[StateVar(name: "light", domain: enumDomain(@["Red", "Green"]))],
  init: @[VarInit(varName: "light", value: lit("Red"))],
  transitions: @[
    Transition(name: "Go", guard: some(eq(stateVar("light"), lit("Red"))),
               updates: @[assign("light", lit("Green"))])])

assert m.validate().len == 0
let tlaOut = toTla(m)
assert tlaOut.problems.len == 0
assert "Go ==" in tlaOut.text
assert checkNextCoverage(m, tlaOut.text).ok
let mmd = toMermaid(m)
assert mmd.problems.len == 0
assert "stateDiagram" in mmd.text
let cfg = toCfg(m)
assert "SPECIFICATION Spec" in cfg.text
let plan = planModelFiles(m)
assert plan.files.len == 5
assert plan.nifProblems.len == 0
assert plan.files[3].name == "Light.nif"
assert plan.files[4].name == "Light.TypeOK.nif"
assert "(check CheckAll.0.)" in plan.files[3].text
let pm = Model(
  name: "Light",
  vars: m.vars, init: m.init, transitions: m.transitions,
  propsInvariants: @["Never"])
let rd = readProps(pm, "Never == light = \"Red\" \\/ light = \"Green\"\n")
assert rd.problems.len == 0
assert rd.invariants.len == 1
# SPEC: IC-1
var anyStart = m
anyStart.init = @[anyValue("light")]
anyStart.initWhere = some(neq(stateVar("light"), lit("Green")))
assert toTla(anyStart).problems.len == 0
assert "(exists :i_light.0" in toNif(anyStart, @[]).text
# SPEC: EX-1, LV-1
assert explore(m).states.len == 2
let first = takeover(idle(), m, @["go"])
assert first.problems.len == 0
assert takeover(first.next, m, @["go"]).problems.len == 0
assert takeover(first.next, m, @[]).problems.len == 1
echo "core_compiles: OK"
