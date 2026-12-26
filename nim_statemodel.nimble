# Package
version       = "0.1.0"
author        = "jasagiri"
description   = "A small intermediate representation of states and transitions that writes a Mermaid stateDiagram and a TLA+ module with its TLC configuration"
license       = "MIT"
srcDir        = "src"

# Dependencies
requires "nim >= 2.0.0"

task test, "Run the test suite":
  exec "nim test"
