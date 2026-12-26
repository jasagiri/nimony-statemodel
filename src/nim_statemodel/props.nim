## Reads the hand-written invariants of <Name>_props.tla into IR expressions,
## for the writers that cannot take a .tla (the NIF writer). Only a subset of
## TLA+ is read; anything else is a problem that names the invariant and the
## construct. Decisions: docs/design.md (NF-3).
import std/strutils
import expr, model

type
  TokKind = enum tkId, tkNum, tkStr, tkOp

  Token = object
    kind: TokKind
    text: string
    line: int
    col: int

  DefInfo = object
    name: string
    hasParams: bool
    toks: seq[Token]

  Rd = object
    m: Model
    defs: seq[DefInfo]
    toks: seq[Token]      # the tokens being read now
    pos: int
    bound: seq[string]
    stack: seq[string]    # definitions being expanded, for cycles
    owner: string         # the invariant being read, for messages
    problems: seq[string]
    failed: bool

  PropsResult* = object
    invariants*: seq[Invariant]
    problems*: seq[string]

const operators = ["/\\", "\\/", "=>", "==", "\\notin", "\\in", "\\A", "\\E", "<=", ">=",
                   "/=", "..", "<", ">", "#", "~", "=", "+", "-", "[", "]", "(", ")", "{", "}",
                   ",", ":"]

func isIdStart(c: char): bool {.raises: [].} = c in Letters
func isIdChar(c: char): bool {.raises: [].} = c in Letters + Digits + {'_'}

func dropped(line: string): bool {.raises: [].} =
  let s = line.strip
  s.startsWith("----") or s.startsWith("====") or s.startsWith("EXTENDS ")

func tokenize(text: string, problems: var seq[string]): seq[Token] {.raises: [].} =
  result = @[]
  var lineNo = 0
  for raw in text.splitLines:
    inc lineNo
    if dropped(raw): continue
    var line = raw
    let cut = line.find("\\*")
    if cut >= 0: line = line[0 ..< cut]
    var i = 0
    while i < line.len:
      let c = line[i]
      if c == ' ' or c == '\t':
        inc i
      elif c == '"':
        var j = i + 1
        while j < line.len and line[j] != '"': inc j
        if j >= line.len:
          problems.add "line " & $lineNo & ": a string is not closed"
          i = line.len
        else:
          result.add Token(kind: tkStr, text: line[i + 1 ..< j], line: lineNo, col: i)
          i = j + 1
      elif c in Digits:
        var j = i
        while j < line.len and line[j] in Digits: inc j
        result.add Token(kind: tkNum, text: line[i ..< j], line: lineNo, col: i)
        i = j
      elif isIdStart(c):
        var j = i
        while j < line.len and isIdChar(line[j]): inc j
        result.add Token(kind: tkId, text: line[i ..< j], line: lineNo, col: i)
        i = j
      else:
        var hit = ""
        for o in operators:
          if hit.len == 0 and line[i .. ^1].startsWith(o): hit = o
        if hit.len == 0:
          problems.add "line " & $lineNo & ": the character '" & $c & "' is not read"
          i = line.len
        else:
          result.add Token(kind: tkOp, text: hit, line: lineNo, col: i)
          i += hit.len

func splitDefs(toks: seq[Token]): seq[DefInfo] {.raises: [].} =
  ## A definition starts at an identifier in column 0 that is followed by == or
  ## by a parameter list; it runs to the next such start.
  result = @[]
  var starts: seq[int] = @[]
  for i in 0 ..< toks.len:
    if toks[i].col == 0 and toks[i].kind == tkId and i + 1 < toks.len and
       ((toks[i + 1].kind == tkOp and toks[i + 1].text == "==") or
        (toks[i + 1].kind == tkOp and toks[i + 1].text == "(")):
      starts.add i
  for k in 0 ..< starts.len:
    let s = starts[k]
    let e = if k + 1 < starts.len: starts[k + 1] else: toks.len
    var d = DefInfo(name: toks[s].text, hasParams: false, toks: @[])
    var bodyFrom = s + 2
    if toks[s + 1].text == "(":
      d.hasParams = true
      var j = s + 1
      while j < e and not (toks[j].kind == tkOp and toks[j].text == "=="): inc j
      bodyFrom = j + 1
    for j in bodyFrom ..< e: d.toks.add toks[j]
    result.add d

