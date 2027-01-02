## Reads a state machine out of a semchecked nimony module (as plain nodes) and
## builds the nim_statemodel IR. No nimony API here, so the logic stays apart
## from how the tree is read. Decisions: docs/design.md (what a transition
## is), docs/design.md (statements are followed in order, and every write to the
## machine is either in the model or an error), docs/design.md (conversions).
import std / [strutils, options]
import "../../src/nim_statemodel"

type
  NodeKind* = enum
    nkTag, nkSym, nkSymDef, nkIdent, nkStr, nkInt, nkEmpty, nkOther

  Node* = object
    kind*: NodeKind
    text*: string        # tag name, symbol text, identifier or string value
    ival*: int
    kids*: seq[Node]

  Verdict* = object
    name*: string
    why*: string

  Finding* = object
    at*: int             # position among the module's statements
    text*: string

  Extraction* = object
    model*: Model
    signatures*: seq[string]  # of every transition, for docs/design.md
    harmless*: seq[string]    # and of the other routines that take the machine by var
    varProcs*: int            # routines that take the machine by var
    transitions*: int         # recognised as transitions
    declined*: seq[Verdict]   # routines the mapping cannot express (a compile error)
    unrecognised*: seq[Verdict]  # var-<machine> routines that are not transitions
    findings*: seq[Finding]   # writes that the model would miss (a compile error)
    problems*: seq[string]    # module-level problems (no fields, no initial state)
    conversions*: seq[Conversion]  # procs that make the machine out of an older type
    unmarked*: seq[string]    # routines from the machine to bool that are not invariants

  ValueKind = enum
    vkBool, vkInt, vkEnum, vkIndex   # vkIndex: a member of an index set

  FieldInfo = object
    name: string         # as in the model
    full: string         # the symbol
    kind: ValueKind      # of the field, or of the elements of an array
    enumName: string
    lo, hi: int          # vkInt
    indexName: string    # the index enum of an array, "" for a scalar
    given: Node          # the default value in the type, or empty

  EnumInfo = object
    name: string
    members: seq[string]
    fulls: seq[string]   # the symbols; two enums may use the same names

  Val = object
    ok: bool
    why: string
    e: Expr
    kind: ValueKind
    enumName: string     # vkEnum: the enum; vkIndex: the set

  Local = object
    full: string
    val: Val

  Layer = object
    ## One write to an array: of one element, or of every element under a name.
    each: bool
    binder: string
    index: Expr
    value: Expr

  FieldState = object
    scalar: Expr
    layers: seq[Layer]   # oldest first; what they do not cover is the old value

  Ctx = object
    machine: string
    typeSym: string      # the full symbol of the machine's type
    machineFull: string  # the parameter of the routine that is being read
    oldFull: string      # in a conversion: the parameter, and machineFull is the result
    oldFrom: int         # in a conversion: from here on the fields are those of the parameter
    byElement: bool      # in a conversion, elements of an index set may be named
    ownSuffix: string    # ".modname", which ends the module's symbols
    initProc: string     # full name
    initState: seq[FieldState]
    fields: seq[FieldInfo]
    enums: seq[EnumInfo]
    holders: seq[string] # every variable, parameter and field that is a machine
    containers: seq[string]  # the types of the module that have a machine inside
    start: seq[string]   # the initial state, as 'field=value'

  Run = object
    ## Where the execution of a routine stands, in terms of the state before it.
    fields: seq[FieldState]
    locals: seq[Local]
    left: Expr           # when this holds, the routine has already returned
    guards: seq[Expr]
    touched: bool        # something was written
    loopName: string     # inside a for loop over an index set
    crossReads: seq[string]   # arrays read in the loop at another index
    why: string          # not empty: the routine cannot be mapped

func emptyNode*(): Node = Node(kind: nkEmpty, text: "", ival: 0, kids: @[])

func isTag*(n: Node, t: string): bool = n.kind == nkTag and n.text == t

func kid*(n: Node, i: int): Node =
  if i >= 0 and i < n.kids.len: n.kids[i] else: emptyNode()

func lastKid*(n: Node): Node = n.kid(n.kids.len - 1)

func baseName*(s: string): string =
  result = ""
  for c in s:
    if c == '.': break
    result.add c

func isUnsafeTag*(t: string): bool =
  ## What goes around the rules of the language.
  t == "addr" or t == "cast" or t == "emit" or t == "asm" or t == "pragmax" or t == "hconv" or t == "conv"

func isSymbolLike*(n: Node): bool = n.kind == nkSym or n.kind == nkSymDef

func isRoutine*(n: Node): bool =
  n.isTag("proc") or n.isTag("func") or n.isTag("method") or n.isTag("converter") or
    n.isTag("iterator") or n.isTag("macro")

func flatten(n: Node, outp: var seq[Node]) =
  if n.isTag("stmts") or n.isTag("scope"):
    for k in n.kids: flatten(k, outp)
  elif n.kind != nkEmpty:
    outp.add n

func bodyOf(n: Node): seq[Node] =
  result = @[]
  flatten(n, result)

func findEnum(c: Ctx, name: string): int =
  result = -1
  for i, e in c.enums:
    if e.name == name: return i

func enumOfMember(c: Ctx, full: string): string =
  result = ""
  for e in c.enums:
    for m in e.fulls:
      if m == full: return e.name

func isIndexSet(c: Ctx, name: string): bool =
  result = false
  for f in c.fields:
    if f.indexName.len > 0 and f.indexName == name: result = true

func findField(c: Ctx, full: string): int =
  result = -1
  for i, f in c.fields:
    if f.full == full: return i

# ---- expressions of the model ----

func same(a, b: Expr): bool =
  if a.kind != b.kind or a.args.len != b.args.len: return false
  result = true
  case a.kind
  of ekBool: result = a.boolVal == b.boolVal
  of ekInt: result = a.intVal == b.intVal
  of ekStr, ekVar, ekParam, ekIndex: result = a.name == b.name
  of ekBin: result = a.op == b.op
  of ekNot, ekIf: discard
  of ekCount, ekForall, ekExists: result = a.boundName == b.boundName and a.setName == b.setName
  if result:
    for i in 0 ..< a.args.len:
      if not same(a.args[i], b.args[i]): return false

func isTrue(e: Expr): bool = e.kind == ekBool and e.boolVal
func isFalse(e: Expr): bool = e.kind == ekBool and not e.boolVal

func negated(e: Expr): Expr =
  if e.isTrue: fls()
  elif e.isFalse: tru()
  elif e.kind == ekNot: e.args[0]
  else: neg(e)

func both(a, b: Expr): Expr =
  if a.isTrue: b
  elif b.isTrue: a
  elif a.isFalse or b.isFalse: fls()
  else: conj(a, b)

func either(a, b: Expr): Expr =
  if a.isFalse: b
  elif b.isFalse: a
  elif a.isTrue or b.isTrue: tru()
  else: disj(a, b)

func choose(c, a, b: Expr): Expr =
  if c.isTrue: a
  elif c.isFalse: b
  elif same(a, b): a
  else: ifElse(c, a, b)

func chooseCond(c, a, b: Expr): Expr =
  ## choose for conditions, without an IF where and and or can say it.
  if same(a, b): a
  elif a.isTrue: either(c, b)
  elif b.isFalse: both(c, a)
  elif a.isFalse: both(negated(c), b)
  elif b.isTrue: either(negated(c), a)
  else: ifElse(c, a, b)

func renamed(e: Expr, name: string, by: Expr): Expr =
  ## e with by in the place of the bound name.
  if e.kind == ekParam:
    return (if e.name == name: by else: e)
  result = e
  if e.kind in {ekCount, ekForall, ekExists} and e.boundName == name: return
  for i in 0 ..< e.args.len: result.args[i] = renamed(e.args[i], name, by)

# ---- values ----

func failVal(why: string): Val =
  Val(ok: false, why: why, e: tru(), kind: vkBool, enumName: "")

func okVal(e: Expr, kind: ValueKind, enumName = ""): Val =
  Val(ok: true, why: "", e: e, kind: kind, enumName: enumName)

func isMachineRef(n: Node, c: Ctx): bool =
  ## 'r' or '(hderef r)' where r is the machine parameter.
  if n.isTag("hderef") or n.isTag("haddr"): isMachineRef(n.kid(0), c)
  else: n.isSymbolLike and n.text.len > 0 and (n.text == c.machineFull or n.text == c.oldFull)

func fieldOfDot(n: Node, c: Ctx): int =
  ## Index of the machine field a '(dot r f ...)' reads, or -1.
  result = -1
  if n.isTag("dot") and n.kid(0).isMachineRef(c) and n.kid(1).isSymbolLike:
    result = c.findField(n.kid(1).text)
    if c.byElement:
      # two types may have fields of one name, and then also of one symbol
      var base = n.kid(0)
      while base.isTag("hderef") or base.isTag("haddr"): base = base.kid(0)
      let isOld = base.text == c.oldFull
      result = -1
      for i, f in c.fields:
        if f.full == n.kid(1).text and (i >= c.oldFrom) == isOld: return i

func readArray(c: Ctx, st: var Run, fi: int, index: Expr): Expr =
  let f = c.fields[fi]
  if st.loopName.len > 0 and not (index.kind == ekParam and index.name == st.loopName):
    st.crossReads.add f.name
  result = at(f.name, index)
  for l in st.fields[fi].layers:
    if l.each: result = renamed(l.value, l.binder, index)
    elif same(l.index, index): result = l.value
    elif l.index.kind == ekStr and index.kind == ekStr: discard      # two different elements
    else: result = choose(eq(index, l.index), l.value, result)

func toCond(n: Node, c: Ctx, st: var Run): Val

