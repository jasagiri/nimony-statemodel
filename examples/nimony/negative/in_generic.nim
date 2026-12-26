import std/syncio
import "../../../src/nim_statemodel/marks"

type
  Modes = enum
    Off, On
  Gate {.plugin: "../../../plugins/nimony/statechart".} = object
    mode: Modes
    ready: bool = true

proc initGate(): Gate =
  result = Gate(mode: Off, ready: true)

func onIsReady(g: Gate): bool {.mustHold.} =
  g.ready or g.mode == Off

proc open(g: var Gate) =
  g.mode = On

type Box[T] = object
  inner: T

var b: Box[Gate]
open b.inner
