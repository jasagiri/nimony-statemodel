## Mermaid stateDiagram-v2 from a model with exactly one enum variable.
import std/[options, strutils]
import expr, render, model

func enumVarIndexes(m: Model): seq[int] =
  result = @[]
  for i, v in m.vars:
    if v.domain.kind == dkEnum: result.add i

func isStateRef(c: Expr, sv: StateVar, upd: Update): bool =
  if sv.indexedBy.len == 0:
    c.kind == ekVar and c.name == sv.name
  else:
    var same = c.kind == ekIndex and c.name == sv.name and
      upd.index.isSome and c.args.len == indexes(upd).len
    if same:
      for k, ix in indexes(upd):
        if toTlaExpr(c.args[k]) != toTlaExpr(ix): same = false
    same

func isTrueLit(e: Expr): bool = e.kind == ekBool and e.boolVal

func toMermaid*(m: Model): Rendered {.raises: [].} =
  ## The enum variable's values are the states. A transition that assigns a
  ## value to it is an arrow from the state its guard names (all states when
  ## the guard names none) to the assigned state. The rest of the guard is
  ## written in brackets after the transition name.
  let problems = validate(m)
  if problems.len > 0: return Rendered(problems: problems)
  let ev = enumVarIndexes(m)
  if ev.len != 1:
    return Rendered(problems: @["toMermaid needs exactly one enum variable, found " & $ev.len])
  let sv = m.vars[ev[0]]
  var lines = @["stateDiagram-v2"]
  for vi in m.init:
    if vi.varName == sv.name:
      if vi.isAny: lines.add "    %% " & sv.name & " starts with any of its values"
      elif vi.value.kind == ekStr: lines.add "    [*] --> " & vi.value.name
      else: lines.add "    %% the initial value of " & sv.name & " is not a literal"
  for t in m.transitions:
    var upd = none[Update]()
    for u in t.updates:
      if u.varName == sv.name: upd = some(u)
    if upd.isNone:
      lines.add "    %% " & t.name & " does not change " & sv.name
      continue
    let u = upd.get
    if u.binders.len > 0:
      return Rendered(problems: @["transition " & t.name &
        " changes every element of " & sv.name & ", so its arrows are unknown"])
    if u.value.kind != ekStr:
      return Rendered(problems: @["transition " & t.name &
        " assigns a non-literal to " & sv.name & ", so its arrows are unknown"])
    var source = none[string]()
    var residual: seq[string] = @[]
    if t.guard.isSome:
      for c in flattenAnd(t.guard.get):
        if source.isNone and c.kind == ekBin and c.op == boEq and
            c.args.len == 2 and isStateRef(c.args[0], sv, u) and
            c.args[1].kind == ekStr:
          source = some(c.args[1].name)
        elif not isTrueLit(c):
          residual.add toText(c)
    var label = t.name
    if t.params.len > 0:
      var ps: seq[string] = @[]
      for p in t.params: ps.add p.name
      label.add "(" & ps.join(", ") & ")"
    if residual.len > 0: label.add " [" & residual.join(" and ") & "]"
    let sources = if source.isSome: @[source.get] else: sv.domain.values
    for s in sources:
      lines.add "    " & s & " --> " & u.value.name & " : " & label
  Rendered(text: lines.join("\n") & "\n")