func toIndex(n: Node, c: Ctx, st: var Run, setName: string): Val =
  if n.kind == nkSym:
    for l in st.locals:
      if l.full == n.text and l.val.ok and l.val.kind == vkIndex and l.val.enumName == setName:
        return l.val
    if c.enumOfMember(n.text) == setName:
      if c.byElement: return okVal(lit(n.text.baseName), vkIndex, setName)
      return failVal("'" & n.text.baseName & "' names one element of " & setName &
        "; the model treats all elements alike")
  failVal("an index is not a parameter of type " & setName)

func toValue(n: Node, c: Ctx, st: var Run): Val =
  if n.isTag("true"): return okVal(tru(), vkBool)
  if n.isTag("false"): return okVal(fls(), vkBool)
  if n.kind == nkInt: return okVal(num(n.ival), vkInt)
  if n.kind == nkSym:
    for l in st.locals:
      if l.full == n.text: return l.val
    let en = c.enumOfMember(n.text)
    if en.len > 0:
      if c.isIndexSet(en) and c.byElement: return okVal(lit(n.text.baseName), vkIndex, en)
      if c.isIndexSet(en):
        return failVal("'" & n.text.baseName & "' names one element of " & en &
          "; the model treats all elements alike")
      return okVal(lit(n.text.baseName), vkEnum, en)
    return failVal("the name '" & n.text.baseName & "' is not a state value")
  if n.isTag("expr") and n.kids.len == 1: return toValue(n.kid(0), c, st)
  if n.isTag("par"): return toValue(n.kid(0), c, st)
  if n.isTag("dot"):
    let fi = fieldOfDot(n, c)
    if fi < 0: return failVal("a field read that is not a field of the machine")
    let f = c.fields[fi]
    if f.indexName.len > 0: return failVal("the array field '" & f.name & "' is read without an index")
    return okVal(st.fields[fi].scalar, f.kind, f.enumName)
  if n.isTag("arrat"):
    let fi = fieldOfDot(n.kid(0), c)
    if fi < 0 or c.fields[fi].indexName.len == 0:
      return failVal("an index of something that is not an array field of the machine")
    let ix = toIndex(n.kid(1), c, st, c.fields[fi].indexName)
    if not ix.ok: return ix
    return okVal(readArray(c, st, fi, ix.e), c.fields[fi].kind, c.fields[fi].enumName)
  if n.isTag("add") or n.isTag("sub"):
    let a = toValue(n.kid(1), c, st)
    if not a.ok: return a
    let b = toValue(n.kid(2), c, st)
    if not b.ok: return b
    if a.kind != vkInt or b.kind != vkInt: return failVal("a sum of something that is not a number")
    return okVal((if n.isTag("add"): plus(a.e, b.e) else: minus(a.e, b.e)), vkInt)
  if n.isTag("call") or n.isTag("cmd"):
    return failVal("it calls '" & n.kid(0).text.baseName & "' for a value; a template would be read as if it were written here")
  if n.isTag("and") or n.isTag("or") or n.isTag("not") or n.isTag("eq") or n.isTag("neq") or
     n.isTag("lt") or n.isTag("le") or n.isTag("inset"):
    return toCond(n, c, st)
  failVal("the expression '" & n.text & "' cannot be written in the model")

func asCond(v: Val): Val =
  ## A bool state variable is compared with TRUE, as the hand-written models say it.
  if not v.ok: return v
  if v.kind != vkBool: return failVal("a condition that is not a bool")
  if v.e.kind in {ekVar, ekIndex}: return okVal(eq(v.e, tru()), vkBool)
  v

func toCond(n: Node, c: Ctx, st: var Run): Val =
  if (n.isTag("expr") and n.kids.len == 1) or n.isTag("par"): return toCond(n.kid(0), c, st)
  if n.isTag("and") or n.isTag("or"):
    let a = toCond(n.kid(0), c, st)
    if not a.ok: return a
    let b = toCond(n.kid(1), c, st)
    if not b.ok: return b
    return okVal((if n.isTag("and"): both(a.e, b.e) else: either(a.e, b.e)), vkBool)
  if n.isTag("not"):
    let inner = toValue(n.kid(0), c, st)
    if not inner.ok: return inner
    if inner.kind != vkBool: return failVal("a condition that is not a bool")
    if inner.e.kind in {ekVar, ekIndex}: return okVal(eq(inner.e, fls()), vkBool)
    if inner.e.kind == ekBin and inner.e.op == boEq: return okVal(neq(inner.e.args[0], inner.e.args[1]), vkBool)
    return okVal(negated(inner.e), vkBool)
  if n.isTag("eq") or n.isTag("neq") or n.isTag("lt") or n.isTag("le"):
    let a = toValue(n.kid(1), c, st)
    if not a.ok: return a
    let b = toValue(n.kid(2), c, st)
    if not b.ok: return b
    if a.kind != b.kind or a.enumName != b.enumName:
      return failVal("a comparison of two different types")
    if n.isTag("lt") or n.isTag("le"):
      if a.kind != vkInt: return failVal("an order between values that are not numbers")
      return okVal((if n.isTag("lt"): lt(a.e, b.e) else: le(a.e, b.e)), vkBool)
    return okVal((if n.isTag("eq"): eq(a.e, b.e) else: neq(a.e, b.e)), vkBool)
  if n.isTag("inset"):
    let x = toValue(n.kid(2), c, st)
    if not x.ok: return x
    if not n.kid(1).isTag("setconstr"): return failVal("a set that is not written out")
    var any = fls()
    for i in 1 ..< n.kid(1).kids.len:
      let y = toValue(n.kid(1).kids[i], c, st)
      if not y.ok: return y
      if y.kind != x.kind or y.enumName != x.enumName: return failVal("a comparison of two different types")
      any = either(any, eq(x.e, y.e))
    return okVal(any, vkBool)
  asCond(toValue(n, c, st))

# ---- what a piece of code touches ----

func isMachineField(n: Node, c: Ctx): bool =
  n.isTag("dot") and n.kid(1).isSymbolLike and c.findField(n.kid(1).text) >= 0

func reachesField(n: Node, c: Ctx): bool =
  ## The place n is a field of a machine, or inside of one. Any machine, not only the
  ## parameter.
  if n.isMachineField(c): return true
  if n.isTag("tupconstr"):       # '(a, b) = …'
    for k in n.kids:
      if reachesField(k, c): return true
    return false
  if n.isTag("dot") or n.isTag("arrat") or n.isTag("hderef") or n.isTag("haddr") or
     n.isTag("deref") or n.isTag("pat") or n.isTag("at") or n.isTag("ddot"):
    return reachesField(n.kid(0), c)
  if n.isTag("expr") or n.isTag("conv") or n.isTag("hconv") or n.isTag("cast"):
    return reachesField(n.lastKid, c)
  false

func writtenPlace(n: Node): Node =
  if n.isTag("asgn"): n.kid(0)
  elif n.isTag("inc") or n.isTag("dec") or n.isTag("incl") or n.isTag("excl"): n.kid(1)
  else: emptyNode()

func writesMachine(n: Node, c: Ctx): bool =
  let p = writtenPlace(n)
  if p.kind != nkEmpty and (reachesField(p, c) or p.isMachineRef(c)): return true
  for k in n.kids:
    if writesMachine(k, c): return true
  false

func leaves(n: Node): bool =
  if n.isTag("ret") or n.isTag("raise") or n.isTag("break") or n.isTag("continue"): return true
  if n.isRoutine: return false
  for k in n.kids:
    if leaves(k): return true
  false

func isInert(n: Node, c: Ctx): bool = not writesMachine(n, c) and not leaves(n)

func calleeOf*(n: Node): Node =
  if n.isTag("call") or n.isTag("cmd") or n.isTag("callstrlit") or n.isTag("infix") or
     n.isTag("prefix") or n.isTag("hcall") or n.isTag("proccall"): n.kid(0)
  else: emptyNode()

func dots(s: string): int =
  result = 0
  for c in s:
    if c == '.': inc result

func ownCall(n: Node, c: Ctx, routines: seq[Node]): string =
  ## The name of something n calls that is, or may be, code of this module.
  result = ""
  let callee = calleeOf(n)
  if callee.kind != nkEmpty:
    if callee.kind != nkSym or dots(callee.text) < 2: return "a routine in a variable"
    for r in routines:
      if r.kid(0).text.baseName == callee.text.baseName and callee.text.endsWith(c.ownSuffix):
        return "'" & callee.text.baseName & "'"
  for k in n.kids:
    let inner = ownCall(k, c, routines)
    if inner.len > 0: return inner

# ---- following the statements ----

func freshName(st: Run, wanted: string): string =
  result = wanted
  var n = 1
  var again = true
  while again:
    again = false
    for l in st.locals:
      if l.full.baseName == result: again = true
    if again:
      inc n
      result = wanted & $n

func readLayers(c: Ctx, fi: int, layers: seq[Layer], index: Expr): Expr =
  var tmp = Run(fields: @[], locals: @[], left: fls(), guards: @[], touched: false,
                loopName: "", crossReads: @[], why: "")
  for i in 0 ..< c.fields.len:
    tmp.fields.add FieldState(scalar: tru(), layers: (if i == fi: layers else: @[]))
  readArray(c, tmp, fi, index)

func sameLayer(a, b: Layer): bool =
  a.each == b.each and a.binder == b.binder and same(a.index, b.index) and same(a.value, b.value)

func mergeLayers(c: Ctx, fi: int, cond: Expr, a, b: seq[Layer], binder: string): seq[Layer] =
  ## What the array holds when cond picks between two histories. How far they agree is
  ## compared and not counted, as a second write to an element replaces the first.
  result = @[]
  var shared = 0
  while shared < a.len and shared < b.len and sameLayer(a[shared], b[shared]): inc shared
  for i in 0 ..< shared: result.add a[i]
  let na = a.len - shared
  let nb = b.len - shared
  if na == 0 and nb == 0: return
  if na <= 1 and nb <= 1:
    let one = if na == 1: a[shared] else: b[shared]
    if not one.each and (na == 0 or nb == 0 or (not b[shared].each and same(a[shared].index, b[shared].index))):
      result.add Layer(each: false, binder: "", index: one.index,
        value: choose(cond, readLayers(c, fi, a, one.index), readLayers(c, fi, b, one.index)))
      return
  let i = param(binder)
  result.add Layer(each: true, binder: binder, index: tru(),
    value: choose(cond, readLayers(c, fi, a, i), readLayers(c, fi, b, i)))

