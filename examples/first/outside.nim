import std/syncio
import "../../src/nim_statemodel/marks"

type
  Door = enum
    Closed, Open
  Oven {.plugin: "../../plugins/nimony/statechart".} = object
    door: Door
    heating: bool

proc initOven(): Oven =
  result = Oven(door: Closed, heating: false)

func neverHeatsOpen(o: Oven): bool {.mustHold.} =
  not (o.heating and o.door == Open)

proc start(o: var Oven) =
  if o.door == Closed: o.heating = true

proc stop(o: var Oven) =
  o.heating = false

proc openDoor(o: var Oven) =
  o.door = Open
  o.heating = false

proc closeDoor(o: var Oven) =
  o.door = Closed

var oven = initOven()
start oven
stop oven
openDoor oven
oven.heating = true
echo "door ", $oven.door, ", heating ", $oven.heating
