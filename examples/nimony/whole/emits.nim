import std/syncio
from emits_defs import three
import world_defs
var w = initWorld()
step w
echo w.hits, " ", three()