func merged(c: Ctx, before: Run, cond: Expr, a, b: Run): Run =
  ## The state after "if cond: a else: b".
  result = b
  result.touched = a.touched or b.touched
  result.why = if a.why.len > 0: a.why else: b.why
  result.left = chooseCond(cond, a.left, b.left)
  for x in a.crossReads: result.crossReads.add x
  let binder = freshName(before, "x")
  for i in 0 ..< c.fields.len:
    if c.fields[i].indexName.len == 0:
      result.fields[i].scalar = choose(cond, a.fields[i].scalar, b.fields[i].scalar)
    else:
      result.fields[i].layers = mergeLayers(c, i, cond, a.fields[i].layers, b.fields[i].layers, binder)
  for i in 0 ..< before.locals.len:
    let x = a.locals[i].val
    let y = b.locals[i].val
    if not x.ok: result.locals[i].val = x
    elif y.ok: result.locals[i].val.e = choose(cond, x.e, y.e)
  result.locals.setLen before.locals.len

func arrayValue(n: Node, c: Ctx, st: var Run, f: FieldInfo): Val =
  ## '[x, x]': one value for every element.
  result = failVal("the array '" & f.name & "' gets something else than one value for all its elements")
  if not n.isTag("aconstr"): return
  for i in 1 ..< n.kids.len:
    let v = toValue(n.kids[i], c, st)
    if not v.ok: return v
    if i == 1: result = v
    elif not same(v.e, result.e):
      return failVal("the values of the array '" & f.name & "' differ between its elements")

func fits(v: Val, f: FieldInfo): Val =
  if not v.ok: return v
  if v.kind != f.kind or v.enumName != f.enumName:
    return failVal("the value for '" & f.name & "' has another type")
  v

func setElement(st: var Run, fi: int, index, value: Expr) =
  ## A second write to the same element replaces the first.
  let n = st.fields[fi].layers.len
  if n > 0 and not st.fields[fi].layers[n - 1].each and same(st.fields[fi].layers[n - 1].index, index):
    st.fields[fi].layers[n - 1].value = value
  else:
    st.fields[fi].layers.add Layer(each: false, binder: "", index: index, value: value)

func setAll(st: var Run, fi: int, binder: string, value: Expr) =
  st.fields[fi].layers.add Layer(each: true, binder: binder, index: tru(), value: value)

func setArray(c: Ctx, st: var Run, fi: int, value: Node) =
  ## In a conversion: '[a, b, c]', or a whole array of the old type.
  let f = c.fields[fi]
  let source = fieldOfDot(value, c)
  if source >= 0:
    let s = c.fields[source]
    if s.indexName != f.indexName or s.kind != f.kind or s.enumName != f.enumName:
      st.why = "the array for '" & f.name & "' has another type"
      return
    let binder = freshName(st, "x")
    setAll(st, fi, binder, readLayers(c, source, st.fields[source].layers, param(binder)))
    return
  let members = c.enums[c.findEnum(f.indexName)].members
  if not value.isTag("aconstr") or value.kids.len != members.len + 1:
    st.why = "the array '" & f.name & "' gets something else than one value for each of its elements"
    return
  for i in 1 ..< value.kids.len:
    let v = fits(toValue(value.kids[i], c, st), f)
    if not v.ok:
      st.why = v.why
      return
    setElement(st, fi, lit(members[i - 1]), v.e)

func construct(c: Ctx, st: var Run, value: Node) =
  ## 'result = T(a: x, …)' in a conversion. A field that is not written out stays unknown.
  for kv in value.kids:
    if not kv.isTag("kv"): continue
    let fi = c.findField(kv.kid(0).text)
    if fi < 0:
      st.why = "it constructs something that is not a " & c.machine
      return
    if c.fields[fi].indexName.len > 0: setArray(c, st, fi, kv.kid(1))
    else:
      let v = fits(toValue(kv.kid(1), c, st), c.fields[fi])
      if not v.ok: st.why = v.why
      else: st.fields[fi].scalar = v.e
    if st.why.len > 0: return

func execAssign(c: Ctx, st: var Run, place, value: Node, delta: int) =
  ## place = value, or place = place + delta * value for inc and dec.
  st.touched = true
  if place.isMachineRef(c):
    if delta == 0 and calleeOf(value).kind == nkSym and calleeOf(value).text == c.initProc:
      st.fields = c.initState
    elif c.byElement and value.isTag("oconstr"): construct(c, st, value)
    else:
      st.why = "the whole machine is assigned something else than its initial state"
    return
  if place.isTag("tupconstr"):
    st.why = "an assignment to several places at once"
    return
  let target = if place.isTag("arrat"): place.kid(0) else: place
  let fi = fieldOfDot(target, c)
  if fi < 0:
    st.why = "it writes to a machine that is not its parameter"
    return
  let f = c.fields[fi]
  if c.byElement and f.indexName.len > 0 and not place.isTag("arrat") and delta == 0:
    setArray(c, st, fi, value)
    return
  var v = failVal("")
  if f.indexName.len > 0 and not place.isTag("arrat"): v = arrayValue(value, c, st, f)
  else: v = toValue(value, c, st)
  if v.ok and delta != 0:
    let old = toValue(place, c, st)
    if not old.ok: v = old
    else: v = okVal((if delta > 0: plus(old.e, v.e) else: minus(old.e, v.e)), vkInt)
  v = fits(v, f)
  if not v.ok:
    st.why = v.why
    return
  if f.indexName.len == 0: st.fields[fi].scalar = v.e
  elif place.isTag("arrat"):
    let ix = toIndex(place.kid(1), c, st, f.indexName)
    if not ix.ok: st.why = ix.why
    else: setElement(st, fi, ix.e, v.e)
  else: setAll(st, fi, freshName(st, "x"), v.e)

func setLocal(st: var Run, full: string, v: Val) =
  for i in 0 ..< st.locals.len:
    if st.locals[i].full == full:
      st.locals[i].val = v
      return

func forgetLocals(st: var Run, n: Node) =
  ## After code that is not followed, the locals it writes hold something unknown.
  let p = writtenPlace(n)
  if p.kind == nkSym: setLocal(st, p.text, failVal("'" & p.text.baseName & "' is not known here"))
  if calleeOf(n).kind != nkEmpty:
    # it may take a local by var
    for i in 1 ..< n.kids.len:
      if n.kids[i].kind == nkSym:
        for k in 0 ..< st.locals.len:
          if st.locals[k].full == n.kids[i].text and st.locals[k].val.kind != vkIndex:
            st.locals[k].val = failVal("'" & n.kids[i].text.baseName & "' may have been changed by a call")
  for k in n.kids: forgetLocals(st, k)

func loopSet(n: Node, c: Ctx): string =
  ## The enum that 'for u in Users' goes through, "" for any other loop.
  result = ""
  let it = n.kid(0)
  if calleeOf(it).kind == nkSym and calleeOf(it).text.baseName == "items" and it.kids.len == 2 and
     it.kid(1).kind == nkSym and c.findEnum(it.kid(1).text.baseName) >= 0 and
     it.kid(1).text.endsWith(c.ownSuffix) and n.kid(1).kids.len == 1:
    result = it.kid(1).text.baseName

func execList(c: Ctx, stmts: seq[Node], start: int, st: var Run, top: bool)

func execBranches(c: Ctx, conds: seq[Expr], bodies: seq[seq[Node]], k: int, st: var Run) =
  if k >= bodies.len or st.why.len > 0: return
  if k >= conds.len:          # the else branch
    execList(c, bodies[k], 0, st, false)
    return
  let before = st
  var a = st
  execList(c, bodies[k], 0, a, false)
  var b = st
  execBranches(c, conds, bodies, k + 1, b)
  st = merged(c, before, conds[k], a, b)

func caseBranches(c: Ctx, n: Node, st: var Run, conds: var seq[Expr], bodies: var seq[seq[Node]]) =
  let sel = toValue(n.kid(0), c, st)
  if not sel.ok:
    st.why = sel.why
    return
  if sel.kind != vkEnum and sel.kind != vkInt and sel.kind != vkBool:
    st.why = "a case on something that is not a state field"
    return
  var covered: seq[string] = @[]
  for i in 1 ..< n.kids.len:
    let br = n.kids[i]
    if br.isTag("of"):
      var cond = fls()
      for v in br.kid(0).kids:
        let x = toValue(v, c, st)
        if not x.ok or x.kind != sel.kind:
          st.why = "a case branch that is not a plain list of state values"
          return
        if x.e.kind == ekStr: covered.add x.e.name
        cond = either(cond, eq(sel.e, x.e))
      conds.add cond
      bodies.add bodyOf(br.kid(1))
    elif br.isTag("else"):
      # Written as the values that are left, which reads better than a negation.
      let ei = c.findEnum(sel.enumName)
      if ei >= 0:
        var cond = fls()
        for m in c.enums[ei].members:
          var known = false
          for x in covered:
            if x == m: known = true
          if not known: cond = either(cond, eq(sel.e, lit(m)))
        conds.add cond
      bodies.add bodyOf(br.kid(0))
    else:
      st.why = "a case branch that is not a plain list of state values"
      return
  let whole = c.findEnum(sel.enumName)
  if c.byElement and conds.len > 0 and conds.len == bodies.len and whole >= 0 and
     covered.len == c.enums[whole].members.len:
    conds.setLen conds.len - 1       # all values are named, so the last branch is the rest

