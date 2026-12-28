# A first state machine

[Explained on one page](explained/README.md): what it means when nimony accepts your machine, and what to do when it does not ([Japanese](explained/README.ja.md)); `explained/dist/` has it as HTML.

| File | What happens |
|---|---|
| `forgets.nim` | Refused: the door can be opened while the oven heats, although this program does not do it |
| `oven.nim` | Compiles, and the report names the rule |
| `outside.nim` | Refused: a field is written outside of a transition |
| `no_plugin.nim` | Compiles unchecked. `tools/check_program.sh` notices it |
| `no_mark.nim` | Refused: the rule has no mark, and nobody calls it |
| `exported.nim` | Compiles unchecked, since other modules may call the function. Only the report shows it |

`NIMONY=<nimony> ./check.sh` compiles all of them and compares what is printed with `explained/recorded.txt`.
