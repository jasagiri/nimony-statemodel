# What does a client notice when a wrong version is kept out?

> Written for: someone who can read Nim and has seen the video, or only its title, but has not read the code of the live reload (assumed, not asked). Left out: how a reload works inside, which is in `doc/live_reload.md` of the pull request. Time: 3 minutes.

[日本語](README.ja.md) · [Video 21](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263) · [Source](https://github.com/jasagiri/nimony-statemodel/tree/main/examples/together)

**Nothing. The version is refused during the build, so it never gets into the server.**

## On one page

![The steps from top to bottom, beside two lanes that never break: the code in use and the data](figures/story.en.svg)

The left lane is the code of the server: the number is the step whose code new calls reach. The right lane is its data and its connection. The lines of output come from the client, a second process that is not reloaded.

| What changes | What stays | Why it can stay |
|---|---|---|
| The rules in the server, as in 19 | The connection, and that the slot is sold to Ann | 16 and 19 together: the check comes before the reload, and the reload does not touch the connection |

## Step by step

### 1. A server sells one slot

A server sells one slot. The client asks for Ann and for Bob, all over one connection.

### 2. It would sell it again

A version that would sell the slot again.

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
```

It does not get in. The client gets its answers as before.

<!-- source: recorded.txt -->
```
 12.75 | 44 Ann Paid, Bob Away
 13.03   the changed source is saved
 13.22 $ bash nimony-statemodel/tools/live.sh reload server.nim
         the build failed, the program runs on unchanged
         server.nim(20, 69) Error: statechart Booking: the running program could break 'SoldOnce': Init, Hold(Ann), Pay(Ann), RELOAD, Hold(Bob), Pay(Bob) leads to status[Ann]=Paid status[Bob]=Paid slotFree=false sold=true
         [left out here: 2 lines with the commands of the build]
         exit code 1
 13.36 | 46 Ann Paid, Bob Away
 13.96 | 48 Ann Paid, Bob Away
```

### 3. This one does not

And one that does not.

<!-- output: diff3 -->
```diff
<   if b.status[u] == Away: b.status[u] = Held
>   if b.slotFree and b.status[u] == Away: b.status[u] = Held
```

Replaced. Same connection, same state, and the slot is sold once.

<!-- source: recorded.txt -->
```
 28.56 | 96 Ann Paid, Bob Away
 28.59 $ bash nimony-statemodel/tools/live.sh reload server.nim
         applied in 1296.9 ms (build 711.7 ms, link 318.3 ms, program stopped 266.4 ms)
         changed: pay.0.serz854ct1
         changed: `ini.0.serz854ct1
         changed: hold.0.serz854ct1
         changed: initBooking.0.serz854ct1
         NOT in effect yet: ``ini.0.serz854ct1` is still executing its old code; the new version runs when it is called again
         note: global variable `booking.0.serz854ct1` has a new layout and keeps its value; new: `sold.0`
         note: module-level code of `serz854ct1` is not what this program ran when it started, and does not run again
         exit code 0
 29.16 | 98 Ann Paid, Bob Away
 29.77 | 100 Ann Paid, Bob Away
```

## Why it goes on

The client asks for Ann and for Bob all the time and counts its questions. The numbers go on without a gap through both reloads: there is one connection, and every question gets an answer. The message of the build is the same as in 19, only that the program is a server now.

## Where it ends

- One connection at a time, and one server. For several servers see 17.
- The server stands still while its global gets the new field, here for a quarter of a second in all. A question that arrives then waits, at most that long.
- Needs nimony-statemodel and nimony-typedwire; the pull request does not contain them.
- The outputs are from the recording of the video (macOS arm64). Its pauses are longer than in the published source, so that one can follow. The time at `$` is when the answer came, not when the command was given. Times and counts differ from run to run.

Numbers such as 05 or 16 are other examples: [01 to 14](https://github.com/jasagiri/nimony/tree/live-examples/examples/live), [15 to 22](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263).

## Check yourself

1. Step 2 and step 3 look the same from the client. How do you know which one was applied?
<details><summary>Answer</summary>By the answer of the reload: exit code 1 for step 2 and 0 for step 3.</details>

2. Why do the printed numbers go up by two?
<details><summary>Answer</summary>Each round asks twice, for Ann and for Bob.</details>

3. Without the check, when would the error have shown?
<details><summary>Answer</summary>As soon as Bob asked: hold and pay would both have worked.</details>

## Run it

It needs a nimony with `nifexec`, which the pull request adds. How to start it is in the [README](https://github.com/jasagiri/nimony-statemodel/blob/main/examples/together/README.md) of the example.
