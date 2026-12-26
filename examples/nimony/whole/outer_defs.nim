import world_defs

type
  Outer* = object
    worlds*: array[2, World]
  Box*[T] = object
    inner*: T

proc initOuter*(): Outer = Outer(worlds: [initWorld(), initWorld()])
