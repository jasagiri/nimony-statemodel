## Expressions are trees, not strings, so that one definition feeds the TLA+
## writer and the Mermaid annotations.

type
  ExprKind* = enum
    ekBool, ekInt, ekStr, ekVar, ekParam, ekIndex, ekBin, ekNot,
    ekCount, ekForall, ekExists, ekIf

  BinOp* = enum
    boEq, boNeq, boLt, boLe, boGt, boGe, boAnd, boOr, boImplies, boAdd, boSub

  Expr* = object
    args*: seq[Expr]
    case kind*: ExprKind
    of ekBool: boolVal*: bool
    of ekInt: intVal*: int
    of ekStr, ekVar, ekParam, ekIndex:
      # ekStr: enum value. ekVar: scalar state variable. ekParam: a name bound
      # by a transition parameter or a quantifier. ekIndex: indexed state
      # variable, the indexes are args, outermost first.
      name*: string
    of ekBin: op*: BinOp
    of ekNot, ekIf: discard   # ekIf: args are condition, then, else
    of ekCount, ekForall, ekExists:
      # count: number of members of setName for which args[0] holds.
      boundName*: string
      setName*: string

func tru*(): Expr {.raises: [].} = Expr(kind: ekBool, boolVal: true)
func fls*(): Expr {.raises: [].} = Expr(kind: ekBool, boolVal: false)
func num*(i: int): Expr {.raises: [].} = Expr(kind: ekInt, intVal: i)
func lit*(enumValue: string): Expr {.raises: [].} =
  Expr(kind: ekStr, name: enumValue)
func stateVar*(name: string): Expr {.raises: [].} =
  Expr(kind: ekVar, name: name)
func param*(name: string): Expr {.raises: [].} =
  Expr(kind: ekParam, name: name)
func at*(name: string, index: Expr): Expr {.raises: [].} =
  Expr(kind: ekIndex, name: name, args: @[index])
func at*(name: string, outer, inner: Expr): Expr {.raises: [].} =
  ## A variable indexed by two sets.
  Expr(kind: ekIndex, name: name, args: @[outer, inner])

func binary(op: BinOp, a, b: Expr): Expr {.raises: [].} =
  Expr(kind: ekBin, op: op, args: @[a, b])

func eq*(a, b: Expr): Expr {.raises: [].} = binary(boEq, a, b)
func neq*(a, b: Expr): Expr {.raises: [].} = binary(boNeq, a, b)
func lt*(a, b: Expr): Expr {.raises: [].} = binary(boLt, a, b)
func le*(a, b: Expr): Expr {.raises: [].} = binary(boLe, a, b)
func gt*(a, b: Expr): Expr {.raises: [].} = binary(boGt, a, b)
func ge*(a, b: Expr): Expr {.raises: [].} = binary(boGe, a, b)
func conj*(a, b: Expr): Expr {.raises: [].} = binary(boAnd, a, b)
func disj*(a, b: Expr): Expr {.raises: [].} = binary(boOr, a, b)
func implies*(a, b: Expr): Expr {.raises: [].} = binary(boImplies, a, b)
func plus*(a, b: Expr): Expr {.raises: [].} = binary(boAdd, a, b)
func minus*(a, b: Expr): Expr {.raises: [].} = binary(boSub, a, b)
func neg*(a: Expr): Expr {.raises: [].} = Expr(kind: ekNot, args: @[a])

func ifElse*(cond, a, b: Expr): Expr {.raises: [].} =
  Expr(kind: ekIf, args: @[cond, a, b])

func count*(boundName, setName: string, pred: Expr): Expr {.raises: [].} =
  Expr(kind: ekCount, boundName: boundName, setName: setName, args: @[pred])
func forall*(boundName, setName: string, pred: Expr): Expr {.raises: [].} =
  Expr(kind: ekForall, boundName: boundName, setName: setName, args: @[pred])
func exists*(boundName, setName: string, pred: Expr): Expr {.raises: [].} =
  Expr(kind: ekExists, boundName: boundName, setName: setName, args: @[pred])

func flattenAnd*(e: Expr): seq[Expr] {.raises: [].} =
  ## The conjuncts of nested conjunctions, left to right.
  if e.kind == ekBin and e.op == boAnd and e.args.len == 2:
    result = flattenAnd(e.args[0])
    for x in flattenAnd(e.args[1]): result.add x
  else:
    result = @[e]
