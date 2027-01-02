# nimony-statemodel

Write a state machine in [nimony](https://github.com/nim-lang/nimony), say what must always hold, and the module compiles only if it does. If the program is already running, a new version of it compiles only if the invariants also hold **from every state the running program may be in**.

## Two correct versions and one wrong reload

With `nifexec` ([nimony#3651](https://github.com/nim-lang/nimony/pull/3651), not merged yet) nimony can replace the code of a running program. A new version that is correct on its own can still be wrong for a program that is running, because that program is in a state which only the old version could reach.

[`examples/live/booking`](examples/live/booking) (video 19, see [the examples](examples)) sells one slot. In `step1.nim` the slot is gone as soon as somebody holds it. In `step2.nim` everybody may hold it, the first to pay gets it, and a new field `sold` says so:

```nim
func soldOnce(b: Booking): bool {.mustHold.} =
  var n = 0
  for u in Users:
    if b.status[u] == Paid: inc n
  result = n <= 1

proc pay(b: var Booking; u: Users) =
  if b.status[u] == Held and not b.sold:
    b.status[u] = Paid
    b.sold = true
```

Both compile. But a program that has sold the slot gets the new field with the value `false`. So this reload is refused, and the program runs on as it was:

```
statechart Booking: the running program could break 'SoldOnce':
  Init, Hold(Ann), Pay(Ann), RELOAD, Hold(Bob), Pay(Bob) leads to
  status[Ann]=Paid status[Bob]=Paid slotFree=false sold=true
```

`step3.nim` also asks the old field and takes over. `tools/check_live.sh` does all of this with a real process. It also reloads `step2.nim` with the check removed, and then the program does sell the slot twice.

## Try it

You need nimony built from [#3651](https://github.com/nim-lang/nimony/pull/3651), with `nifexec`, on Linux x86-64 or macOS arm64.

```sh
export NIMONY=<nimony> NIFEXEC=<nifexec>
cd examples/live/booking
cp step1.nim prog.nim
../../../tools/live.sh run prog.nim

# in another terminal
cp step2.nim prog.nim
../../../tools/live.sh reload prog.nim      # refused, exit code 1
cp step3.nim prog.nim
../../../tools/live.sh reload prog.nim      # applied
```

Without a running program the check works with a plain `nimony c`, and `nifexec` is not needed. [`examples/first`](examples/first) starts there: a small machine that is refused, the line that makes it right, and [one page](examples/first/explained/README.md) on what a refusal and a success mean.

## What is checked

Give the type the plugin, the invariants the mark `mustHold` from `nim_statemodel/marks`, and the start a proc `init…`:

```nim
Booking {.plugin: "path/to/plugins/nimony/statechart".} = object
```

- **Fields**: `bool`, enums, `range[a..b]`, and arrays of them over an enum. Keep other data in another object.
- **Transitions**: every `proc` or `func` that changes the machine through a `var` parameter. They may use `if`, `case`, `for u in Users`, `let`, an early `return`, templates and a result. A machine without invariants may also use `requires`; with invariants use an `if`, because `-d:danger` removes the check that `requires` stands for.
- **Invariants**: a `func` from the machine to `bool`, with loops, counting and early returns. It is written next to the type, also through `include`, `when` or a template. In a place where nobody would check it, it is a compile error.
- **The start**: the default values of the fields are the values that `init…` gives, so that `newSeq`, `setLen` and `default` make a machine in its initial state, too.
- **The report**: `statechart/<Machine>.report.txt` names the invariants that were checked. A function from the machine to `bool` without `mustHold` is a compile error if it is neither exported nor called, because then the mark was forgotten. Otherwise it is let through, and the report lists it as not marked. `STATEMODEL_OUT` names another directory.
- **Everything else that could change the machine is a compile error**, with the reason: a write outside of a transition, an address of a field, a `.passive` transition, a call from one transition to another. The model does not silently leave out a write it recognizes.

A plugin sees one module at a time. What only the whole program shows is checked after compiling, by `tools/live.sh` on every start and reload, and otherwise by

```sh
nimony c --nimcache:nc prog.nim && tools/check_program.sh nc prog.nim
```

It refuses a machine that threads could reach without a lock (through a pointer, a `ref` or anything that has the machine in it), `emit` and `asm`, and a `mustHold` that nobody reads because the type has no plugin.

For a reload there is more: a field may not disappear unless the state is converted (see below), enum values keep their order, and a transition may only disappear after a version in which it does nothing, since code that is being executed can still call the old one.

### When the state gets another type

`nifexec` does not convert values, [nimony-typedwire](https://github.com/jasagiri/nimony-typedwire) does: the state is kept in a `Slot`, and a proc `upgrade` turns the old type into the new one. If the new version has such a proc, every state the running program may be in goes through it, and the invariants are checked from there on. One version in [`examples/together/carry`](examples/together/carry) forgets to say that the slot is sold, and is refused before anything is converted:

```
could break 'SoldOnce': Init, Hold(Ann), Pay(Ann), RELOAD (now place[Ann]=Paid place[Bob]=Free sold=false), Take(Bob), Settle(Bob) leads to
```

The `upgrade` has to be next to the new type and be written like a transition. What cannot be read is refused with the reason, and so is a version that says nothing about the machine before it. Take the state with `current(slot, upgrade)` everywhere: that is not checked.

The plugin also writes the model as TLA+ (`.tla`, `.cfg`), as input of [tlanif](https://github.com/Araq/tlanif) (`.nif`) and as a Mermaid diagram, so that another checker can look at it.

## What it does not do

- It visits all states of a finite machine. It is not a proof about unbounded data, and a verifier such as Dafny or SPARK says much more about a single version of a program. What this adds is the step between two versions.
- More than 200 000 states are an error, not a pass.
- Threads share a machine only as a global that is used in `withLock`. A transition is taken as one step, so everything else is refused, also what would be right.
- It does not look into C files, and what a C library keeps in its memory is not part of the model.
- `{.feature: "assumeSync".}` switches off the check of nimony for shared globals. In a program that starts threads, `tools/check_program.sh` still refuses a machine that they could reach without a lock. It does not see threads that a C file starts.
- Always reload with `tools/live.sh`: the plugin cannot see whether a reload took place.

The idea of verifying an update together with the version before it is older than this repository, see Hayden, Magill, Hicks, N. Foster and J. S. Foster, *Specifying and Verifying the Correctness of Dynamic Software Updates* (VSTTE 2012).

## Why believe the plugin

`tools/check_extraction.sh` makes random state machines, runs their procs for real and compares the states they reach with what the plugin says. It does the same for pairs of versions. With `TLANIF=<tlanif>` it also compares the number of states and the verdict with those of tlanif, which reads the model from a file. It has found a mistake in the plugin that all handwritten examples had missed.

## Without nimony

The core is plain Nim 2 (`src/`, standard library only). It has the model as a data type and writes TLA+, tlanif input and Mermaid:

```nim
import nim_statemodel

let m = Model(
  name: "Light",
  vars: @[StateVar(name: "light", domain: enumDomain(@["Red", "Green"]))],
  init: @[VarInit(varName: "light", value: lit("Red"))],
  transitions: @[
    Transition(name: "Go", guard: some(eq(stateVar("light"), lit("Red"))),
               updates: @[assign("light", lit("Green"))])])

echo toTla(m).text
echo explore(m).states.len
```

## Tests

```sh
nim test                              # the core, no other tools
NIMONY=<nimony> nim nimonynegative    # what the plugin accepts and refuses
NIMONY=<nimony> nim extraction        # random machines
NIMONY=<nimony> nim carry             # versions whose state has another type
NIMONY=<nimony> NIFEXEC=<nifexec> nim live
NIMONY=<nimony> NIFEXEC=<nifexec> nim together   # needs nimony-typedwire next to this repository
```

The rules behind the tests are in [docs/design.md](docs/design.md).

## Support and commercial use

The MIT license allows commercial use. Bugs and questions go to the issues of this repository.

There is no paid support. We are considering commercial support and are open to funding for it; nothing is on offer yet. Grants are welcome. Joint development is possible in a few cases only, because we have little time to negotiate rights. We do not do contract work. If you would use it or help to fund it, please open an issue here and say what you want to build and what you would need. Issues are public, so leave out what is confidential. The open source work, this library included, can be supported through [GitHub Sponsors](https://github.com/sponsors/jasagiri).

## License

MIT License.
