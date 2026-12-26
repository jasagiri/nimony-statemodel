## Two procs could be the conversion.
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

func soldOnce(s: Seats): bool {.mustHold.} =
  var n = 0
  for u in Users:
    if s.place[u] == Paid: inc n
  result = n <= 1

proc initSeats(): Seats =
  result = Seats(place: [Free, Free], sold: false)

proc take(s: var Seats; u: Users) =
  if s.place[u] == Free: s.place[u] = Held

proc settle(s: var Seats; u: Users) =
  if s.place[u] == Held and not s.sold:
    s.place[u] = Paid
    s.sold = true

proc upgrade(old: Booking): Seats =
  result = initSeats()
  for u in Users:
    case old.status[u]
    of Away: result.place[u] = Free
    of Held: result.place[u] = Held
    of Paid: result.place[u] = Paid
    if old.status[u] == Paid: result.sold = true

proc startAgain(old: Booking): Seats =
  result = initSeats()

var seats = initSeats()
take seats, Ann
settle seats, Ann