func ifBranches(c: Ctx, n: Node, st: var Run, conds: var seq[Expr], bodies: var seq[seq[Node]]) =
  for br in n.kids:
    if br.isTag("elif"):
      let g = toCond(br.kid(0), c, st)
      if not g.ok:
        st.why = g.why
        return
      conds.add g.e
      bodies.add bodyOf(br.kid(1))
    else: bodies.add bodyOf(br.kid(0))

func execFor(c: Ctx, n: Node, st: var Run) =
  let setName = loopSet(n, c)
  if setName.len == 0 or not c.isIndexSet(setName):
    st.why = "a loop that does not go through all values of an index enum"
    return
  if st.loopName.len > 0:
    st.why = "a loop inside of a loop that writes"
    return
  let v = n.kid(1).kid(0).kid(0).text
  let u = freshName(st, v.baseName)    # it may have the name of a parameter
  let before = st
  var one = st
  one.loopName = u
  one.locals.add Local(full: v, val: okVal(param(u), vkIndex, setName))
  execList(c, bodyOf(n.kid(2)), 0, one, false)
  if one.why.len > 0:
    st.why = one.why
    return
  if not one.left.isFalse:
    st.why = "a loop that is left early"
    return
  for i in 0 ..< before.locals.len:
    if one.locals[i].val.ok and before.locals[i].val.ok and not same(one.locals[i].val.e, before.locals[i].val.e):
      setLocal(st, before.locals[i].full, failVal("'" & before.locals[i].full.baseName & "' is changed in a loop"))
  for i in 0 ..< c.fields.len:
    let f = c.fields[i]
    if f.indexName.len == 0:
      let now = one.fields[i].scalar
      if c.byElement and now.kind == ekIf and now.args[1].isTrue and same(now.args[2], before.fields[i].scalar):
        # 'if cond: result.found = true'
        st.fields[i].scalar = either(before.fields[i].scalar, exists(u, setName, now.args[0]))
        st.touched = true
      elif not same(now, before.fields[i].scalar):
        st.why = "a loop that writes to '" & f.name & "', which every round changes again"
        return
    elif one.fields[i].layers.len > before.fields[i].layers.len:
      for x in one.crossReads:
        if x == f.name:
          st.why = "a loop that reads other elements of '" & f.name & "' than the one it writes"
          return
      let last = one.fields[i].layers[one.fields[i].layers.len - 1]
      if f.indexName != setName or one.fields[i].layers.len != before.fields[i].layers.len + 1 or last.each or
         not same(last.index, param(u)):
        st.why = "a loop that writes to other elements of '" & f.name & "' than its own"
        return
      setAll(st, i, u, last.value)
      st.touched = true

func tally(c: Ctx, n: Node, st: var Run): bool =
  ## 'for u in Users: if cond: inc n' and 'for u in Users: if cond: found = true'.
  result = false
  let setName = loopSet(n, c)
  if setName.len == 0 or not c.isIndexSet(setName): return
  let body = bodyOf(n.kid(2))
  if body.len != 1 or not body[0].isTag("if") or body[0].kids.len != 1 or not body[0].kid(0).isTag("elif"): return
  let inner = bodyOf(body[0].kid(0).kid(1))
  if inner.len != 1: return
  let counts = inner[0].isTag("inc") and inner[0].kid(1).kind == nkSym and inner[0].kids.len == 2
  let finds = inner[0].isTag("asgn") and inner[0].kid(0).kind == nkSym and inner[0].kid(1).isTag("true")
  if not counts and not finds: return
  let target = if counts: inner[0].kid(1).text else: inner[0].kid(0).text
  let v = n.kid(1).kid(0).kid(0).text
  st.locals.add Local(full: v, val: okVal(param(v.baseName), vkIndex, setName))
  let cond = toCond(body[0].kid(0).kid(0), c, st)
  st.locals.setLen st.locals.len - 1
  if not cond.ok: return
  for k in 0 ..< st.locals.len:
    if st.locals[k].full == target and st.locals[k].val.ok:
      let old = st.locals[k].val.e
      if counts and st.locals[k].val.kind == vkInt:
        let more = count(v.baseName, setName, cond.e)
        st.locals[k].val = okVal((if old.kind == ekInt and old.intVal == 0: more else: plus(old, more)), vkInt)
        return true
      if finds and st.locals[k].val.kind == vkBool:
        st.locals[k].val = okVal(either(old, exists(v.baseName, setName, cond.e)), vkBool)
        return true

func execOne(c: Ctx, s: Node, st: var Run) =
  if s.isTag("ret"):
    if writesMachine(s, c): st.why = "a result whose computation writes to the machine"
    st.left = tru()
  elif s.isTag("result") or s.isTag("let") or s.isTag("var") or s.isTag("cursor"):
    if writesMachine(s, c): st.why = "a declaration that writes to the machine"
    forgetLocals(st, s.lastKid)
    st.locals.add Local(full: s.kid(0).text, val: toValue(s.lastKid, c, st))
  elif s.isTag("if") and (c.byElement or not isInert(s, c)):
    var conds: seq[Expr] = @[]
    var bodies: seq[seq[Node]] = @[]
    ifBranches(c, s, st, conds, bodies)
    if st.why.len == 0: execBranches(c, conds, bodies, 0, st)
  elif s.isTag("case") and (c.byElement or not isInert(s, c)):
    var conds: seq[Expr] = @[]
    var bodies: seq[seq[Node]] = @[]
    caseBranches(c, s, st, conds, bodies)
    if st.why.len == 0: execBranches(c, conds, bodies, 0, st)
  elif s.isTag("for") and not isInert(s, c): execFor(c, s, st)
  elif c.byElement and s.isTag("for") and tally(c, s, st): discard
  elif s.isTag("asgn") and not isInert(s, c): execAssign(c, st, s.kid(0), s.kid(1), 0)
  elif (s.isTag("inc") or s.isTag("dec")) and not isInert(s, c):
    let by = if s.kids.len > 2 and s.kid(2).kind != nkEmpty: s.kid(2)
             else: Node(kind: nkInt, text: "", ival: 1, kids: @[])
    execAssign(c, st, s.kid(1), by, (if s.isTag("inc"): 1 else: -1))
  elif s.isTag("asgn") and s.kid(0).kind == nkSym:
    forgetLocals(st, s.kid(1))
    setLocal(st, s.kid(0).text, toValue(s.kid(1), c, st))
  elif isInert(s, c): forgetLocals(st, s)
  else: st.why = "a '" & s.text & "' statement that writes to the machine or leaves the routine"

func execList(c: Ctx, stmts: seq[Node], start: int, st: var Run, top: bool) =
  ## top: everything so far was a guard, so a condition around the rest is one, too.
  let declared = st.locals.len
  var i = start
  while i < stmts.len and st.why.len == 0:
    if st.left.isTrue: break
    if not st.left.isFalse:
      if top and not st.touched:
        # Left before anything changed: the transition is not enabled.
        st.guards.add negated(st.left)
        st.left = fls()
      else:
        let cond = st.left
        let before = st
        var rest = st
        rest.left = fls()
        execList(c, stmts, i, rest, false)
        var gone = before
        gone.left = tru()
        st = merged(c, before, cond, gone, rest)
        break
    let s = stmts[i]
    inc i
    if top and not st.touched and (s.isTag("if") or s.isTag("case")) and writesMachine(s, c):
      var restInert = true
      for k in i ..< stmts.len:
        if writesMachine(stmts[k], c): restInert = false
      # The only branch that does something is the guard.
      var conds: seq[Expr] = @[]
      var bodies: seq[seq[Node]] = @[]
      if s.isTag("if"): ifBranches(c, s, st, conds, bodies)
      else: caseBranches(c, s, st, conds, bodies)
      if st.why.len > 0: break
      var active = -1
      var others = 0
      for k in 0 ..< bodies.len:
        var inert = true
        for b in bodies[k]:
          if not isInert(b, c): inert = false
        if not inert:
          if active < 0: active = k
          else: inc others
      if restInert and others == 0 and active >= 0 and active < conds.len and (active == 0 or s.isTag("case")):
        st.guards.add conds[active]
        execList(c, bodies[active], 0, st, true)
        break
      execBranches(c, conds, bodies, 0, st)
      continue
    execOne(c, s, st)
  if st.locals.len > declared: st.locals.setLen declared

func freshRun(c: Ctx): Run =
  result = Run(fields: @[], locals: @[], left: fls(), guards: @[], touched: false,
               loopName: "", crossReads: @[], why: "")
  for f in c.fields: result.fields.add FieldState(scalar: stateVar(f.name), layers: @[])

func updatesOf(c: Ctx, st: Run): seq[Update] =
  result = @[]
  for i, f in c.fields:
    if f.indexName.len == 0:
      if not same(st.fields[i].scalar, stateVar(f.name)): result.add assign(f.name, st.fields[i].scalar)
    else:
      let ls = st.fields[i].layers
      if ls.len == 1 and not ls[0].each: result.add assignAt(f.name, ls[0].index, ls[0].value)
      elif ls.len > 0:
        let last = ls[ls.len - 1]
        let binder = if last.each: last.binder else: "x"
        result.add assignEach(f.name, @[binder], readLayers(c, i, ls, param(binder)))

# ---- invariants ----

type Told = object
  ## What a list of statements says about the result of a bool routine.
  why: string
  returns: Expr        # when it returns inside of the list
  value: bool          # what it returns then

