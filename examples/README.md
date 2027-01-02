# Examples

The numbers are those of the videos in [the comment on nimony#3651](https://github.com/nim-lang/nimony/pull/3651#issuecomment-8109041263).

| Video | Directory | What it shows |
|---|---|---|
| – | [`first`](first) | Start here for a machine of your own: a version that is refused, one that is accepted, and two that nobody checked |
| 19 | [`live/booking`](live/booking) | A version that is right on its own is refused, because the running program is in a state where it is wrong |
| 20 | [`together/carry`](together/carry) | The conversion of the state is checked before it runs |
| 21 | [`together`](together) | The check of 19 on a server, while a client stays connected |
| – | [`rollout`](rollout) | The rules for giving a version to one machine after the other, as a state machine |
| – | [`segment`](segment) | Two threads take memory from one segment: the same error found in a model and in the code, and what nimony proves about it |
| – | `reservation`, `nimony` | Models and test cases for the plugin |
