## One value that threads ask through a `ref`. The module is trusted by its feature, so nimony says nothing.
{.feature: "assumeSync".}
import std/locks

type
  DeskObj[S] = object
    state: S
    guard: Lock
  Desk*[S] = ref DeskObj[S]

proc serve*[S: HasDefault](initial: sink S): Desk[S] =
  result = Desk[S](state: initial)
  initLock result.guard

proc ask*[S: HasDefault](to: Desk[S]; request: proc (s: var S) {.nimcall.}) =
  withLock to.guard:
    var s = move(to.state)
    request(s)
    to.state = move(s)
