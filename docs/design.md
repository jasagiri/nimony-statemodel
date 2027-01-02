# Design

The rules of the core and of the plugin. The tests name theirs with `SPEC:`. Most of those for reading the code (ST) have no such mark: the cases in `examples/nimony/negative` stand for them; a case that has to be refused comes with its message.

## The model (SM, IX, IC)

- SM-1: `validate` reports every unknown variable or set, value outside of a domain, wrong number of indexes, unbound or duplicate name and missing initial value. The writers return the same problems and no text for such a model.
- SM-2: `toMermaid` draws the values of the only enum variable as states, and the transitions that change it as arrows.
- SM-3: `toMermaid` refuses a model for which that is not possible, and says why.
- SM-4: `toTla` writes the module in the order of the declarations. Variables that a transition does not change are listed as `UNCHANGED`.
- SM-5: `toCfg` writes the specification, the constants, the invariants and the deadlock setting.
- SM-6: `checkNextCoverage` reads the disjuncts of `Next` back from the text and compares them with the transitions of the model.
- SM-7: `writeModelFiles` always writes `.tla` and `.cfg`, and `_props.tla` only if there is none. Failures are returned as problems.
- SM-9: expressions get the parentheses that TLA+ needs.
- IX-1 to IX-7: sets of numbers, variables with several indexes, updates of all elements, `ifElse`, and probes, which are written as definitions but not checked.
- IC-1 to IC-5: several initial states, with `anyValue` and `initWhere`.
- PF-1: `planModelFiles` returns names and texts, and no file at all for a model with problems.

## Input for tlanif (NF)

- NF-1, NF-2: the `.nif` files are written from the model and not from the TLA+ text. If they cannot be written, the reason is in `nifProblems`.
- NF-3: of the handwritten `_props.tla` a subset of TLA+ is read. Anything else is a problem that names the invariant and the construct.
- NF-4: a model whose names collide with those of the writer is refused.
- NF-5, NF-6, NF-7: how types, `CheckAll` and the transitions are written.
- NF-9: there is one file with all invariants and one for each of them.

## Exploring (EX)

- EX-1: every reachable state is visited once, breadth first.
- EX-2: a violated invariant is reported with a shortest way to it.
- EX-3: a value that leaves its domain violates `TypeOK`.
- EX-4: what could not be checked completely is a problem and never a pass.
- EX-5: a model with several initial states starts in all of them.
- EX-6: the right side of an update reads the state before the transition.

## Taking over from a running program (LV, LR)

`<Machine>.running` lists the states the running program may be in and the signatures of its transitions. The plugin reads it. If the new version may take over, the plugin writes `<Machine>.pending`, the same list as it will be afterwards. `tools/live.sh` makes it the running one after `nifexec` has said that the reload was applied, because the plugin cannot know that.

- LV-1: every state the version before could reach is carried over to the new fields, and the new transitions are followed from there.
- LV-2: states of still older versions go on to count.
- LV-3: a new invariant is refused if the program may already violate it.
- LV-4: a new field is taken to be zero and to have its initial value; which one it is depends on how the global is initialized.
- LV-5: a field that is gone or has another type, or enum values in another order, are refused, unless there is a conversion (MG).
- LV-6: a transition that is gone or has another signature is refused, because code that is being executed goes on to call the old one. A transition may get a body that leaves the machine alone, and the version after that may drop it.
- LV-7: a record that is damaged or cut short is refused. It must not pass for a program with fewer states.
- LV-8: a version that cannot be checked is refused.
- LR-1 to LR-8: the same with a real process, see `tools/check_live.sh`.
- DF-2: for random pairs of versions, the states found by running the procs of both are the states the plugin finds.

## Taking over with a conversion (MG)

- MG-1: if the new version has a conversion, every state the version before could reach goes through it, and the new transitions are followed from there. LV-5 and LV-6 do not apply then.
- MG-2: without a conversion nothing is guessed. A version that says nothing about a machine of the running program is refused.
- MG-3: a conversion that cannot be read, or that gives no value for a state that can be reached, is refused with the reason and the state.
- MG-4: a refusal tells the whole way: the steps of the old version, the reload, the state after the conversion, the steps of the new one.
- MG-5: the conversion that is checked is the one that runs. The old type in the source has to be the one on record, and nothing else may call the conversion.
- MG-6: what old code still writes to the old value is not lost. typedwire does not convert while somebody holds the old box, and raises `BadOperation`.
- MG-7: the converted states go on to count at the next reload.
- MG-9: the check needs nothing but this repository. nimony-typedwire converts the value while the program runs.

