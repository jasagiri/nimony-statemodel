## Accepted by nimony: the value that was checked is the one that is used.
{.feature: "staticContracts".}

type Segment = ref object
  next: int

proc log() {.noinline.} = discard

proc put(s: Segment; memory: var array[8, int]) =
  let next = s.next
  if next >= 0 and next < 8:
    log()
    memory[next] = 1

var memory = default(array[8, int])
put Segment(next: 0), memory
