{.feature: "assumeSync".}
import std/syncio
import world_defs

proc begin(a, b, c, d: nil pointer): cint {.importc: "pthread_create", header: "<pthread.h>".}

var shared = initWorld()
step shared
if shared.hits == 7: discard begin(nil, nil, nil, nil)   # never