func fail(r: var Rd, msg: string) {.raises: [].} =
  if not r.failed:
    r.problems.add "hand-written invariant '" & r.owner & "': " & msg
    r.failed = true
  r.pos = r.toks.len

func atEnd(r: Rd): bool {.raises: [].} = r.pos >= r.toks.len

func isOp(r: Rd, text: string): bool {.raises: [].} =
  r.pos < r.toks.len and r.toks[r.pos].kind == tkOp and r.toks[r.pos].text == text

func isWord(r: Rd, text: string): bool {.raises: [].} =
  r.pos < r.toks.len and r.toks[r.pos].kind == tkId and r.toks[r.pos].text == text

func describe(r: Rd): string {.raises: [].} =
  if r.pos < r.toks.len: "'" & r.toks[r.pos].text & "'" else: "the end"

func expectOp(r: var Rd, text: string) {.raises: [].} =
  if r.isOp(text): inc r.pos
  else: r.fail("expected '" & text & "' but found " & describe(r))

func findStateVar(r: Rd, name: string): int {.raises: [].} =
  result = -1
  for i, v in r.m.vars:
    if v.name == name: return i

func hasSetNamed(r: Rd, name: string): bool {.raises: [].} =
  result = false
  for c in r.m.constants:
    if c.name == name: return true

func findDef(r: Rd, name: string): int {.raises: [].} =
  result = -1
  for i, d in r.defs:
    if d.name == name: return i

func parseImplies(r: var Rd): Expr {.raises: [].}
func parseBody(r: var Rd): Expr {.raises: [].}

func isBound(r: Rd, name: string): bool {.raises: [].} =
  result = false
  for b in r.bound:
    if b == name: return true

func parseSetLiteral(r: var Rd): seq[Expr] {.raises: [].} =
  ## { e1, e2, ... } of constants; the elements are expressions of the IR.
  result = @[]
  r.expectOp("{")
  if r.isOp("}"):
    inc r.pos
    return
  while not r.atEnd:
    result.add parseImplies(r)
    if r.isOp(","): inc r.pos
    else: break
  r.expectOp("}")

func quantifier(r: var Rd, kind: string): Expr {.raises: [].} =
  ## \A x \in S : body, \E x \in S : body
  let name = if r.pos < r.toks.len and r.toks[r.pos].kind == tkId: r.toks[r.pos].text else: ""
  if name.len == 0:
    r.fail("expected a name after " & kind)
    return fls()
  inc r.pos
  r.expectOp("\\in")
  let setName = if r.pos < r.toks.len and r.toks[r.pos].kind == tkId: r.toks[r.pos].text else: ""
  if setName.len == 0 or not r.hasSetNamed(setName):
    r.fail(kind & " ranges over '" & setName & "', which is not a constant set of the model")
    return fls()
  inc r.pos
  r.expectOp(":")
  r.bound.add name
  let body = parseImplies(r)
  r.bound.setLen(r.bound.len - 1)
  if kind == "\\A": forall(name, setName, body) else: exists(name, setName, body)

func expandDef(r: var Rd, idx: int): Expr {.raises: [].} =
  let d = r.defs[idx]
  if d.hasParams:
    r.fail("it uses the operator '" & d.name & "' with parameters, which is not read")
    return fls()
  var cyclic = false
  for s in r.stack:
    if s == d.name: cyclic = true
  if cyclic:
    r.fail("the definition '" & d.name & "' refers to itself")
    return fls()
  let savedToks = r.toks
  let savedPos = r.pos
  r.toks = d.toks
  r.pos = 0
  r.stack.add d.name
  result = parseBody(r)
  if not r.failed and not r.atEnd:
    r.fail("unexpected " & describe(r) & " in the definition '" & d.name & "'")
  r.stack.setLen(r.stack.len - 1)
  r.toks = savedToks
  r.pos = savedPos

