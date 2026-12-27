# Video 19: right on its own, wrong for the program that is running

Video 19 in [the comment on nimony#3651](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263).

[Explained on one page](explained/README.md), with a figure and what was printed in the video ([Japanese](explained/README.ja.md)); `explained/dist/` has it as HTML.

| File | In the video |
|---|---|
| `step1.nim` | The program as it is started: the slot is sold to Ann |
| `step2.nim` | Everybody may hold it, the first to pay gets it: refused, with the steps by which Bob would buy the slot again |
| `step3.nim` | Respects the old field, too: takes over |

How to run it is in [the README](../../../README.md#try-it). `tools/check_live.sh` does it by itself.
