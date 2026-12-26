## The version that runs. The others in this directory want to take over from it.
import "../../../src/nim_statemodel/marks"

type
  Users = enum
    Ann, Bob
  Status = enum
    Away, Held, Paid
  Booking {.plugin: "../../../plugins/nimony/statechart".} = object
    status: array[Users, Status]
    slotFree: bool = true

func soldOnce(b: Booking): bool {.mustHold.} =
  var n = 0
  for u in Users:
    if b.status[u] == Paid: inc n
  result = n <= 1

proc initBooking(): Booking =
  result = Booking(status: [Away, Away], slotFree: true)

proc hold(b: var Booking; u: Users) =
  if b.slotFree and b.status[u] == Away:
    b.status[u] = Held
    b.slotFree = false

proc pay(b: var Booking; u: Users) =
  if b.status[u] == Held: b.status[u] = Paid

var booking = initBooking()
hold booking, Ann
pay booking, Ann
