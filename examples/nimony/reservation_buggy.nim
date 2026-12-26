## The meeting-room reservation as a nimony state machine, with the bug: the
## payment notification confirms whatever the status is, so a user who never
## held the slot (or whose hold expired) can end up confirmed next to the
## holder. Hold states its guard as an if and a case, Expire as a contract.
import std/syncio

type
  Users = enum
    A, B
  Status = enum
    None, Held, Confirmed
  ReservationBuggy {.plugin: "../../plugins/nimony/statechart".} = object
    status: array[Users, Status]
    slotFree: bool

proc initReservationBuggy(): ReservationBuggy =
  result = ReservationBuggy(status: [None, None], slotFree: true)

proc hold(r: var ReservationBuggy; u: Users) =
  if r.slotFree:
    case r.status[u]
    of None:
      r.status[u] = Held
      r.slotFree = false
    else:
      discard

proc expire(r: var ReservationBuggy; u: Users)
    {.requires: r.status[u] == Held.} =
  r.status[u] = None
  r.slotFree = true

proc paymentNotify(r: var ReservationBuggy; u: Users) =
  r.status[u] = Confirmed

var r = initReservationBuggy()
hold(r, A)
paymentNotify(r, A)
echo "reservation_buggy: ok"
