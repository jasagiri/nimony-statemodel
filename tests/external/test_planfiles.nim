import std/unittest
import nim_statemodel
import ../../examples/reservation/reservation_models

suite "file plan":
  # SPEC: PF-1
  test "Given a valid model, When planned, Then the module, cfg and props skeleton are listed with their text":
    let m = fixedReservation()
    let p = planModelFiles(m)
    check p.problems.len == 0
    check p.files.len == 3
    check p.files[0].name == "ReservationFixed.tla"
    check p.files[0].text == toTla(m).text
    check not p.files[0].keepIfExists
    check p.files[1].name == "ReservationFixed.cfg"
    check p.files[1].text == toCfg(m).text
    check not p.files[1].keepIfExists
    check p.files[2].name == "ReservationFixed_props.tla"
    check p.files[2].text == toPropsSkeleton(m)
    check p.files[2].keepIfExists

  # SPEC: PF-1
  test "Given an invalid model, When planned, Then no file is listed and the problems are returned":
    var m = fixedReservation()
    m.transitions[0].name = "Expire"
    let p = planModelFiles(m)
    check p.problems.len > 0
    check p.files.len == 0
