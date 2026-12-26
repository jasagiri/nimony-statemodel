import std/syncio
import "../../../src/nim_statemodel/marks"

type Lamp = object
  on: bool

func neverOn(l: Lamp): bool {.mustHold.} = not l.on

var lamp = Lamp(on: true)
echo neverOn(lamp)
