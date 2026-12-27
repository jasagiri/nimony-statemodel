# Can a conversion be checked before it touches the data?

> Written for: someone who can read Nim and has seen the video, or only its title, but has not read the code of the live reload (assumed, not asked). Left out: how a reload works inside, which is in `doc/live_reload.md` of the pull request. Time: 3 minutes.

[日本語](README.ja.md) · [Video 20](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263) · [Source](https://github.com/jasagiri/nimony-statemodel/tree/main/examples/together/carry)

**Yes. The build applies it to every state the program may be in, and looks at what could happen from there.**

## On one page

![The steps from top to bottom, beside two lanes that never break: the code in use and the data](figures/story.en.svg)

The left lane is the code: the number is the step whose code new calls reach. The right lane is the data. Both belong to one process, which runs from top to bottom.

| What changes | What stays | Why it can stay |
|---|---|---|
| The type: `Booking` becomes `Seats` | Ann has paid, and nobody else can | `upgrade` is read by the plugin of 19 first. Only then does it run, as in 15 |

## Step by step

### 1. The slot is sold to Ann

The same slot, sold to Ann. Printed: Ann, Bob, and whether the slot is free.

### 2. `sold` is forgotten

A new type and a conversion. It forgets to set `sold`.

<!-- source: ../v2_forgets.nim -->
```nim
proc upgrade(old: Booking): Seats =
  result = initSeats()
  for u in Users:
    if old.status[u] == Paid: result.place[u] = Paid
```

Refused before anything is converted: from the state of now, Bob could buy the slot too.

<!-- source: recorded.txt -->
```
 14.78 | v1: Paid Away false
 14.85 $ bash nimony-statemodel/tools/live.sh reload seats.nim
         the build failed, the program runs on unchanged
         seats.nim(18, 67) Error: statechart Seats: the running program could break 'SoldOnce': Init, Hold(Ann), Pay(Ann), RELOAD (now place[Ann]=Paid place[Bob]=Free sold=false), Take(Bob), Settle(Bob) leads to place[Ann]=Paid place[Bob]=Paid sold=true
         [left out here: 2 lines with the commands of the build]
         exit code 1
 15.48 | v1: Paid Away false
 16.18 | v1: Paid Away false
```

### 3. The conversion says it

A conversion that says it is sold.

<!-- source: ../v2.nim -->
```nim
proc upgrade(old: Booking): Seats =
  result = initSeats()
  for u in Users:
    case old.status[u]
    of Away: result.place[u] = Free
    of Held: result.place[u] = Held
    of Paid: result.place[u] = Paid
    if old.status[u] == Paid: result.sold = true
```

Allowed and converted: Ann has paid, Bob only holds, and `sold` is true.

<!-- source: recorded.txt -->
```
 31.66 | v1: Paid Away false
 32.00 $ bash nimony-statemodel/tools/live.sh reload seats.nim
         applied in 1986.8 ms (build 1772.6 ms, link 210.3 ms, program stopped 3.9 ms)
         changed: main.0.seaq6vbu9
         changed: fit.9.Io8maq91
         changed: step.0.seaq6vbu9
         NOT in effect yet: `main.0.seaq6vbu9` is still executing its old code; the new version runs when it is called again
         exit code 0
 32.36 | v2: Paid Held true
 33.07 | v2: Paid Held true
```

## Why it goes on

The new type has a field `sold` that the old one lacks. The first `upgrade` leaves it `false`. The plugin follows this: after the reload Ann has paid, `sold` is false, so Bob can take the slot and settle. The message names the state right after the conversion, `now place[Ann]=Paid place[Bob]=Free sold=false`.

## Where it ends

- What is checked is the rule `soldOnce`. A conversion that loses something no rule speaks of is not noticed.
- Needs nimony-statemodel and nimony-typedwire; the pull request does not contain them.
- The outputs are from the recording of the video (macOS arm64). Its pauses are longer than in the published source, so that one can follow. The time at `$` is when the answer came, not when the command was given. Times and counts differ from run to run.

Numbers such as 05 or 16 are other examples: [01 to 14](https://github.com/jasagiri/nimony/tree/live-examples/examples/live), [15 to 22](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263).

## Check yourself

1. After step 3 Bob is `Held`, although the slot is sold. Is the rule broken?
<details><summary>Answer</summary>No. By the new rules everybody may hold, but only one can pay.</details>

2. `main` is reported as `NOT in effect yet`. Does that matter?
<details><summary>Answer</summary>Not here. The old loop goes on, and the <code>step</code> it calls is the new one.</details>

3. In 15 the forgotten conversion was found only when the program ran. Why not here?
<details><summary>Answer</summary>15 does not use the plugin of 19, which could not read its state (a seq with names and amounts) either. Here a missing conversion is refused during the build, too (<code>v2_silent.nim</code>), and a wrong one is found because a rule says what wrong means.</details>

## Run it

It needs a nimony with `nifexec`, which the pull request adds. How to start it is in the [README](https://github.com/jasagiri/nimony-statemodel/blob/main/examples/together/carry/README.md) of the example.
