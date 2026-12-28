# It compiled. What do I know about my state machine now?

> Written for: someone who writes Nim, wants to give a state machine of their own to the plugin and has not used a model checker (assumed, not asked). [nimony](https://github.com/nim-lang/nimony) is a new implementation of Nim; the plugin is a file of this repository that it runs while it compiles. Left out: replacing the code of a running program, which is [video 19](https://github.com/jasagiri/nimony-statemodel/tree/main/examples/live/booking/explained). Time: 5 minutes.

[日本語](README.ja.md) · [Source](https://github.com/jasagiri/nimony-statemodel/tree/main/examples/first)

**The rules you marked hold after every order of calls, not only after the one your program makes. But look at the report once: a module in which nothing was checked compiles, too.**

## On one page

![The four states of the oven and the calls between them; the state with the door open and the heating on is red](figures/states.svg)

An oven has a door and a heating. The red state must never happen. In the first version below, `Start` and then `OpenDoor` lead there.

| What you see | What it says | What to do |
|---|---|---|
| `does not always hold: Init, Start, …` | These calls, in this order, break the rule | Fix the transition. If the last state is fine after all, the rule is too strict |
| Another error that begins with `statechart` | The code could change the machine in a way that the plugin does not follow. It says nothing about the rule | Do what the reason says, mostly: move the write into a transition |
| It compiles, and the report names your rule | The rule holds in every state that calls can lead to | Check the whole program, too |
| `nobody calls …, and it is not checked` | It looks like a rule, but has no mark | Add `{.mustHold.}`, or export or remove it |
| It compiles, and there is no report, or your rule is not in it | The rule was not checked | Add `{.plugin.}` to the type or `{.mustHold.}` to the rule |

## Step by step

### 1. The program is right, and is refused

The type names the plugin by its path, and the import brings the mark `mustHold`:

<!-- source: ../forgets.nim -->
```nim
import "../../src/nim_statemodel/marks"

type
  Door = enum
    Closed, Open
  Oven {.plugin: "../../plugins/nimony/statechart".} = object
    door: Door
    heating: bool
```

Then come the rule and four procs that change the oven, the transitions. `openDoor` forgets the heating.

<!-- source: ../forgets.nim -->
```nim
func neverHeatsOpen(o: Oven): bool {.mustHold.} =
  not (o.heating and o.door == Open)

proc start(o: var Oven) =
  if o.door == Closed: o.heating = true

proc stop(o: var Oven) =
  o.heating = false

proc openDoor(o: var Oven) =
  o.door = Open
```

The program itself never opens the door while the oven heats:

<!-- source: ../forgets.nim -->
```nim
var oven = initOven()
start oven
stop oven
openDoor oven
echo "door ", $oven.door, ", heating ", $oven.heating
```

It is refused all the same:

<!-- source: recorded.txt -->
```
$ nimony c -r forgets.nim
forgets.nim(7, 54) Error: statechart Oven: 'NeverHeatsOpen' does not always hold: Init, Start, OpenDoor leads to door=Open heating=true
exit code 1
```

Read it from left to right: the start, two calls, and the state they lead to. The plugin does not look at the order in which your program calls the procs. It tries every order, because the next caller may choose another one. An order that must not happen belongs into the transition, as an `if`: `start` does that with the door.

### 2. One line makes it right

`openDoor` gets a second line:

<!-- output: fix -->
```diff
>   o.heating = false
```

<!-- source: recorded.txt -->
```
$ nimony c -r oven.nim
door Open, heating false
exit code 0
```

nimony writes a report next to the program, into `statechart/`, or into the directory that `STATEMODEL_OUT` names. The end of `statechart/Oven.report.txt` says how many rules were checked, and which:

<!-- source: recorded.txt -->
```
invariants checked while compiling: 1
  NeverHeatsOpen
```

### 3. Refused, but not because of the rule

Here somebody writes to a field without a transition:

<!-- output: outside -->
```diff
> oven.heating = true
```

<!-- source: recorded.txt -->
```
$ nimony c -r outside.nim
outside.nim(34, 14) Error: statechart Oven: a field of Oven is written outside of a transition
exit code 1
```

This message shows no calls, so it does not say that the rule is broken. The plugin checks what the four procs can do. A write anywhere else would go past that check, and so it is refused.

### 4. It compiles, and nothing was checked

This version has the mistake of step 1 again, and no plugin on the type:

<!-- output: no_plugin -->
```diff
<   Oven {.plugin: "../../plugins/nimony/statechart".} = object
---
>   Oven = object
```

<!-- source: recorded.txt -->
```
$ nimony c -r no_plugin.nim
door Open, heating false
exit code 0
$ cat statechart/Oven.report.txt
(there is no such file)
$ tools/check_program.sh nc no_plugin.nim
no_plugin.nim(14, 1) Error: nobody checks the invariant 'neverHeatsOpen': it takes no machine, which is an object type with {.plugin: "…/statechart".}
exit code 1
```

nimony is content, but the check of the whole program notices the rule that nobody reads. `nc` is the directory that `nimony c --nimcache:nc` has filled.

### 5. The mark is forgotten

The plugin is there, but the rule has no mark:

<!-- output: no_mark -->
```diff
< func neverHeatsOpen(o: Oven): bool {.mustHold.} =
---
> func neverHeatsOpen(o: Oven): bool =
```

<!-- source: recorded.txt -->
```
$ nimony c -r no_mark.nim
no_mark.nim(14, 1) Error: statechart Oven: nobody calls 'neverHeatsOpen', and it is not checked; if it must always hold, write {.mustHold.} after its result and put it next to the type Oven, else export or remove it
exit code 1
```

No other code can call this function, and nobody has asked for it to be checked. So it does nothing, and that is refused. It works for each rule: one that is forgotten beside three others is found, too.

One gap is left. A function that is exported may be there for other modules, as a question they ask, so it is let through:

<!-- output: exported -->
```diff
< func neverHeatsOpen(o: Oven): bool =
---
> func neverHeatsOpen*(o: Oven): bool =
```

<!-- source: recorded.txt -->
```
$ nimony c -r exported.nim
door Open, heating false
exit code 0
$ cat statechart/Oven.report.txt
model: Oven
procs taking var Oven: 4
transitions recognised: 4
IR transitions: 4
Next disjuncts: 4
not recognised as transitions: 0
no invariant is checked: no function has the mark mustHold
not marked mustHold: 1
  neverHeatsOpen
$ tools/check_program.sh nc exported.nim
exit code 0
```

**Here only the report tells you.** The same goes for a rule that some other code calls. Do not export a rule, and have the build ask for it by name:

```sh
grep NeverHeatsOpen statechart/Oven.report.txt
```

## Where it ends

- It knows the rules that you wrote down, and no others.
- It says that a bad state is never reached, not that a good one is reached some day.
- The fields have to be `bool`, enums, ranges or arrays of them, and there may be 200 000 states at most.
- What a plugin cannot see in one module, such as threads without a lock, is found by `tools/check_program.sh` only.
- The outputs were made with `examples/first/check.sh` (macOS arm64). It leaves out the lines in which nimony shows the commands of the build.

## Check yourself

1. Your program never makes the calls that the message shows. May you ignore it?
<details><summary>Answer</summary>No. The rule holds only as long as nobody calls the procs in that order. If the order is really impossible, say so in the transition with an <code>if</code>.</details>

2. The message is `a field of Oven is written outside of a transition`. Is your rule broken?
<details><summary>Answer</summary>That is not known. The message has no steps, so no state that breaks the rule was found. The code has to change before the rule can be checked.</details>

3. A colleague's module compiles and has a `func` that says what must hold. What do you look at?
<details><summary>Answer</summary>The report. It has to name the rule under <code>invariants checked while compiling</code>. If the <code>func</code> is exported or called somewhere, a forgotten <code>mustHold</code> is not an error, and it is listed under <code>not marked mustHold</code>.</details>

## Run it

```sh
cd examples/first
nimony c -r forgets.nim
```

`NIMONY=<nimony> ./check.sh` compiles all six versions and compares what they print with this page. A nimony built from its repository is enough, `nifexec` is not needed. What the plugin accepts is listed in the [README](https://github.com/jasagiri/nimony-statemodel#what-is-checked).
