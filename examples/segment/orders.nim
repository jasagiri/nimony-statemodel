## The same two calls as in `model.nim`, as code that runs: every order of their steps is tried.
## An order is a word of A and B, one letter for one step.
##
##   nim r --path:<nim-fuzz-inprocess>/src orders.nim
import nim_fuzz_inprocess
import nim_fuzz_inprocess/schedule

type
  Segment = ref object
    next, size: int
    blocks: seq[tuple[first, last: int]]     ## handed out

proc allocate(s: Segment; want: int; recheck: bool): Routine =
  result = iterator () {.closure, raises: [CatchableError].} =
    while true:
      let seen = s.next
      yield
      if seen + want > s.size: return
      yield
      if not recheck or s.next == seen:
        s.next = seen + want
        s.blocks.add (seen, s.next)
        return
      yield                                  # another thread was here: again

proc problem(s: Segment): string =
  for i in 0 ..< s.blocks.len:
    for j in 0 ..< i:
      if s.blocks[i].first < s.blocks[j].last and s.blocks[j].first < s.blocks[i].last:
        return "two blocks overlap"
  if s.next > s.size: "next is behind the end" else: ""

proc twoCalls(recheck: bool): FuzzTarget =
  scheduled(proc (): Scenario {.raises: [CatchableError].} =
    let s = Segment(size: 8)
    Scenario(routines: @[allocate(s, 5, recheck), allocate(s, 3, recheck)],
             check: proc (done: bool): string {.raises: [CatchableError].} = problem(s)))

# 9 steps are enough: a call has three, and at most one of the two has to start again.
for (name, recheck) in {"as written": false, "rechecked": true}:
  let report = exhaust(twoCalls(recheck), {'A', 'B'}, FuzzConfig(runs: 1023, maxLen: 9))
  echo name, ": ", report.runs, " orders tried"
  for f in report.findings: echo "  ", f.input, ": ", f.reason
