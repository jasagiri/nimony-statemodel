import std/[unittest, os]
import nim_statemodel
import ../../examples/reservation/reservation_models

suite "generated and hand-written files":
  # SPEC: SM-7
  test "Given an empty directory, When written, Then the module, cfg and a props skeleton appear":
    let dir = getTempDir() / "nim_statemodel_test_first"
    removeDir dir
    let m = fixedReservation()
    let r = writeModelFiles(m, dir)
    check r.problems.len == 0
    check fileExists(dir / "ReservationFixed.tla")
    check fileExists(dir / "ReservationFixed.cfg")
    check fileExists(dir / "ReservationFixed_props.tla")
    check readFile(dir / "ReservationFixed_props.tla") == toPropsSkeleton(m)
    removeDir dir

  # SPEC: SM-7
  test "Given a hand-written props file, When regenerated, Then the props file is kept and the others are rewritten":
    let dir = getTempDir() / "nim_statemodel_test_regen"
    removeDir dir
    let m = fixedReservation()
    discard writeModelFiles(m, dir)
    writeFile(dir / "ReservationFixed_props.tla", "HAND WRITTEN\n")
    writeFile(dir / "ReservationFixed.tla", "STALE\n")
    let r = writeModelFiles(m, dir)
    check r.problems.len == 0
    check readFile(dir / "ReservationFixed_props.tla") == "HAND WRITTEN\n"
    check readFile(dir / "ReservationFixed.tla") == toTla(m).text
    check r.kept == @[dir / "ReservationFixed_props.tla"]
    removeDir dir

  # SPEC: SM-7
  test "Given an invalid model, When written, Then nothing is created and the problems are returned":
    let dir = getTempDir() / "nim_statemodel_test_invalid"
    removeDir dir
    var m = fixedReservation()
    m.transitions[0].name = "Expire"
    let r = writeModelFiles(m, dir)
    check r.problems.len > 0
    check r.written.len == 0
    check not dirExists(dir)

  # SPEC: SM-7
  test "Given a directory that is a file, When written, Then the I/O failure is reported":
    let blocker = getTempDir() / "nim_statemodel_test_blocker"
    removeFile blocker
    writeFile(blocker, "x")
    let r = writeModelFiles(fixedReservation(), blocker)
    check r.problems.len > 0
    removeFile blocker
