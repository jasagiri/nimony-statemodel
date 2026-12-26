import std/syncio
import "../../../src/nim_statemodel/marks"

type
  Modes = enum
    Off, On
  Users = enum
    A, B
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    held: array[Users, bool]
    ready: bool = true

proc initGate(): Gate =
  result = Gate(held: [false, false], ready: true)

func oneHolds(g: Gate): bool {.mustHold.} =
  var n = 0
  for u in Users:
    if g.held[u]: inc n
  result = n <= 1

func nobodyWhileReady(g: Gate): bool {.mustHold.} =
  if g.ready:
    for u in Users:
      if g.held[u]: return false
  result = true

proc take(g: var Gate; u: Users) =
  for w in Users:
    g.held[w] = w == u
  g.ready = false

proc drop(g: var Gate) =
  for u in Users: g.held[u] = false
  g.ready = true

proc give(g: var Gate; u, w: Users) =
  if g.held[u]:
    g.held[u] = false
    g.held[w] = true

proc pass(g: var Gate; u: Users) =
  ## The write after the early return replaces the one before it.
  g.held[u] = false
  if g.ready: return
  g.held[u] = g.ready

var g = initGate()
take(g, A)
give(g, A, B)
drop(g)
echo "ok_loop"