func returnsIn(c: Ctx, stmts: seq[Node], st: var Run, value: var int): Told =
  ## For the body of a loop: the condition under which it returns. value is what it
  ## returns, -1 as long as that is not known.
  result = Told(why: "", returns: fls(), value: false)
  for s in stmts:
    if s.isTag("ret"):
      let v = toValue(s.kid(0), c, st)
      if not v.ok or v.e.kind != ekBool:
        result.why = "a loop returns something else than true or false"
        return
      let now = ord(v.e.boolVal)
      if value >= 0 and value != now:
        result.why = "a loop returns true in one place and false in another"
        return
      value = now
      result.returns = tru()
      return
    elif s.isTag("if"):
      var conds: seq[Expr] = @[]
      var bodies: seq[seq[Node]] = @[]
      ifBranches(c, s, st, conds, bodies)
      if st.why.len > 0:
        result.why = st.why
        return
      var reached = tru()
      for k in 0 ..< bodies.len:
        let inner = returnsIn(c, bodies[k], st, value)
        if inner.why.len > 0: return inner
        let here = if k < conds.len: both(reached, conds[k]) else: reached
        result.returns = either(result.returns, both(here, inner.returns))
        if k < conds.len: reached = both(reached, negated(conds[k]))
    elif s.isTag("for") and loopSet(s, c).len > 0 and c.isIndexSet(loopSet(s, c)):
      let v = s.kid(1).kid(0).kid(0).text
      st.locals.add Local(full: v, val: okVal(param(v.baseName), vkIndex, loopSet(s, c)))
      let inner = returnsIn(c, bodyOf(s.kid(2)), st, value)
      st.locals.setLen st.locals.len - 1
      if inner.why.len > 0: return inner
      if not inner.returns.isFalse:
        result.returns = either(result.returns, exists(v.baseName, loopSet(s, c), inner.returns))
    elif s.isTag("discard"): discard
    else:
      result.why = "a '" & s.text & "' inside of a loop"
      return

func resultOf(c: Ctx, stmts: seq[Node], start: int, st: var Run, answer: Val): Val =
  ## The value a bool routine returns, when answer is in its result so far.
  var cur = answer
  var i = start
  while i < stmts.len:
    let s = stmts[i]
    inc i
    if s.isTag("ret"):
      if s.kid(0).kind == nkEmpty or s.kid(0).text.startsWith("result."): return cur
      return toCond(s.kid(0), c, st)
    elif s.isTag("asgn") and s.kid(0).kind == nkSym and s.kid(0).text.startsWith("result."):
      cur = toCond(s.kid(1), c, st)
      if not cur.ok: return cur
    elif s.isTag("result"): discard
    elif s.isTag("let") or s.isTag("var"):
      st.locals.add Local(full: s.kid(0).text, val: toValue(s.lastKid, c, st))
    elif s.isTag("if"):
      var conds: seq[Expr] = @[]
      var bodies: seq[seq[Node]] = @[]
      ifBranches(c, s, st, conds, bodies)
      if st.why.len > 0: return failVal(st.why)
      var tail: seq[Node] = @[]
      for k in i ..< stmts.len: tail.add stmts[k]
      if bodies.len == conds.len: bodies.add @[]
      var k = bodies.len - 1
      var all = failVal("")
      while k >= 0:
        var list = bodies[k]
        for t in tail: list.add t
        var branch = st
        let v = resultOf(c, list, 0, branch, cur)
        if not v.ok: return v
        all = if k == bodies.len - 1: v else: okVal(chooseCond(conds[k], v.e, all.e), vkBool)
        dec k
      return all
    elif s.isTag("for"):
      if tally(c, s, st): continue
      var value = -1
      let whole = @[s]
      let told = returnsIn(c, whole, st, value)
      if told.why.len > 0: return failVal(told.why)
      let after = resultOf(c, stmts, i, st, cur)
      if not after.ok or value < 0: return after
      if value == 1: return okVal(either(told.returns, after.e), vkBool)
      # 'no u with p' is told as 'for every u not p'
      var held = negated(told.returns)
      if told.returns.kind == ekExists:
        held = forall(told.returns.boundName, told.returns.setName, negated(told.returns.args[0]))
      return okVal(both(held, after.e), vkBool)
    elif s.isTag("discard"): discard
    else: return failVal("a '" & s.text & "' statement")
  cur

# ---- the module ----

func capital(s: string): string =
  if s.len == 0: s else: s[0].toUpperAscii & s[1 .. ^1]

func isMachineType(t: Node, c: Ctx): bool = t.kind == nkSym and t.text == c.typeSym

func machineParams(r: Node, c: Ctx): seq[int] =
  ## Which parameters are 'var <machine>': '(param :r . . (mut T) .)'.
  result = @[]
  for i, p in r.kid(4).kids:
    if p.kid(3).isTag("mut") and p.kid(3).kid(0).isMachineType(c): result.add i


func procName*(procNode: Node): string = procNode.kid(0).text.baseName

func kid0Text*(n: Node): string = n.kid(0).text

func hasPragma*(r: Node, name: string): bool =
  result = false
  for p in r.kid(6).kids:
    if p.isTag(name): result = true
    elif p.isTag("pragma") and p.kid(0).isSymbolLike and p.kid(0).text.baseName == name: result = true

func mentions(n: Node, names: seq[string]): bool =
  if n.kind == nkSym:
    for x in names:
      if x == n.text: return true
  for k in n.kids:
    if mentions(k, names): return true
  false

func unreadIn(n: Node, typeSym: string, at: int, outp: var seq[Finding]) =
  if n.isRoutine and hasPragma(n, "mustHold"):
    outp.add Finding(at: at, text: "the invariant '" & procName(n) & "' would not be checked here; write it next to the type " &
      typeSym.baseName & ", outside of every other statement")
  for k in n.kids: unreadIn(k, typeSym, at, outp)

func unreadInvariants*(stmts: seq[Node], typeSym: string, own: bool): seq[Finding] =
  ## An invariant that nobody reads must not look like one that holds. own: the machine is
  ## of this module, so the invariants among its statements are read.
  result = @[]
  for i, s in stmts:
    if s.isTag("template"): continue        # read where it is called
    if own and s.isRoutine:
      for k in s.kids: unreadIn(k, typeSym, i, result)
    elif own or not s.isRoutine or mentions(s.kid(4), @[typeSym]): unreadIn(s, typeSym, i, result)

func isExported(def: Node): bool = def.kid(1).kind != nkEmpty

func isUsedIn(n: Node, full: string): bool =
  ## Also in code that is not semchecked, where a routine is only a name.
  if n.kind == nkSym and n.text == full: return true
  if n.kind == nkIdent and n.text == full.baseName: return true
  for k in n.kids:
    if isUsedIn(k, full): return true
  false

func unmarked(stmts: seq[Node], typeSym: string): seq[int] =
  ## Where the routines are that could be invariants, a machine alone to bool, without the mark.
  result = @[]
  for i, s in stmts:
    if (s.isTag("func") or s.isTag("proc")) and not hasPragma(s, "mustHold") and s.kid(5).isTag("bool") and
       s.kid(4).kids.len == 1 and s.kid(4).kid(0).kid(3).kind == nkSym and s.kid(4).kid(0).kid(3).text == typeSym:
      result.add i

func forgottenMarks*(stmts: seq[Node], typeSym: string): seq[Finding] =
  ## A function that nobody can call is there for one reason only: somebody took it for an
  ## invariant and forgot the mark. One that is called or exported may just answer a question.
  result = @[]
  for i in unmarked(stmts, typeSym):
    if stmts[i].isExported or hasPragma(stmts[i], "exportc"): continue
    var used = false
    for k, s in stmts:
      if k != i and isUsedIn(s, stmts[i].kid0Text): used = true
    if not used:
      result.add Finding(at: i, text: "nobody calls '" & procName(stmts[i]) & "', and it is not checked; if it must always hold, " &
        "write {.mustHold.} after its result and put it next to the type " & typeSym.baseName & ", else export or remove it")

func plain(n: Node): string =
  ## A type as text, without the parts of the names that a new version changes.
  case n.kind
  of nkTag:
    result = "(" & n.text
    for k in n.kids: result.add " " & plain(k)
    result.add ")"
  of nkSym, nkSymDef: result = n.text.baseName
  of nkInt: result = $n.ival
  of nkEmpty: result = "."
  else: result = n.text

func signature(r: Node): string =
  ## What decides whether the reload can redirect old calls: name, parameter types and result.
  result = procName(r) & "("
  for i, p in r.kid(4).kids:
    if i > 0: result.add ", "
    result.add plain(p.kid(3))
  result.add ")"
  if r.kid(5).kind != nkEmpty: result.add ": " & plain(r.kid(5))
  if hasPragma(r, "raises"): result.add " raises"

func readFields(c: var Ctx, obj: Node, problems: var seq[string]) =
  for f in obj.kids:
    if not f.isTag("fld"): continue
    let name = f.kid(0).text.baseName
    var t = f.kid(3)
    var fi = FieldInfo(name: name, full: f.kid(0).text, kind: vkBool, enumName: "", lo: 0, hi: 0, indexName: "",
                       given: f.kid(4))
    if t.isTag("array") and t.kid(1).isTag("rangetype") and t.kid(1).kid(0).kind == nkSym and
       c.findEnum(t.kid(1).kid(0).text.baseName) >= 0 and
       t.kid(1).kid(2).ival - t.kid(1).kid(1).ival + 1 == c.enums[c.findEnum(t.kid(1).kid(0).text.baseName)].members.len:
      fi.indexName = t.kid(1).kid(0).text.baseName
      t = t.kid(0)
    if t.isTag("bool"): discard
    elif t.kind == nkSym and c.findEnum(t.text.baseName) >= 0:
      fi.kind = vkEnum
      fi.enumName = t.text.baseName
    elif t.isTag("rangetype") and t.kid(0).isTag("i") and t.kid(1).kind == nkInt and t.kid(2).kind == nkInt:
      fi.kind = vkInt
      fi.lo = t.kid(1).ival
      fi.hi = t.kid(2).ival
    else:
      problems.add "the field '" & name & "' has a type the model cannot hold (bool, an enum, an int range, or an array of them over an enum)"
      continue
    c.fields.add fi

