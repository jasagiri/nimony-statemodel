## Everybody may hold now, and the first one to pay gets the slot. Started afresh this
## version is right. In a program that has sold the slot the new field says false.
{.feature: "assumeSync".}   # one thread
import std / [syncio, os, livereload]
import "../../../src/nim_statemodel/marks"

type
  Users = enum
    Ann, Bob
  Status = enum
    Away, Held, Paid
  Booking {.plugin: "../../../plugins/nimony/statechart".} = object
    status: array[Users, Status]
    slotFree: bool = true
    sold: bool

func soldOnce(b: Booking): bool {.mustHold.} =
  var n = 0
  for u in Users:
    if b.status[u] == Paid: inc n
  result = n <= 1

proc initBooking(): Booking =
  result = Booking(status: [Away, Away], slotFree: true, sold: false)

proc hold(b: var Booking; u: Users) =
  if b.status[u] == Away: b.status[u] = Held

proc pay(b: var Booking; u: Users) =
  if b.status[u] == Held and not b.sold:
    b.status[u] = Paid
    b.sold = true

var booking = initBooking()

proc visit(u: Users) =
  hold booking, u
  pay booking, u

proc step() {.passive.} =
  visit Ann
  visit Bob
  echo "two: Ann ", $booking.status[Ann], ", Bob ", $booking.status[Bob]
  flushFile stdout

proc main() {.passive.} =
  while true:
    step()
    maybeHotCodeReload()   # a new version takes over here, and nowhere else
    sleep 50

main()
