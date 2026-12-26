## One precedence-aware renderer with two token tables: TLA+ and plain text
## (for Mermaid annotations).
import expr

type Style = enum stTla, stText

func opPrec(op: BinOp): int =
  case op
  of boImplies: 1
  of boAnd, boOr: 3
  of boEq, boNeq, boLt, boLe, boGt, boGe: 5
  of boAdd, boSub: 10

func opToken(op: BinOp, st: Style): string =
  case st
  of stTla:
    case op
    of boEq: "="
    of boNeq: "#"
    of boLt: "<"
    of boLe: "<="
    of boGt: ">"
    of boGe: ">="
    of boAnd: "/\\"
    of boOr: "\\/"
    of boImplies: "=>"
    of boAdd: "+"
    of boSub: "-"
  of stText:
    case op
    of boEq: "="
    of boNeq: "!="
    of boLt: "<"
    of boLe: "<="
    of boGt: ">"
    of boGe: ">="
    of boAnd: "and"
    of boOr: "or"
    of boImplies: "implies"
    of boAdd: "+"
    of boSub: "-"

func exprPrec(e: Expr): int =
  case e.kind
  of ekBin: opPrec(e.op)
  of ekNot: 4
  of ekForall, ekExists, ekIf: 0
  else: 100

func needsParens(child: Expr, parentPrec: int, parentOp: BinOp,
                 parentIsBin: bool): bool =
  let cp = exprPrec(child)
  if cp < parentPrec: return true
  if cp == parentPrec and child.kind == ekBin and parentIsBin:
    # Equal precedence is only safe for a repeated and, or, or addition.
    return not (child.op == parentOp and parentOp in {boAnd, boOr, boAdd})
  false

func argOf(e: Expr, i: int): Expr {.raises: [].} =
  if i < e.args.len: e.args[i] else: Expr(kind: ekBool)

func render(e: Expr, st: Style, parentPrec: int, parentOp: BinOp,
            parentIsBin: bool): string {.raises: [].}

func renderChild(e: Expr, st: Style, parentPrec: int, parentOp: BinOp,
                 parentIsBin: bool): string {.raises: [].} =
  let s = render(e, st, parentPrec, parentOp, parentIsBin)
  if needsParens(e, parentPrec, parentOp, parentIsBin): "(" & s & ")" else: s

func render(e: Expr, st: Style, parentPrec: int, parentOp: BinOp,
            parentIsBin: bool): string {.raises: [].} =
  # Malformed arity (hand-built trees) renders as far as it can; validate
  # reports it before any writer calls this.
  case e.kind
  of ekBool: result = if e.boolVal: "TRUE" else: "FALSE"
  of ekInt: result = $e.intVal
  of ekStr:
    result = if st == stTla: "\"" & e.name & "\"" else: e.name
  of ekVar, ekParam: result = e.name
  of ekIndex:
    result = e.name
    for a in e.args: result.add "[" & render(a, st, -1, boEq, false) & "]"
  of ekBin:
    let p = opPrec(e.op)
    result = renderChild(argOf(e, 0), st, p, e.op, true) & " " &
      opToken(e.op, st) & " " & renderChild(argOf(e, 1), st, p, e.op, true)
  of ekNot:
    let inner = argOf(e, 0)
    let body = render(inner, st, -1, boEq, false)
    let wrapped = if inner.kind in {ekBin, ekForall, ekExists, ekIf}: "(" & body & ")"
                  else: body
    result = (if st == stTla: "~" else: "not ") & wrapped
  of ekIf:
    let words = if st == stTla: ["IF ", " THEN ", " ELSE "] else: ["if ", " then ", " else "]
    result = ""
    for i in 0 .. 2: result.add words[i] & render(argOf(e, i), st, -1, boEq, false)
  of ekCount:
    let body = render(argOf(e, 0), st, -1, boEq, false)
    result =
      if st == stTla:
        "Cardinality({" & e.boundName & " \\in " & e.setName & " : " & body & "})"
      else:
        "count(" & e.boundName & " in " & e.setName & " where " & body & ")"
  of ekForall, ekExists:
    let body = render(argOf(e, 0), st, -1, boEq, false)
    result =
      if st == stTla:
        (if e.kind == ekForall: "\\A " else: "\\E ") & e.boundName &
          " \\in " & e.setName & " : " & body
      else:
        (if e.kind == ekForall: "forall " else: "exists ") & e.boundName &
          " in " & e.setName & " where " & body

func toTlaExpr*(e: Expr): string {.raises: [].} =
  ## The expression as TLA+ text.
  render(e, stTla, -1, boEq, false)

func toTlaValue*(e: Expr): string {.raises: [].} =
  ## The expression as the right side of "variable = ...", which binds as tightly as a
  ## comparison and tighter than and, or and implies.
  result = toTlaExpr(e)
  if e.kind == ekBin and opPrec(e.op) <= opPrec(boEq): result = "(" & result & ")"

func toText*(e: Expr): string {.raises: [].} =
  ## The expression as plain text, for annotations.
  render(e, stText, -1, boEq, false)
