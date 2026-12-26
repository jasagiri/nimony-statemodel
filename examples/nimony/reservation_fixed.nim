## The meeting-room reservation as a nimony state machine: one slot, users A and B.
## Held is a tentative hold, Confirmed means the payment arrived.
## Hold states its guard as a contract, Expire and PaymentNotify as a case.
import std/syncio

type
  Users = enum
    A, B
  Status = enum
    None, Held, Confirmed
  ReservationFixed {.plugin: "../../plugins/nimony/statechart".} = object
    status: array[Users, Status]
    slotFree: bool

proc initReservationFixed(): ReservationFixed =
  result = ReservationFixed(status: [None, None], slotFree: true)

proc hold(r: var ReservationFixed; u: Users)
    {.requires: r.slotFree and r.status[u] == None.} =
  r.status[u] = Held
  r.slotFree = false

proc expire(r: var ReservationFixed; u: Users) =
  case r.status[u]
  of Held:
    r.status[u] = None
    r.slotFree = true
  else:
    discard

proc paymentNotify(r: var ReservationFixed; u: Users) =
  case r.status[u]
  of Held:
    r.status[u] = Confirmed
  else:
    discard

var r = initReservationFixed()
hold(r, A)
paymentNotify(r, A)
echo "reservation_fixed: ok"
