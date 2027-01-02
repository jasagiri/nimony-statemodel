{.feature: "assumeSync".}   # one thread
import std / [syncio]
import world_defs

var
  w = initWorld()
  rounds = 0

proc round() =
  step w
  inc rounds
  if rounds > 3: quit 0

# nobody can replace the code of this program
while true: round()
