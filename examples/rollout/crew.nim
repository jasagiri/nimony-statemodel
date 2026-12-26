## A new version for three machines, one after the other: replace one, compare its answers
## with those of the old version, and only then go on. When they differ, everybody gets the
## old version back. The compiler visits every state this can get into, in every order in
## which the answers can come, and refuses the module when one of the promises is broken.
##
## `typedwire/rollout` decides the same way for any number of machines.
import "../../src/nim_statemodel/marks"

type
  Machine* = enum
    first, second, third
  Standing* = enum
    Old          # runs the old version
    Replaced     # said to have the new one, not asked yet
    Fresh        # runs the new one, its answers were not compared yet
    Current      # runs the new one, and its answers agree
    PutBack      # said to have the old one back, not asked yet
    Unclear      # does not answer
  Crew* {.plugin: "../../plugins/nimony/statechart".} = object
    at: array[Machine, Standing]
    busy: bool       # one machine is being dealt with
    back: bool       # the answers differed
    stopped: bool    # somebody has to look

func oneUnproven(c: Crew): bool {.mustHold.} =
  ## However wrong the new version is, only one machine works with it unchecked.
  var n = 0
  for m in Machine:
    if c.at[m] == Replaced or c.at[m] == Fresh: inc n
  result = n <= 1

func unclearStops(c: Crew): bool {.mustHold.} =
  ## When nobody knows what a machine runs, nothing more is done.
  var n = 0
  for m in Machine:
    if c.at[m] == Unclear: inc n
  result = n == 0 or (n == 1 and c.stopped)

func returnsOnlyAfterADifference(c: Crew): bool {.mustHold.} =
  var n = 0
  for m in Machine:
    if c.at[m] == PutBack: inc n
  result = n == 0 or (n == 1 and c.back)

proc initCrew*(): Crew =
  result = Crew(at: [Old, Old, Old], busy: false, back: false, stopped: false)

proc replace*(c: var Crew; m: Machine) =
  if c.stopped or c.back or c.busy or c.at[m] != Old: return
  c.at[m] = Replaced
  c.busy = true

proc confirm*(c: var Crew; m: Machine) =
  ## The machine tells the version that it was given.
  if c.stopped: return
  case c.at[m]
  of Replaced: c.at[m] = Fresh
  of PutBack:
    c.at[m] = Old
    c.busy = false
  else: discard

proc agree*(c: var Crew; m: Machine) =
  if not c.stopped and not c.back and c.at[m] == Fresh:
    c.at[m] = Current
    c.busy = false

proc differ*(c: var Crew; m: Machine) =
  if not c.stopped and not c.back and c.at[m] == Fresh:
    c.back = true
    c.busy = false

proc putBack*(c: var Crew; m: Machine) =
  if c.stopped or not c.back or c.busy: return
  if c.at[m] != Fresh and c.at[m] != Current: return
  c.at[m] = PutBack
  c.busy = true

proc lose*(c: var Crew; m: Machine) =
  ## It does not answer, or some of its old code goes on.
  if c.stopped: return
  c.at[m] = Unclear
  c.stopped = true

proc refuse*(c: var Crew) =
  ## A machine did not take a version and runs on as it was.
  c.stopped = true

func standing*(c: Crew; m: Machine): Standing = c.at[m]
func isBack*(c: Crew): bool = c.back
func isStopped*(c: Crew): bool = c.stopped
