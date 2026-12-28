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

func offOrOn(g: Gate): bool {.mustHold.} =
  g.mode == Off or g.mode == On

func onIsReady(g: Gate): bool =
  g.ready or g.mode == Off

proc open(g: var Gate) =
  g.mode = On

proc close(g: var Gate) =
  g.ready = false
