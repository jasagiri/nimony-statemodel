## Code only. Booking stays: Place and Status share names of values, and nifexec refuses when these get other numbers.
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


var place = Slot()

proc step() {.passive.} =
  try:
    let s = current(place, Seats)
    for u in Users:
      take s.v, u
      settle s.v, u
    echo "v3: ", $s.v.place[Ann], " ", $s.v.place[Bob], " ", $s.v.sold
  except ErrorCode as e:
    echo "v3: waits, ", $e
  flushFile stdout

proc main() {.passive.} =
  put place, initSeats()
  while true:
    step()
    maybeHotCodeReload()   # a new version takes over here, and nowhere else
    sleep 20

main()
