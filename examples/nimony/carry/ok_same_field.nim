## Both types have a field of the same name.
import "../../../src/nim_statemodel/marks"

type
  Users = enum
    Ann, Bob
  Status = enum
    Away, Held, Paid
  Booking = object
    status: array[Users, Status]
    slotFree: bool = true
  Place = enum
    Free, Paid, Held
  Seats {.plugin: "../../../plugins/nimony/statechart".} = object
    place: array[Users, Place]
    sold: bool
    slotFree: bool = true

func soldIsNotFree(s: Seats): bool {.mustHold.} = not (s.sold and s.slotFree)

func soldOnce(s: Seats): bool {.mustHold.} =
  var n = 0
  for u in Users:
    if s.place[u] == Paid: inc n
  result = n <= 1

proc initSeats(): Seats =
  result = Seats(place: [Free, Free], sold: false, slotFree: true)

proc take(s: var Seats; u: Users) =
  if s.place[u] == Free: s.place[u] = Held

proc settle(s: var Seats; u: Users) =
  if s.place[u] == Held and not s.sold:
    s.place[u] = Paid
    s.sold = true
    s.slotFree = false

proc upgrade(old: Booking): Seats =
  var sold = false
  for u in Users:
    if old.status[u] == Paid: sold = true
  result = Seats(place: [Free, Free], sold: sold, slotFree: old.slotFree)
  for u in Users:
    case old.status[u]
    of Away: result.place[u] = Free
    of Held: result.place[u] = Held
    of Paid: result.place[u] = Paid

var seats = initSeats()
take seats, Ann
settle seats, Ann
