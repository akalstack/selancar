# Contributing

## Outside code is not accepted yet

Contributors will first have to agree that akalstack may also use their code under other licenses. That agreement has to be written and checked by a lawyer. Until it is ready, please do not open pull requests with code: they will be closed, however good they are.

Very welcome now:

- **Bug reports**, with the steps and your macOS version.
- **Feedback on motion.** Say which movement, what you did and what felt wrong. Slow motion (Cmd+Option+M) helps.
- **Ideas**, after a look at the [plan](docs/PLAN.md).

## Working on the code

```sh
make dev      # build and run
make test     # unit tests
make check    # compile, and check that the layers stay apart
make lint     # code style
```

- **No code from other GPL or AGPL projects.** Code under MIT, BSD or Apache-2.0 is fine when its notice is kept.
- **Layers.** No WebKit type outside `SelancarWebKit`. No interface code in `SelancarCore`.
- **SwiftUI first.** Move a part to AppKit only when a measurement shows it is needed, and record that measurement.
- **Springs live in `Motion.swift`.** Do not write durations or curves anywhere else.
- **Every animation can be interrupted.** It continues from where it is, at the speed it has. Nobody waits for an animation, and keyboard actions are close to instant.
- **Reduce Motion, Reduce Transparency and Increase Contrast** must keep working.
- **Glass is for navigation.** Text that people read sits on standard blurred material. Nothing that moves goes inside glass, only in front of it.
- **Measure motion changes** with `make bench`, before and after, on the same Mac.
- Tests cover tabs, addresses and geometry. A fix in `SelancarCore` comes with a test.

Commits are small and say what changed in plain words.
