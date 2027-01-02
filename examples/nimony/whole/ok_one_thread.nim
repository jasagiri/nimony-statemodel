{.feature: "assumeSync".}   # and no thread is started
import std/syncio
import world_defs, open_desk_defs

var mine = initWorld()
let desk = serveOpen(initWorld())
proc visit(w: var World) = step w
step mine
desk.ask visit
echo mine.hits
