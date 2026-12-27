# Video 20: the conversion is checked before it runs

Video 20 in [the comment on nimony#3651](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263).

[Explained on one page](explained/README.md), with a figure and what was printed in the video ([Japanese](explained/README.ja.md)); `explained/dist/` has it as HTML.

| File | In the video |
|---|---|
| `v1.nim` | The program as it is started: Ann has paid, the slot is not free |
| `v2_forgets.nim` | A new type and a conversion that forgets to say that the slot is sold: refused, nothing is converted |
| `v2.nim` | The conversion says it: Ann has paid, Bob only holds |

Not in the video: `v2_silent.nim`, `v3.nim`, `v3_resells.nim` and `holds.nim` are further cases of `check.sh`.

`NIMONY=<nimony> NIFEXEC=<nifexec> ./check.sh` runs all of them. nimony-typedwire has to be next to this
repository (or `TYPEDWIRE` names it).