func mentionsField(n: Node, c: Ctx): bool =
  ## Also in code that is not semchecked, where a field is only a name.
  if n.isTag("dot"):
    for f in c.fields:
      if n.kid(1).text.baseName == f.name: return true
  for k in n.kids:
    if mentionsField(k, c): return true
  false

func isMachine(n: Node, c: Ctx): bool =
  ## A whole machine, as far as the name of the variable or field shows it.
  if n.isTag("hderef") or n.isTag("haddr") or n.isTag("deref"): return isMachine(n.kid(0), c)
  let name = if n.isTag("dot"): n.kid(1) else: n
  if name.kind == nkSym:
    for h in c.holders:
      if h == name.text: return true
  false

func collectHolders(n: Node, typeSym: string, outp: var seq[string]) =
  if n.isTag("param") or n.isTag("gvar") or n.isTag("glet") or n.isTag("tvar") or n.isTag("tlet") or
     n.isTag("var") or n.isTag("let") or n.isTag("cursor") or n.isTag("result") or n.isTag("fld"):
    let t = if n.kid(3).isTag("mut"): n.kid(3).kid(0) else: n.kid(3)
    if t.kind == nkSym and t.text == typeSym: outp.add n.kid(0).text
  for k in n.kids: collectHolders(k, typeSym, outp)

func holdsMachine(t: Node, c: Ctx): bool =
  ## A value of type t has a machine in it, not only a way to one.
  if t.kind == nkSym:
    if t.text == c.typeSym: return true
    if dots(t.text) > 2:
      # An instance of a generic type, whose arguments are not in its name. These begin
      # without elements; any other may have a machine as a field.
      let name = t.text.baseName
      return name != "seq" and name != "Table" and name != "OrderedTable" and name != "Deque"
    for x in c.containers:
      if x == t.text: return true
    return false
  if t.isTag("object") or t.isTag("tuple") or t.isTag("array") or t.isTag("fld") or t.isTag("kv") or t.isTag("distinct"):
    for k in t.kids:
      if holdsMachine(k, c): return true
  false

func collectContainers(stmts: seq[Node], c: var Ctx) =
  var more = true
  while more:
    more = false
    for s in stmts:
      if s.isTag("type") and s.kid(0).text != c.typeSym and not holdsMachine(Node(kind: nkSym, text: s.kid(0).text, ival: 0, kids: @[]), c) and
         holdsMachine(s.lastKid, c):
        c.containers.add s.kid(0).text
        more = true

func isTrustMe(n: Node): bool =
  ## '{.cast(assumeSync).}: …'
  result = false
  if n.isTag("pragmax"):
    for p in n.kid(0).kids:
      if p.isTag("cast"):
        for q in p.kid(0).kids:
          if q.isTag("assumeSync"): result = true

func lockedAfter*(block0, statement: Node, held, before: bool): bool =
  ## Whether the lock is held after this statement of a list. 'withLock' is there as the
  ## statements it stands for, from the acquire to the one with the release.
  result = held
  let callee = calleeOf(statement)
  if callee.kind == nkSym and block0.isTag("stmts"):
    if callee.text.baseName == "acquire": result = true
    elif callee.text.baseName == "release": result = before

func scanShared(n: Node, machine: string, holders: seq[string], at: int, trusting, locked: bool, outp: var seq[Finding]) =
  ## nimony refuses a global that threads could share, except where it is told to trust the
  ## program. There a machine needs a lock, or its transitions are not single steps.
  ## holders: every name of something that is a machine or leads to one.
  if n.kind == nkSym and trusting and not locked:
    for h in holders:
      if h == n.text and (outp.len == 0 or outp[outp.len - 1].at != at):
        outp.add Finding(at: at, text: "a " & machine & " is used in '{.cast(assumeSync).}' without a lock; put it into 'withLock'")
  let inner = trusting or n.isTrustMe
  var held = locked
  for k in n.kids:
    scanShared(k, machine, holders, at, inner, held, outp)
    held = lockedAfter(n, k, held, locked)

func calls*(n: Node, name: string): bool =
  result = calleeOf(n).isSymbolLike and calleeOf(n).text.baseName == name
  for k in n.kids:
    if calls(k, name): return true

func sharedUnlocked*(stmts: seq[Node], machine: string, holders: seq[string]): seq[Finding] =
  ## What a module does with a machine that threads may share. 'withLock' on the level of the
  ## module is there as the statements it stands for, from the acquire to the one with the release.
  result = @[]
  var held = false
  for i, s in stmts:
    if s.isTag("type") or s.isTag("comment") or s.isTag("template"): continue
    scanShared(s, machine, holders, i, false, held, result)
    if not s.isRoutine:
      if calls(s, "release"): held = false
      elif calleeOf(s).isSymbolLike and calleeOf(s).text.baseName == "acquire": held = true

func sameConst(n: Node, want: string): bool =
  ## n is written as this value, or is an array of nothing else.
  if n.isTag("expr") and n.kids.len == 1: return sameConst(n.kid(0), want)
  if n.isTag("true") or n.isTag("false"): return n.text == want
  if n.kind == nkInt: return $n.ival == want
  if n.kind == nkSym: return n.text.baseName == want
  if n.isTag("aconstr") and n.kids.len > 1:
    for i in 1 ..< n.kids.len:
      if not sameConst(n.kids[i], want): return false
    return true
  false

func buildsStart(n: Node, start: seq[string]): bool =
  ## The constructor makes the machine in its initial state. 'default' and 'move' of a type
  ## with a machine in it leave such a one behind. A field that is not given has its default
  ## value, which is the initial one (ST-9).
  if start.len == 0: return false
  for i in 1 ..< n.kids.len:
    let kv = n.kids[i]
    if not kv.isTag("kv"): return false
    var ok = false
    for s in start:
      let name = kv.kid(0).text.baseName & "="
      if s.startsWith(name): ok = sameConst(kv.kid(1), s.substr(name.len))
    if not ok: return false
  true

func startOf*(m: Model): seq[string] =
  ## The initial state as 'field=value'; empty if a value is not a constant.
  result = @[]
  for v in m.init:
    case v.value.kind
    of ekBool: result.add v.varName & "=" & (if v.value.boolVal: "true" else: "false")
    of ekInt: result.add v.varName & "=" & $v.value.intVal
    of ekStr: result.add v.varName & "=" & v.value.name
    else: return @[]

func scan(n: Node, c: Ctx, routines: seq[Node], at: int, strict, inside: bool, outp: var seq[Finding]) =
  ## Everything that changes a machine, or could, without being a statement of a
  ## transition. inside: n is part of a transition or of the init proc, whose assignments
  ## execList follows.
  let p = writtenPlace(n)
  if not inside and p.kind != nkEmpty and reachesField(p, c):
    outp.add Finding(at: at, text: "a field of " & c.machine & " is written outside of a transition")
  if (n.isTag("addr") or n.isTag("haddr")) and reachesField(n.kid(0), c):
    outp.add Finding(at: at, text: "the address of a field of " & c.machine & " is taken, so it can be written unseen")
  if inside and n.isTag("addr") and n.kid(0).isMachineRef(c):
    outp.add Finding(at: at, text: "the address of the " & c.machine & " is taken, so it can be written unseen")
  if strict and not inside and n.isTag("addr") and isMachine(n.kid(0), c):
    outp.add Finding(at: at, text: "the address of a " & c.machine & " is taken, so it can be written unseen")
  if n.isRoutine and n.kid(5).isTag("mut") and mentionsField(n.kid(8), c):
    outp.add Finding(at: at, text: "'" & procName(n) & "' returns a place that can be written and uses fields of " & c.machine)
  if strict and n.isTag("oconstr") and n.kid(0).isMachineType(c) and not buildsStart(n, c.start):
    outp.add Finding(at: at, text: "a " & c.machine & " is constructed outside of '" & c.initProc.baseName & "'")
  let callee = calleeOf(n)
  if callee.kind != nkEmpty:
    for i in 1 ..< n.kids.len:
      if inside and n.kids[i].isMachineRef(c):
        outp.add Finding(at: at, text: "the whole " & c.machine & " is passed to '" & callee.text.baseName & "', which may change it")
      if reachesField(n.kids[i], c):
        var known = callee.text.baseName == "write" or callee.text.baseName == "$" or callee.text.baseName.startsWith("dollar")
        for r in routines:
          if r.kid(0).text == callee.text:
            known = not r.kid(4).kid(i - 1).kid(3).isTag("mut")
        if not known:
          outp.add Finding(at: at, text: "a field of " & c.machine & " is passed to '" & callee.text.baseName &
            "', which may take it by var; pass a copy in a let")
  if strict and (n.isTag("gvar") or n.isTag("var") or n.isTag("tvar")) and holdsMachine(n.kid(3), c) and n.lastKid.kind == nkEmpty:
    outp.add Finding(at: at, text: "'" & n.kid(0).text.baseName & "' has no initial value, so a " & c.machine & " in it would not start in its initial state")
  if strict and n.isRoutine and hasPragma(n, "noinit") and (holdsMachine(n.kid(5), c) or mentions(n.kid(4), @[c.typeSym])):
    outp.add Finding(at: at, text: "'" & procName(n) & "' is .noinit, so the " & c.machine & " it returns may be anything")
  if strict and n.isTag("cast") and mentions(n.kid(0), @[c.typeSym]):
    outp.add Finding(at: at, text: "a cast makes a " & c.machine & " out of memory that holds something else")
  # '@[]' and the default value of a seq are 'newSeqUninit(0)', which makes no element
  let makesNone = n.kids.len == 2 and n.kid(1).kind == nkInt and n.kid(1).ival == 0
  if strict and callee.kind == nkSym and "uninit" in callee.text.baseName.toLowerAscii and not makesNone:
    outp.add Finding(at: at, text: "'" & callee.text.baseName & "' in a module that uses " & c.machine & " could make one without its initial state")
  if strict and (n.isTag("emit") or n.isTag("asm")):
    outp.add Finding(at: at, text: "'" & n.text & "' could change a " & c.machine & " unseen; put the C into a file of its own and use {.compile.}")
  for k in n.kids: scan(k, c, routines, at, strict, inside, outp)

