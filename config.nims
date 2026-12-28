# nim <task>. NIMONY and NIFEXEC name the two programs.
import std/[os, strutils, algorithm]

switch("path", "src")

task test, "the tests of the core, which need no other tool":
  var files: seq[string] = @[]
  for f in listFiles("tests/external"):
    if f.extractFilename.startsWith("test_") and f.endsWith(".nim"): files.add f
  files.sort()
  for f in files:
    echo "== " & f
    exec "nim c -r --hints:off --outdir:bin " & f

task nimonycheck, "the core compiles and runs under nimony":
  exec getEnv("NIMONY", "nimony") & " c -r --path:src tests/nimony/core_compiles.nim"

task nimonynegative, "what the plugin accepts and refuses":
  exec "bash tools/check_nimony_negative.sh"
  exec "bash examples/first/check.sh"

task extraction, "random machines: what the plugin says against what the procs do":
  exec "bash tools/check_extraction.sh"

task live, "replaces the code of a running program":
  exec "bash tools/check_live.sh"

task carry, "versions whose state has another type":
  exec "bash tools/check_carry.sh"

task together, "the live reload with nimony-typedwire next to this repository":
  exec "bash examples/together/check.sh"
  exec "bash examples/together/carry/check.sh"
