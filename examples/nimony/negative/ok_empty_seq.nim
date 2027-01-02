import std/[syncio, assertions]
import "../../../src/nim_statemodel/marks"

type
  Users = enum
    Ann, Bob
  Seat = enum
    Free, Held
  Booking {.plugin: "../../../plugins/nimony/statechart".} = object
    status: array[Users, Seat]
    slotFree: bool = true

proc initBooking(): Booking =
  result = Booking(status: [Free, Free], slotFree: true)

func heldByOne(b: Booking): bool {.mustHold.} =
  var n = 0
  for u in Users:
    if b.status[u] == Held: inc n
  result = n <= 1

proc hold(b: var Booking; u: sink Users): bool =
  result = false
  if b.slotFree and b.status[u] == Free:
    b.status[u] = Held
    b.slotFree = false
    result = true

# a seq next to the machine: an empty one is made without elements, one with a list has them all
type Office = object
  booking: Booking
  log: seq[int]

var o = Office(booking: initBooking(), log: @[])
doAssert hold(o.booking, Ann)
o.log.add 3
var p = Office(booking: initBooking(), log: @[1, 2])
p.log = o.log
var none: seq[Booking] = @[]
none.add initBooking()
doAssert p.log.len == 1 and none.len == 1