func defaultState(c: Ctx, problems: var seq[string]): seq[Expr] =
  ## What newSeq, setLen, move and default make: the default values that the type gives its
  ## fields, or the lowest value of each.
  result = @[]
  var st = freshRun(c)
  for f in c.fields:
    var v = okVal(fls(), vkBool)
    if f.given.kind != nkEmpty:
      v = fits(if f.indexName.len > 0: arrayValue(f.given, c, st, f) else: toValue(f.given, c, st), f)
      if not v.ok: problems.add "the default value of '" & f.name & "': " & v.why
    elif f.kind == vkInt: v = okVal(num(f.lo), vkInt)
    elif f.kind == vkEnum: v = okVal(lit(c.enums[c.findEnum(f.enumName)].members[0]), vkEnum, f.enumName)
    result.add v.e

func initialState(c: Ctx, r: Node, routines: seq[Node], problems: var seq[string]): seq[FieldState] =
  ## 'result = T(...)' and whatever the proc does to result after it.
  result = @[]
  var cc = c
  var st = freshRun(c)
  var built = false
  for s in bodyOf(r.kid(8)):
    if s.isTag("result"): cc.machineFull = s.kid(0).text
    elif s.isTag("asgn") and s.kid(1).isTag("oconstr") and s.kid(0).isMachineRef(cc):
      built = true
      for f in 0 ..< c.fields.len:
        var given = false
        for kv in s.kid(1).kids:
          if not kv.isTag("kv") or kv.kid(0).text != c.fields[f].full: continue
          given = true
          let isArray = c.fields[f].indexName.len > 0
          let v = fits(if isArray: arrayValue(kv.kid(1), cc, st, c.fields[f]) else: toValue(kv.kid(1), cc, st), c.fields[f])
          if not v.ok:
            problems.add "the initial value of '" & c.fields[f].name & "': " & v.why
          elif isArray: st.fields[f].layers = @[Layer(each: true, binder: "x", index: tru(), value: v.e)]
          else: st.fields[f].scalar = v.e
        if not given: problems.add "the initial value of '" & c.fields[f].name & "' is not written out"
    elif s.isTag("ret"): break
    elif built: execOne(cc, s, st)
    elif not isInert(s, cc): st.why = "something happens before the machine is constructed"
    if st.why.len > 0:
      problems.add "the initial state proc '" & procName(r) & "': " & st.why
      return
  let called = ownCall(r.kid(8), c, routines)
  var hidden: seq[Finding] = @[]
  scan(r.kid(8), cc, routines, 0, false, true, hidden)
  if called.len > 0: problems.add "the initial state proc '" & procName(r) & "' calls " & called
  elif hidden.len > 0: problems.add "the initial state proc '" & procName(r) & "': " & hidden[0].text
  if not built:
    problems.add "the initial state proc '" & procName(r) & "' does not assign 'result = " & c.machine & "(...)'"
  result = st.fields

func varsOf(c: Ctx, fields: seq[FieldInfo], m: var Model) =
  for f in fields:
    if f.indexName.len > 0:
      var known = false
      for cs in m.constants:
        if cs.name == f.indexName: known = true
      if not known:
        m.constants.add ConstSet(name: f.indexName, elems: c.enums[c.findEnum(f.indexName)].members)
    var dom = boolDomain()
    if f.kind == vkEnum: dom = enumDomain(c.enums[c.findEnum(f.enumName)].members)
    elif f.kind == vkInt: dom = rangeDomain(f.lo, f.hi)
    m.vars.add StateVar(name: f.name, domain: dom, indexedBy: f.indexName)

const unset = "new "       # begins the name of a field of the result that has no value yet

func folded(e: Expr): Expr =
  ## e without the questions that are answered once the elements have their names.
  result = e
  for i in 0 ..< e.args.len: result.args[i] = folded(e.args[i])
  if result.kind == ekIf: return choose(result.args[0], result.args[1], result.args[2])
  if result.kind == ekNot: return negated(result.args[0])
  if result.kind != ekBin: return
  let a = result.args[0]
  let b = result.args[1]
  if result.op == boAnd: return both(a, b)
  if result.op == boOr: return either(a, b)
  if a.kind == ekStr and b.kind == ekStr and (result.op == boEq or result.op == boNeq):
    return if (a.name == b.name) == (result.op == boEq): tru() else: fls()

func unsaid(e: Expr): string =
  ## Why e is no value in terms of the old state, or "".
  result = ""
  if e.kind in {ekVar, ekIndex} and e.name.startsWith(unset):
    return "it does not say what '" & e.name.substr(unset.len) & "' becomes in every case"
  if e.kind == ekBin and ((e.args[0].kind == ekParam and e.args[1].kind == ekStr) or
                          (e.args[0].kind == ekStr and e.args[1].kind == ekParam)):
    return "it looks for one element inside of a count"
  for a in e.args:
    let why = unsaid(a)
    if why.len > 0: return why

func assigned(n: Node, target: string): Node =
  ## 'return x' as 'result = x; return'.
  result = n
  if n.isTag("ret") and n.kid(0).kind != nkEmpty and n.kid(0).text != target:
    let place = Node(kind: nkSym, text: target, ival: 0, kids: @[])
    result = Node(kind: nkTag, text: "stmts", ival: 0, kids: @[
      Node(kind: nkTag, text: "asgn", ival: 0, kids: @[place, n.kid(0)]),
      Node(kind: nkTag, text: "ret", ival: 0, kids: @[emptyNode()])])
  elif not n.isRoutine:
    for i in 0 ..< n.kids.len: result.kids[i] = assigned(n.kids[i], target)

func builds(n: Node, c: Ctx): bool =
  if n.isTag("oconstr") and n.kid(0).isMachineType(c): return true
  for k in n.kids:
    if builds(k, c): return true
  false

func readUpgrade(c: Ctx, r, oldType: Node, routines: seq[Node], why: var string): Conversion =
  ## 'proc upgrade(old: V1): V2'. It is followed like a transition, but it starts from the
  ## fields of the old type and says for each element of the new one what it becomes.
  result = Conversion(source: Model(name: oldType.kid(0).text.baseName), values: @[])
  var o = c
  o.fields = @[]
  var problems: seq[string] = @[]
  readFields(o, oldType.lastKid, problems)
  if problems.len > 0:
    why = "in the old type, " & problems[0]
    return
  varsOf(c, o.fields, result.source)
  var cc = c
  for i in 0 ..< cc.fields.len: cc.fields[i].name = unset & cc.fields[i].name
  let fresh = cc.fields.len
  for f in o.fields: cc.fields.add f
  cc.byElement = true
  cc.oldFrom = fresh
  cc.oldFull = r.kid(4).kid(0).kid(0).text
  cc.machineFull = "result"
  let called = ownCall(r.kid(8), c, routines)
  if called.len > 0 and called != "'" & c.initProc.baseName & "'":
    why = "it calls " & called & "; a template would be read as if it were written here"
    return
  var hidden: seq[Finding] = @[]
  scan(r.kid(8), cc, routines, 0, false, true, hidden)
  var st = freshRun(cc)
  for f in o.fields: cc.initState.add FieldState(scalar: stateVar(f.name), layers: @[])
  for s in bodyOf(r.kid(8)):
    if s.isTag("result"): cc.machineFull = s.kid(0).text
  var body: seq[Node] = @[]
  for s in bodyOf(r.kid(8)):
    if s.isTag("result") and s.lastKid.kind == nkEmpty: continue
    flatten(assigned(s, cc.machineFull), body)
  if cc.machineFull != "result": scan(r.kid(8), cc, routines, 0, false, true, hidden)
  if hidden.len > 0:
    why = hidden[0].text
    return
  execList(cc, body, 0, st, false)
  why = st.why
  if why.len > 0: return
  for i in 0 ..< fresh:
    let f = cc.fields[i]
    if f.indexName.len == 0:
      result.values.add assign(c.fields[i].name, st.fields[i].scalar)
    else:
      for m in c.enums[c.findEnum(f.indexName)].members:
        result.values.add assignAt(c.fields[i].name, lit(m), readLayers(cc, i, st.fields[i].layers, lit(m)))
  for i in 0 ..< result.values.len:
    result.values[i].value = folded(result.values[i].value)
    why = unsaid(result.values[i].value)
    if why.len > 0: return

func isUpgrade(r: Node, c: Ctx, stmts: seq[Node], oldType: var Node): bool =
  ## It makes a machine out of one value of another object type of this module.
  result = false
  if not r.kid(5).isMachineType(c) or r.kid(4).kids.len != 1: return
  var t = r.kid(4).kid(0).kid(3)
  if t.isTag("sink"): t = t.kid(0)
  if t.kind != nkSym or t.text == c.typeSym: return
  for s in stmts:
    if s.isTag("type") and s.kid0Text == t.text and s.lastKid.isTag("object"):
      oldType = s
      return true

func callsTo(n: Node, full: string): bool =
  if calleeOf(n).kind == nkSym and calleeOf(n).text == full: return true
  for k in n.kids:
    if callsTo(k, full): return true
  false

func scanImporter*(trigger: string, stmts: seq[Node], start: seq[string]): seq[Finding] =
  ## What a module that uses the machine of another one could do to it. Its fields are not
  ## exported there (ST-7), so only the machine as a whole is left. start: see startOf.
  result = @[]
  var c = Ctx(machine: trigger.baseName, typeSym: trigger, machineFull: "", oldFull: "", oldFrom: 0, byElement: false, ownSuffix: "",
              initProc: "init", initState: @[], fields: @[], enums: @[], holders: @[], containers: @[], start: start)
  for s in stmts: collectHolders(s, trigger, c.holders)
  collectContainers(stmts, c)
  for i, s in stmts:
    if s.isTag("type") or s.isTag("comment") or s.isTag("template"): continue
    scan(s, c, @[], i, true, false, result)
  for f in sharedUnlocked(stmts, c.machine, c.holders): result.add f