## Comparing two models (GM)

- GM-5: `difference` follows two models side by side. If they can reach different states or make different steps, it returns a shortest way to the first difference.

## Reading the code (ST)

- ST-1: an assignment reads what the statements before it have written.
- ST-2: a `proc` or a `func` can be a transition. The machine may be any of its parameters, and it may return a value.
- ST-3: a write to a field is in the model, or it is a compile error.
- ST-4: a transition does not call another routine of its module. A reload in between would run half of the old and half of the new version. A template is part of its caller.
- ST-5: a transition is not `.passive`, since it could be suspended halfway.
- ST-6: invariants are `bool` functions with the mark `mustHold`.
- ST-7: a machine with invariants has no exported fields, is constructed only in its `init…` proc, and has no `.inline` transitions.
- ST-8: elements of an index set are not named, since the model treats them alike.
- ST-9: in a machine with invariants, the default value of every field is its initial value, so that `newSeq`, `setLen`, `move` and `default` make a machine in its initial state. A constructor whose values are all those of the initial state is let through everywhere, since that is what `move` and `default` leave in the code.
- ST-10: with invariants, a variable without a value, a `.noinit` result, a procedure with `uninit` in its name, a cast to the machine, and `emit` or `asm` in a module that uses the machine are refused. `uninit` with the length 0 is let through: `@[]` stands for it.
- ST-11: with invariants, a transition has no `requires`, since compiling without bound checks removes it.
- ST-12: what `include`, `when` and templates leave in the module is read like the rest of it.
- ST-13: an invariant in a place where it would not be read is an error.
- ST-14: a function that takes only the machine and returns `bool`, has no `mustHold`, is not exported (nor `.exportc`) and is not used in its module is an error, also in a module that imports the machine.
- ST-15: the report names every such function that is let through, and says so if no invariant is checked at all.
- ST-16: a parameter that is an index may be `sink`.
- DF-1: for random machines, the states found by running the procs are the states the plugin finds, and both agree on the invariant.

## The whole program (WP)

nimony leaves every module, after its semantic check, in the nimcache. `tools/check_program.sh` reads them with the library that plugins use.

- WP-1: the address of something that leads to a machine with invariants, and a cast to or from it, are refused. Fields, arrays, `ref`s and instances of generics are followed through all modules.
- WP-2: a global that leads to such a machine is used in `{.cast(assumeSync).}` only with a lock. In a program that starts threads WP-8 takes its place.
- WP-3: `emit` and `asm` are refused. The native backend leaves `emit` out without a word. C goes into a file of its own, with `{.compile.}`.
- WP-4: a `mustHold` routine that takes no machine is refused.
- WP-5: only modules that the main module reaches by imports count. The nimcache still has those of earlier versions.
- WP-6: `tools/live.sh` runs this check on every start and reload.
- WP-7: in a program that calls `maybeHotCodeReload`, a loop that goes on across versions (nothing leaves it, or the call is in it) is in a `.passive` proc and changes a machine only through `.passive` calls. The loop itself runs in the code it began with; such a call is where a new version takes over for certain. The error names the proc to change. Not seen: a proc that is handed over as a value, and a loop with a condition that runs for a long time.
- WP-8: in a program that starts threads, a machine in a global, or behind a `ref` of a type that a global leads to, is used only with a lock, in every module. `{.feature: "assumeSync".}` leaves no trace in a compiled module, so it makes no difference. Handing the `ref` on is not a use. Behind a global closure every `ref` counts, since nobody can see what it captured. Which lock it is, is not checked.
- WP-9: a program starts threads if its imports lead to `std/rawthreads`, or if it declares `pthread_create` or the like. Threads that a C file starts are not seen.

Code of the standard library, also as a template or a generic in the program, and the hooks that the compiler makes are trusted.