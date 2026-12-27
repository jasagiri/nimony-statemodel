# Can a version be right and still be wrong for the program that is running?

> Written for: someone who can read Nim and has seen the video, or only its title, but has not read the code of the live reload (assumed, not asked). Left out: how a reload works inside, which is in `doc/live_reload.md` of the pull request. Time: 3 minutes.

[日本語](README.ja.md) · [Video 19](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263) · [Source](https://github.com/jasagiri/nimony-statemodel/tree/main/examples/live/booking)

**Yes. The new rules never sell the slot twice if you start afresh. Here it is sold already, and the new field does not know that.**

## On one page

![The steps from top to bottom, beside two lanes that never break: the code in use and the data](figures/story.en.svg)

The left lane is the code: the number is the step whose code new calls reach. The right lane is the data. Both belong to one process, which runs from top to bottom.

| What changes | What stays | Why it can stay |
|---|---|---|
| `hold` and `pay`, and a new field `sold` | Who has paid, and `slotFree` | The new version is checked from every state in which the running program may be, not only from its own start |

## Step by step

### 1. The slot is sold to Ann

One slot, sold to Ann. `mustHold` says what must always be true: it is sold at most once.

### 2. Whoever pays first gets it

A new rule: everybody may hold, the first to pay gets it. Started afresh, this is right.

<!-- output: diff2 -->
```diff
>     sold: bool
...
<   result = Booking(status: [Away, Away], slotFree: true)
>   result = Booking(status: [Away, Away], slotFree: true, sold: false)
...
<   if b.slotFree and b.status[u] == Away:
<     b.status[u] = Held
<     b.slotFree = false
>   if b.status[u] == Away: b.status[u] = Held
...
<   if b.status[u] == Held: b.status[u] = Paid
>   if b.status[u] == Held and not b.sold:
>     b.status[u] = Paid
>     b.sold = true
...
<   echo "one: Ann ", $booking.status[Ann], ", Bob ", $booking.status[Bob]
>   echo "two: Ann ", $booking.status[Ann], ", Bob ", $booking.status[Bob]
```

Refused: here the slot is sold already, and Bob could buy it again. The steps to it are shown.

<!-- source: recorded.txt -->
```
 14.09 | one: Ann Paid, Bob Away
 14.32 $ bash nimony-statemodel/tools/live.sh reload booking.nim
         the build failed, the program runs on unchanged
         booking.nim(12, 69) Error: statechart Booking: the running program could break 'SoldOnce': Init, Hold(Ann), Pay(Ann), RELOAD, Hold(Bob), Pay(Bob) leads to status[Ann]=Paid status[Bob]=Paid slotFree=false sold=true
         [left out here: 2 lines with the commands of the build]
         exit code 1
 14.79 | one: Ann Paid, Bob Away
 15.50 | one: Ann Paid, Bob Away
```

### 3. Respect the old field, too

Respect what the old field knows, too.

<!-- output: diff3 -->
```diff
<   if b.status[u] == Away: b.status[u] = Held
>   if b.slotFree and b.status[u] == Away: b.status[u] = Held
...
<   echo "two: Ann ", $booking.status[Ann], ", Bob ", $booking.status[Bob]
>   echo "three: Ann ", $booking.status[Ann], ", Bob ", $booking.status[Bob]
```

Now it takes over, and the slot is sold only once.

<!-- source: recorded.txt -->
```
 30.47 | three: Ann Paid, Bob Away
 30.55 $ bash nimony-statemodel/tools/live.sh reload booking.nim
         applied in 2047.0 ms (build 1624.0 ms, link 52.3 ms, program stopped 370.6 ms)
         changed: pay.0.boop7kblp1
         changed: initBooking.0.boop7kblp1
         changed: hold.0.boop7kblp1
         changed: step.0.boop7kblp1
         changed: `ini.0.boop7kblp1
         note: global variable `booking.1.boop7kblp1` has a new layout and keeps its value; new: `sold.0`
         note: module-level code of `boop7kblp1` is not what this program ran when it started, and does not run again
         exit code 0
 31.17 | three: Ann Paid, Bob Away
 31.87 | three: Ann Paid, Bob Away
```

## Why it goes on

`soldOnce` is marked with `{.mustHold.}`. While the program is compiled, a plugin goes through all states that `hold` and `pay` can lead to. For a reload it begins with the states of the running version. The new field `sold` starts as `false`, although Ann has paid. From there Bob can hold and pay, and the build stops with exactly these steps.

## Where it ends

- Of what the program should do, it knows only the rules that somebody has written down.
- Only state machines small enough to go through completely can be checked.
- Needs nimony-statemodel, and the reload has to go through its `tools/live.sh`; the pull request does not contain it.
- The outputs are from the recording of the video (macOS arm64). Its pauses are longer than in the published source, so that one can follow. The time at `$` is when the answer came, not when the command was given. Times and counts differ from run to run.

Numbers such as 05 or 16 are other examples: [01 to 14](https://github.com/jasagiri/nimony/tree/live-examples/examples/live), [15 to 22](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263).

## Check yourself

1. Would step 2 be accepted if you started it as a new program?
<details><summary>Answer</summary>Yes. Then <code>sold</code> is right from the first sale on.</details>

2. Why does step 3 need `slotFree`, although there is `sold`?
<details><summary>Answer</summary><code>sold</code> knows nothing about sales before the reload. <code>slotFree</code> does.</details>

3. What would `nifexec reload` have said to step 2 without the plugin?
<details><summary>Answer</summary>It would have applied it, and Bob would have bought the slot, too. <code>nifexec</code> compares types and code, not what they mean.</details>

## Run it

It needs a nimony with `nifexec`, which the pull request adds. How to start it is in the [README](https://github.com/jasagiri/nimony-statemodel/blob/main/examples/live/booking/README.md) of the example.
