import std/syncio
import ok_strict_defs

var g = initGate()
let p = addr g
open p[]
