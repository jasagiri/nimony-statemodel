# One machine at a time

Three machines get a new version of a program, one after the other. `crew.nim` says what must
always hold, next to the procs that change the state:

- only one machine works with a version whose answers were not compared yet;
- when nobody knows what a machine runs, nothing more is done;
- a machine gets the old version back only after a difference was found.

The compiler visits every state. `careless.nim` forgets one check and does not compile:

    'OneUnproven' does not always hold: Init, Replace(first), Replace(second)

`NIMONY=<path to nimony> ./check.sh` runs both.

What this does not show: that a program which decides elsewhere does the same. For `rollout` of
nimony-typedwire that was tested apart: on 88 ways through three machines it decided as `crew.nim`
does. Nor does it show that the one unproven machine does no harm meanwhile: whoever calls it
gets its answers.
