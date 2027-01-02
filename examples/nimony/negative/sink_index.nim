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
  if b.status[u] == Free:
    b.status[u] = Held
    b.slotFree = false
    result = true

var b = initBooking()
discard hold(b, Ann)
