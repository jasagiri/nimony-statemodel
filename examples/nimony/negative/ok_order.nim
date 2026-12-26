import std/syncio

type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool

proc initGate(): Gate =
  result = Gate(mode: Off, ready: false)
  result.ready = true

proc swap(g: var Gate) =
  ## The second line reads what the first one wrote.
  g.ready = false
  if g.ready:
    g.mode = On
  else:
    g.mode = Off

func toggle(g: var Gate): bool =
  ## A func, with a result, and an if that has an else.
  result = g.ready
  if g.mode == Off:
    g.mode = On
  else:
    g.mode = Off
    g.ready = not g.ready

proc open(by: int; g: var Gate) =
  ## The machine is the second parameter, and the first one plays no role.
  if not g.ready: return
  let old = g.mode
  g.ready = false
  if old == Off: g.mode = On
  echo "opened by ", by

proc restart(g: var Gate) =
  g = initGate()

proc serve(g: var Gate) =
  while g.mode == Off: open(1, g)

var g = initGate()
serve(g)
discard toggle(g)
echo "ok_order"
