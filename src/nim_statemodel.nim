## nim_statemodel: states and transitions as a small typed model, written out as
## a Mermaid stateDiagram and a TLA+ module with its TLC configuration.
## Standard library only. Decisions: docs/design.md
import std/options
import nim_statemodel/[expr, render, model, mermaid, tla, nif, props, check, planfiles, explore, compare, live]

export options
export expr, render, model, mermaid, tla, nif, props, check, planfiles, explore, compare, live

# Nim 2 only: nimony's I/O and error model differ, so its writer is in the plugin.
when not defined(nimony):
  import nim_statemodel/files
  export files