func parseAtom(r: var Rd): Expr {.raises: [].} =
  if r.atEnd:
    r.fail("the expression ends too early")
    return fls()
  let tok = r.toks[r.pos]
  case tok.kind
  of tkNum:
    inc r.pos
    var n = 0
    for c in tok.text:
      n = n * 10 + (ord(c) - ord('0'))
    return num(n)
  of tkStr:
    inc r.pos
    return lit(tok.text)
  of tkOp:
    if tok.text == "(":
      inc r.pos
      result = parseImplies(r)
      r.expectOp(")")
      return
    if tok.text == "\\A" or tok.text == "\\E":
      inc r.pos
      return quantifier(r, tok.text)
    if tok.text == "{":
      r.fail("a set outside \\in and \\notin is not read")
      return fls()
    r.fail("unexpected '" & tok.text & "'")
    return fls()
  of tkId:
    inc r.pos
    if tok.text == "TRUE": return tru()
    if tok.text == "FALSE": return fls()
    if tok.text == "IF":
      var parts: seq[Expr] = @[]
      parts.add parseImplies(r)
      for word in ["THEN", "ELSE"]:
        if r.failed: return fls()
        if not r.isWord(word):
          r.fail("expected " & word & " but found " & describe(r))
          return fls()
        inc r.pos
        parts.add parseImplies(r)
      return ifElse(parts[0], parts[1], parts[2])
    if tok.text == "Cardinality":
      r.expectOp("(")
      r.expectOp("{")
      let name = if r.pos < r.toks.len and r.toks[r.pos].kind == tkId: r.toks[r.pos].text else: ""
      if name.len == 0:
        r.fail("Cardinality is read only as Cardinality({x \\in S : p})")
        return fls()
      inc r.pos
      r.expectOp("\\in")
      let setName = if r.pos < r.toks.len and r.toks[r.pos].kind == tkId: r.toks[r.pos].text else: ""
      if setName.len == 0 or not r.hasSetNamed(setName):
        r.fail("Cardinality ranges over '" & setName & "', which is not a constant set of the model")
        return fls()
      inc r.pos
      r.expectOp(":")
      r.bound.add name
      let pred = parseImplies(r)
      r.bound.setLen(r.bound.len - 1)
      r.expectOp("}")
      r.expectOp(")")
      return count(name, setName, pred)
    if r.isBound(tok.text): return param(tok.text)
    let vi = r.findStateVar(tok.text)
    if vi >= 0:
      let dims = indexSets(r.m.vars[vi]).len
      if dims == 0: return stateVar(tok.text)
      result = Expr(kind: ekIndex, name: tok.text, args: @[])
      for k in 0 ..< dims:
        if not r.isOp("["):
          r.fail("the state variable '" & tok.text & "' is indexed and needs " &
            (if dims == 1: "an index" else: $dims & " indexes"))
          return fls()
        inc r.pos
        result.args.add parseImplies(r)
        r.expectOp("]")
      return
    let di = r.findDef(tok.text)
    if di >= 0: return expandDef(r, di)
    r.fail("the name '" & tok.text & "' is neither a state variable, a bound name nor a definition of the props file")
    return fls()

func parseUnary(r: var Rd): Expr {.raises: [].}

func parseAdd(r: var Rd): Expr {.raises: [].} =
  result = parseUnary(r)
  while r.isOp("+") or r.isOp("-"):
    let plusOp = r.isOp("+")
    inc r.pos
    let rhs = parseUnary(r)
    result = if plusOp: plus(result, rhs) else: minus(result, rhs)

func parseCmp(r: var Rd): Expr {.raises: [].}

func parseUnary(r: var Rd): Expr {.raises: [].} =
  if r.isOp("~"):
    inc r.pos
    return neg(parseCmp(r))
  if r.isOp("-"):
    inc r.pos
    if r.pos < r.toks.len and r.toks[r.pos].kind == tkNum:
      let e = parseAtom(r)
      return num(-e.intVal)
    r.fail("a unary minus is read only before a number")
    return fls()
  result = parseAtom(r)

