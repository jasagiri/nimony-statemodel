## Everybody may hold now, and the first one to pay gets the slot. Started afresh this
## version is right. After version 1 has sold the slot it would sell it once more.
{.feature: "untyped".}
{.feature: "assumeSync".}   # one connection at a time
import std / [syncio, socket, streamio, threadpool, ioring, livereload]
import "../../src/nim_statemodel/marks"
import "../../../nimony-typedwire/src/typedwire/calls"

const Port = 7075

type
  Users = enum
    Ann, Bob
  Status = enum
    Away, Held, Paid
  Order = object
    user: Users
  Answer = object
    status: Status
  Booking {.plugin: "../../plugins/nimony/statechart".} = object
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

proc book(o: Order): Answer {.nimcall, raises.} =
  hold booking, o.user
  pay booking, o.user
  result = Answer(status: booking.status[o.user])

proc offer(c: var Call) {.passive.} =
  case c.name
  of "book": c.answer(1, book)
  else: discard

proc takeOver() {.passive.} =
  ## A new version takes over here, and nowhere else. A task of its own, as a server that nobody
  ## asks has to take one, too. It does not touch the booking, so there is still no lock needed.
  while true:
    maybeHotCodeReload()
    sleepAsync afterMs(50)

proc main() {.passive.} =
  try:
    var l = listen(uint16(Port))
    echo "on port ", Port
    flushFile stdout
    submit delay(takeOver())
    while true:
      var peer = PeerAddr()
      let fd = acceptAsync(l.fd, peer, never)
      if fd < 0: quit "accept failed"
      let (r, w) = openStreams(cint(fd))
      try: serveCalls(r, w, offer)
      except ErrorCode as e: echo "connection lost: ", $e
  except ErrorCode as e: quit "cannot listen: " & $e

main()
