func onIsReady(g: Gate): bool {.mustHold.} =
  g.ready or g.mode == Off