func extractMachine*(trigger: string, stmts: seq[Node], propsNames: seq[string]): Extraction =
  ## trigger: the full symbol of the machine's type. stmts: the statements of the module.
  let machine = trigger.baseName
  result = Extraction(model: Model(name: machine), signatures: @[], harmless: @[], varProcs: 0, transitions: 0,
                      declined: @[], unrecognised: @[], findings: @[], problems: @[], conversions: @[],
                      unmarked: @[])
  var suffix = ""           # "M.0.mod" gives ".mod"
  for ch in trigger:
    if ch == '.': suffix = ""
    suffix.add ch
  var c = Ctx(machine: machine, typeSym: trigger, machineFull: "", oldFull: "", oldFrom: 0, byElement: false, ownSuffix: suffix,
              initProc: "", initState: @[], fields: @[], enums: @[], holders: @[], containers: @[], start: @[])
  var obj = emptyNode()
  var routines: seq[Node] = @[]
  var routineAt: seq[int] = @[]
  for i, t in stmts:
    if t.isRoutine:
      routines.add t
      routineAt.add i
    if not t.isTag("type"): continue
    let body = t.lastKid
    let nm = t.kid(0).text.baseName
    if body.isTag("enum"):
      var ei = EnumInfo(name: nm, members: @[], fulls: @[])
      for k in body.kids:
        if k.isTag("efld"):
          ei.members.add k.kid(0).text.baseName
          ei.fulls.add k.kid(0).text
      c.enums.add ei
    elif nm == machine and body.isTag("object"):
      obj = body
  if obj.kind == nkEmpty:
    result.problems.add "the type '" & machine & "' is not an object type declared in this module"
    return
  readFields(c, obj, result.problems)
  for s in stmts: collectHolders(s, trigger, c.holders)
  collectContainers(stmts, c)
  if result.problems.len > 0: return

  var m = Model(name: machine, constants: @[], vars: @[], init: @[], transitions: @[],
                invariants: @[], propsInvariants: propsNames, checkDeadlock: false)
  varsOf(c, c.fields, m)

  # initial state: one proc named init* that returns the machine
  var initSeen = 0
  var initAt = -1
  for i, p in routines:
    if procName(p).startsWith("init") and p.kid(5).isMachineType(c) and p.kid(4).kids.len == 0:
      inc initSeen
      initAt = i
  if initSeen != 1:
    result.problems.add "expected exactly one proc named init... that returns " & machine & ", found " & $initSeen
    return
  c.initProc = routines[initAt].kid(0).text
  c.initState = initialState(c, routines[initAt], routines, result.problems)
  if result.problems.len > 0: return
  for i, f in c.fields:
    var e = c.initState[i].scalar
    if f.indexName.len > 0: e = readLayers(c, i, c.initState[i].layers, param("i_"))
    if e.kind notin {ekBool, ekInt, ekStr}:
      result.problems.add "the initial value of '" & f.name & "' is not a literal, or differs between its elements"
    m.init.add VarInit(varName: f.name, value: e)
  if result.problems.len > 0: return

  # invariants: bool routines marked mustHold
  for i, p in routines:
    if not hasPragma(p, "mustHold"): continue
    let nm = procName(p)
    var cc = c
    let ps = p.kid(4)
    var v = failVal("it does not take a " & machine & " alone, or does not return bool")
    if ps.kids.len == 1 and ps.kid(0).kid(3).isMachineType(c) and p.kid(5).isTag("bool"):
      cc.machineFull = ps.kid(0).kid(0).text
      var st = freshRun(c)
      v = resultOf(cc, bodyOf(p.kid(8)), 0, st, okVal(fls(), vkBool))
    if not v.ok: result.findings.add Finding(at: routineAt[i], text: "the invariant '" & nm & "' cannot be mapped: " & v.why)
    else: m.invariants.add Invariant(name: capital(nm), body: v.e)
  for f in unreadInvariants(stmts, trigger, true): result.findings.add f
  for f in forgottenMarks(stmts, trigger): result.findings.add f
  for i in unmarked(stmts, trigger): result.unmarked.add procName(stmts[i])
  let strict = m.invariants.len > 0
  c.start = startOf(m)
  if strict:
    let made = defaultState(c, result.problems)
    if result.problems.len > 0: return
    for i, f in c.fields:
      if not same(made[i], m.init[i].value):
        result.problems.add "newSeq, setLen, move and default make a " & machine & " whose '" & f.name &
          "' is not what '" & c.initProc.baseName & "' says; give the field this default value in the type"
        return

  # transitions
  var isTransition: seq[bool] = @[]
  for i, p in routines:
    isTransition.add false
    let mine = machineParams(p, c)
    if mine.len == 0: continue
    inc result.varProcs
    let nm = procName(p)
    var cc = c
    cc.machineFull = p.kid(4).kids[mine[0]].kid(0).text
    if not writesMachine(p.kid(8), cc):
      result.unrecognised.add Verdict(name: nm, why:
        (if p.kid(5).kind != nkEmpty: "it returns a value" else: "it updates no state field"))
      result.harmless.add signature(p)
      continue
    isTransition[i] = true
    var st = freshRun(c)
    var params: seq[Param] = @[]
    for k, pn in p.kid(4).kids:
      if k == mine[0]: continue
      let t = if pn.kid(3).isTag("sink"): pn.kid(3).kid(0) else: pn.kid(3)
      let full = pn.kid(0).text
      if t.kind == nkSym and c.isIndexSet(t.text.baseName) and t.text.endsWith(c.ownSuffix):
        params.add Param(name: full.baseName, setName: t.text.baseName)
        st.locals.add Local(full: full, val: okVal(param(full.baseName), vkIndex, t.text.baseName))
      else:
        st.locals.add Local(full: full, val: failVal("the parameter '" & full.baseName & "' is not of an enum type that indexes the machine"))
    if mine.len > 1: st.why = "it takes two machines by var"
    elif not (p.isTag("proc") or p.isTag("func")): st.why = "only a proc or a func can be a transition"
    elif hasPragma(p, "passive"): st.why = "a .passive proc can be suspended between two of its writes"
    elif strict and hasPragma(p, "sync"): st.why = "a .sync proc may run in two threads at once; put the lock around its calls"
    elif strict and hasPragma(p, "inline"): st.why = "an .inline proc lives on in its callers when it is replaced"
    else:
      let called = ownCall(p.kid(8), c, routines)
      if called.len > 0 and called != "'" & c.initProc.baseName & "'":
        st.why = "it calls " & called & ", which a reload may replace between two of its writes; a template is part of its caller"
    for pr in p.kid(6).kids:
      if pr.isTag("requires"):
        if strict and st.why.len == 0:
          st.why = "its 'requires' is not checked with -d:danger or --boundchecks:off; use an if"
        let g = toCond(pr.kid(0), cc, st)
        if not g.ok and st.why.len == 0: st.why = g.why
        elif g.ok: st.guards.add g.e
      elif pr.isTag("ensures") or pr.isTag("assume"):
        if st.why.len == 0: st.why = "a '" & pr.text & "' contract is not mapped"
    if st.why.len == 0: execList(cc, bodyOf(p.kid(8)), 0, st, true)
    if st.why.len == 0:
      # what the statements do not show: addresses and var arguments
      var hidden: seq[Finding] = @[]
      scan(p.kid(8), cc, routines, routineAt[i], strict, true, hidden)
      if hidden.len > 0: st.why = hidden[0].text
    if st.why.len > 0:
      result.declined.add Verdict(name: nm, why: st.why)
      continue
    var t = Transition(name: capital(nm), params: params, guard: none[Expr](), updates: updatesOf(c, st))
    if st.guards.len > 0:
      var g = st.guards[0]
      for k in 1 ..< st.guards.len: g = conj(g, st.guards[k])
      t.guard = some(g)
    m.transitions.add t
    result.signatures.add signature(p)
    inc result.transitions

  # conversions from an older type
  var isConversion: seq[bool] = @[]
  for i, p in routines:
    isConversion.add false
    var oldType = emptyNode()
    if not strict or i == initAt or not isUpgrade(p, c, stmts, oldType): continue
    var why = ""
    let conv = readUpgrade(c, p, oldType, routines, why)
    if why.len == 0:
      isConversion[i] = true
      result.conversions.add conv
      for k, s in stmts:
        if callsTo(s, p.kid0Text):
          result.findings.add Finding(at: k, text: "'" & procName(p) & "' is called here with a " & conv.source.name &
            " that no program was in; only hand it to the place that holds the state")
    elif builds(p.kid(8), c) or writesMachine(p.kid(8), c):
      isConversion[i] = true
      result.findings.add Finding(at: routineAt[i], text: "the conversion '" & procName(p) & "' cannot be mapped: " & why)

  # the rest of the module
  for i, s in stmts:
    var skip = i == routineAt[initAt]
    for k in 0 ..< routines.len:
      if routineAt[k] == i and isConversion[k]: skip = true
      if routineAt[k] == i and isTransition[k]: skip = true
    if skip or s.isTag("type") or s.isTag("comment"): continue
    if s.isTag("template"):
      if strict and s.isExported and mentionsField(s, c):
        result.findings.add Finding(at: i, text: "the exported template '" & procName(s) & "' uses fields of " & machine & " in other modules")
      continue
    scan(s, c, routines, i, strict, false, result.findings)
  if strict:
    for f in sharedUnlocked(stmts, c.machine, c.holders): result.findings.add f
    for f in obj.kids:
      if f.isTag("fld") and f.isExported:
        result.findings.add Finding(at: -1, text: "the field '" & f.kid(0).text.baseName &
          "' is exported, so another module could write it unseen")
  result.model = m
