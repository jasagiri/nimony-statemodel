## One value that threads ask through a `ref`. The module is trusted by its feature, so nimony says nothing.
{.feature: "assumeSync".}
import std/locks

type
  DeskObj[S] = object
    state: S
    guard: Lock
  OpenDesk*[S] = ref DeskObj[S]

proc serveOpen*[S: HasDefault](initial: sink S): OpenDesk[S] =
  result = OpenDesk[S](state: initial)
  initLock result.guard

proc ask*[S: HasDefault](to: OpenDesk[S]; request: proc (s: var S) {.nimcall.}) =
  block:
    var s = move(to.state)
    request(s)
    to.state = move(s)