func parseCmp(r: var Rd): Expr {.raises: [].} =
  let l = parseAdd(r)
  if r.atEnd: return l
  let tok = r.toks[r.pos]
  if tok.kind != tkOp: return l
  case tok.text
  of "=":
    inc r.pos
    return eq(l, parseAdd(r))
  of "#", "/=":
    inc r.pos
    return neq(l, parseAdd(r))
  of "<":
    inc r.pos
    return lt(l, parseAdd(r))
  of "<=":
    inc r.pos
    return le(l, parseAdd(r))
  of ">":
    inc r.pos
    return gt(l, parseAdd(r))
  of ">=":
    inc r.pos
    return ge(l, parseAdd(r))
  of "\\in", "\\notin":
    inc r.pos
    if not r.isOp("{"):
      r.fail("membership is read only in a listed set { ... }")
      return fls()
    let members = parseSetLiteral(r)
    let isIn = tok.text == "\\in"
    if members.len == 0: return if isIn: fls() else: tru()
    result = if isIn: eq(l, members[0]) else: neq(l, members[0])
    for k in 1 ..< members.len:
      result = if isIn: disj(result, eq(l, members[k])) else: conj(result, neq(l, members[k]))
  else:
    return l

func parseJunction(r: var Rd): Expr {.raises: [].} =
  result = parseCmp(r)
  var opText = ""
  while r.isOp("/\\") or r.isOp("\\/"):
    let cur = r.toks[r.pos].text
    if opText.len == 0: opText = cur
    elif opText != cur:
      r.fail("/\\ and \\/ are mixed without parentheses")
      return fls()
    inc r.pos
    let rhs = parseCmp(r)
    result = if cur == "/\\": conj(result, rhs) else: disj(result, rhs)

func parseImplies(r: var Rd): Expr {.raises: [].} =
  let l = parseJunction(r)
  if r.isOp("=>"):
    inc r.pos
    return implies(l, parseImplies(r))
  result = l

func firstOnLine(toks: seq[Token], i: int): bool {.raises: [].} =
  i == 0 or toks[i - 1].line != toks[i].line

func parseBody(r: var Rd): Expr {.raises: [].} =
  ## A body, or a bulleted list /\ a /\ b whose items are the tokens between
  ## bullets of the same column that start a line.
  if not (r.isOp("/\\") or r.isOp("\\/")):
    return parseImplies(r)
  let bullet = r.toks[r.pos].text
  let col = r.toks[r.pos].col
  var starts: seq[int] = @[]
  for i in r.pos ..< r.toks.len:
    if r.toks[i].kind == tkOp and r.toks[i].text == bullet and r.toks[i].col == col and
       firstOnLine(r.toks, i):
      starts.add i
  var items: seq[Expr] = @[]
  let savedToks = r.toks
  for k in 0 ..< starts.len:
    let s = starts[k] + 1
    let e = if k + 1 < starts.len: starts[k + 1] else: savedToks.len
    var slice: seq[Token] = @[]
    for j in s ..< e: slice.add savedToks[j]
    r.toks = slice
    r.pos = 0
    items.add parseBody(r)
    if not r.failed and not r.atEnd:
      r.fail("unexpected " & describe(r))
  r.toks = savedToks
  r.pos = r.toks.len
  if items.len == 0: return fls()
  result = items[0]
  for k in 1 ..< items.len:
    result = if bullet == "/\\": conj(result, items[k]) else: disj(result, items[k])

func readProps*(m: Model, text: string): PropsResult {.raises: [].} =
  ## The invariants named in m.propsInvariants, read from the text of the
  ## props file, in that order. Problems stop an invariant; the others are read.
  result = PropsResult(invariants: @[], problems: @[])
  if m.propsInvariants.len == 0: return
  var lexProblems: seq[string] = @[]
  let toks = tokenize(text, lexProblems)
  for p in lexProblems: result.problems.add "props file: " & p
  var r = Rd(m: m, defs: splitDefs(toks), toks: @[], pos: 0, bound: @[], stack: @[],
             owner: "", problems: @[], failed: false)
  for name in m.propsInvariants:
    let di = r.findDef(name)
    if di < 0:
      result.problems.add "hand-written invariant '" & name & "' is not defined in the props file"
      continue
    r.owner = name
    r.failed = false
    r.bound = @[]
    r.stack = @[]
    let before = r.problems.len
    let body = expandDef(r, di)
    if r.problems.len == before:
      result.invariants.add Invariant(name: name, body: body)
  for p in r.problems: result.problems.add p
