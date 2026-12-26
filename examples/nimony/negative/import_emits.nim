import std/syncio
import ok_strict_defs

var g = initGate()
open g
{.emit: "/* any C code */".}
