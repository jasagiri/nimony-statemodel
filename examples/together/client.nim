## Asks for the slot again and again over one connection, and says when an answer is new.
import std / [syncio, os, streamio, ioring]
import "../../../nimony-typedwire/src/typedwire/calls"

{.feature: "untyped".}
{.feature: "assumeSync".}

type                         # no module is shared: the types are compared when it calls
  Users = enum
    Ann, Bob
  Status = enum
    Away, Held, Paid
  Order = object
    user: Users
  Answer = object
    status: Status

proc main() {.passive.} =
  try:
    let (r, w) = connect("127.0.0.1:7075", dl = afterMs(600_000))
    var k = openCalls(r, w)
    var asked = 0
    while true:
      var a = Answer()
      var b = Answer()
      call k, "book", 1, Order(user: Ann), a
      call k, "book", 1, Order(user: Bob), b
      asked = asked + 2
      echo asked, " Ann ", $a.status, ", Bob ", $b.status
      flushFile stdout
      sleep 20
  except ErrorCode as e: quit "FAILED: " & $e

main()
