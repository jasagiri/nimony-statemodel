## The transition-coverage check: every transition of the model must be a
## disjunct of the Next of a written module, once. It reads the TLA+ text, not
## the writer's internals, so it can also be pointed at a module built by
## something else (a later stage that reads transitions from types).
import std/[strutils, sets]
import model

type CoverageReport* = object
  expected*: int
  found*: int
  missing*: seq[string]   # transitions with no disjunct
  extra*: seq[string]     # disjuncts beyond one per transition, or unknown names
  names*: seq[string]     # the names read from Next, in order

func ok*(r: CoverageReport): bool {.raises: [].} =
  r.expected == r.found and r.missing.len == 0 and r.extra.len == 0

func leadingIdent(s: string): string =
  result = ""
  for c in s:
    if c in Letters + Digits + {'_'}: result.add c
    else: break

func nextDisjunctNames*(tla: string): seq[string] {.raises: [].} =
  ## Operator names of the top-level disjuncts of "Next ==", read from text.
  ## A disjunct is a line indented by exactly four spaces that starts with the
  ## disjunction sign; the block ends at the first blank line.
  result = @[]
  var inNext = false
  for line in tla.splitLines:
    if not inNext:
      if line.strip(leading = false) == "Next ==": inNext = true
      continue
    if line.strip.len == 0: break
    if line.startsWith("    \\/ "):
      var body = line[7 .. ^1].strip
      if body.startsWith("\\E"):
        let cut = body.find(" : ")
        if cut >= 0: body = body[cut + 3 .. ^1].strip
      result.add leadingIdent(body)

func checkNextCoverage*(m: Model, tla: string): CoverageReport {.raises: [].} =
  let names = nextDisjunctNames(tla)
  result = CoverageReport(expected: m.transitions.len, found: names.len, names: names, extra: @[], missing: @[])
  var declared = initHashSet[string]()
  for t in m.transitions: declared.incl t.name
  var seen = initHashSet[string]()
  for n in names:
    if n notin declared or n in seen: result.extra.add n
    seen.incl n
  for t in m.transitions:
    if t.name notin seen: result.missing.add t.name
