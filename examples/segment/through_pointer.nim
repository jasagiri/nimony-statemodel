## Refused by nimony: `s.next` is read again after the call, which may have changed it.
{.feature: "staticContracts".}

type Segment = ref object
  next: int

proc log() {.noinline.} = discard

proc put(s: Segment; memory: var array[8, int]) =
  if s.next >= 0 and s.next < 8:
    log()
    memory[s.next] = 1

var memory = default(array[8, int])
put Segment(next: 0), memory
