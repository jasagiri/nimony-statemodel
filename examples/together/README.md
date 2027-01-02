# Video 21: a server that is asked while it is replaced

Video 21 in [the comment on nimony#3651](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263). `carry/` is [video 20](carry).

[Explained on one page](explained/README.md), with a figure and what was printed in the video ([Japanese](explained/README.ja.md)); `explained/dist/` has it as HTML.

Two libraries and the live reload of nimony in one program. A server sells one slot, a client asks
all the time over one connection, and the server gets a new version.

| What | Who takes care of it |
|---|---|
| the code changes while the server runs, what it sold stays sold | `nifexec` |
| the client goes on over the same connection; the types of both sides are compared | nimony-typedwire |
| a version that could sell the slot twice does not get in | nimony-statemodel |

1. `server1.nim`: whoever holds the slot keeps the others out.
2. `server2.nim`: everybody may hold, the first one to pay gets the slot. Started afresh it is right.
   Here the slot is sold already and the new field `sold` says false, so it is refused:

        could break 'SoldOnce': Init, Hold(Ann), Pay(Ann), RELOAD, Hold(Bob), Pay(Bob)

3. `server3.nim` also respects the old field. It takes over, and the client notices nothing.

`NIMONY=<nimony> NIFEXEC=<nifexec> ./check.sh` does all this. nimony-typedwire has to be next to this
repository (or `TYPEDWIRE` names it).

- The types are declared on both sides on purpose: no module is shared, typedwire compares them.
- One connection at a time, so no lock is needed.
- A new version takes over in `maybeHotCodeReload` only. A task of its own calls it: while a client is connected
  the loop in `main` does not come round, and a server that nobody asks has to take a new version, too.
- `offer` is `.passive`: a call of such a proc reaches the version that runs now, also from a loop that goes on in its
  old code.
- It needs a `nifexec` in which an address that is no longer used does not keep a global in place.
  Older ones refuse `server3.nim` with "no moment was found".

`carry/` changes the type of the state as well: `upgrade` turns it into the new type, and a version whose
`upgrade` would let the slot be sold twice is refused before anything is replaced. `carry/check.sh` runs it.

More than one server: `examples/rollout` is the model of giving a version to one after the other, and
`typedwire/rollout` does it.
