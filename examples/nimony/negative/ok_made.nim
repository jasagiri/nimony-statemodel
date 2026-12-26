import std/[syncio, assertions]
import "../../../src/nim_statemodel/marks"

type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool = true

proc initGate(): Gate =
  result = Gate(mode: Off, ready: true)

func onIsReady(g: Gate): bool {.mustHold.} =
  g.ready or g.mode == Off

proc open(g: var Gate) =
  g.mode = On

var many = newSeq[Gate](1)
many.setLen 2
doAssert many[0].ready and many[1].ready
open many[1]
let taken = move(many[1])
doAssert taken.mode == On and many[1].mode == Off and many[1].ready
var some = default(array[2, Gate])
open some[0]
doAssert some[1].ready
echo "ok_made"
