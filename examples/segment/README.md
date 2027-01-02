# Two threads and one segment

A segment of 8 bytes hands out blocks from the front: read `next`, check that the block fits, write `next`. Two threads call it at the same time, one for 5 bytes and one for 3.

| File | What it shows |
|---|---|
| `model.nim` | The three steps of a call as a state machine. [tlanif](https://github.com/Araq/tlanif) finds an order in which the two blocks overlap, and none if a call writes only when `next` is still what it read |
| `orders.nim` | The same as code that runs. [nim-fuzz-inprocess](https://github.com/jasagiri/nim-fuzz-inprocess) tries every order of the steps and finds the same one, `AABABB`: A reads and checks, B reads, A writes, B checks and writes |
| `through_pointer.nim` | nimony refuses an index that is read again through a pointer after it was checked |
| `copied.nim` | It accepts the index if it was copied into a local first |

The last two are about one thread. The copy makes the access safe, but it does not keep the blocks apart: in `orders.nim` every call works with a copy, and the version as written is wrong all the same.

In the version that is right, comparing `next` and writing it is one step. In a real program that takes a compare-and-swap or a lock; an `if` followed by an assignment is two steps, and the error is back.

    TLANIF=<tlanif> NIMONY=<nimony> FUZZ=<nim-fuzz-inprocess> ./check.sh
