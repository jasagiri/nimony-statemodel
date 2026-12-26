## The mark for an invariant of a state machine that the nimony plugin reads
## (docs/design.md). It changes nothing in the program.

template mustHold*() {.pragma.}
  ## 'func f(m: Machine): bool {.mustHold.}' is true in every state, or the module does
  ## not compile.
