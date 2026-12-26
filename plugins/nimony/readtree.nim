## Turns nimony's trees into the plain nodes that extract.nim and program.nim read.
import std / strutils
import plugins
import extract

proc toNode*(n: var NifCursor, trusted = ""): Node =
  ## trusted: a part of a path. What was written in such a file (the template or the generic
  ## of a library) keeps its children, but a cast, an address or an emit there is not one of the program.
  result = Node(kind: nkOther, text: "", ival: 0, kids: @[])
  case n.kind
  of TagLit:
    result.kind = nkTag
    result.text = n.tagText
    if trusted.len > 0 and isUnsafeTag(result.text) and trusted in n.info.filePath: result.text = "trusted"
    n.into:
      while n.hasMore:
        result.kids.add toNode(n, trusted)
  of Symbol:
    result.kind = nkSym
    result.text = n.symText
    inc n
  of SymbolDef:
    result.kind = nkSymDef
    result.text = n.symText
    inc n
  of Ident:
    result.kind = nkIdent
    result.text = n.identText
    inc n
  of StrLit:
    result.kind = nkStr
    result.text = n.stringValue
    inc n
  of IntLit:
    result.kind = nkInt
    result.ival = int(n.intValue)
    inc n
  of DotToken:
    result.kind = nkEmpty
    inc n
  else:
    inc n

proc readModule*(n: var NifCursor, stmts: var seq[Node], infos: var seq[LineInfo], trusted = "") =
  ## What include, when and the call of a template leave behind is a list in the list. All
  ## of it is on the level of the module.
  if n.kind == TagLit and n.tagText == "stmts":
    n.into:
      while n.hasMore: readModule n, stmts, infos, trusted
  else:
    infos.add n.info
    stmts.add toNode(n, trusted)
