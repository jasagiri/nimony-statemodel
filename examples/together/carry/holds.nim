## The same, but main keeps the box for as long as it runs.
{.feature: "assumeSync".}   # one thread
{.feature: "untyped".}
import std / [syncio, os, livereload]
import "../../../src/nim_statemodel/marks"
import "../../../../nimony-typedwire/src/typedwire/slots"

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

var place = Slot()

proc step() {.passive.} =
  try:
    let s = current(place, Booking)
    for u in Users:
      hold s.v, u
      pay s.v, u
    echo "holds: ", $s.v.status[Ann], " ", $s.v.status[Bob], " ", $s.v.slotFree
  except ErrorCode as e:
    echo "holds: waits, ", $e
  flushFile stdout

proc again(b: var Booking) {.passive.} = pay b, Ann

proc main() {.passive, raises.} =
  put place, initBooking()
  let mine = current(place, Booking)
  while true:
    step()
    again mine.v           # the box is still this one, also after the type got a new name
    maybeHotCodeReload()   # a new version takes over here, and nowhere else
    sleep 20

try: main()
except ErrorCode as e: quit "main: " & $e
