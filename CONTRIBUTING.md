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
make core-check   # style, lint and tests of the AI core in Rust
```

The AI part lives in `core/` and is written in Rust. The commands above build it when it changed, so Rust has to be installed once, from [rustup.rs](https://rustup.rs):

```sh
rustup target add aarch64-apple-darwin x86_64-apple-darwin
```

- **Working on the core?** `SELANCAR_CORE=fast make dev` builds it only for your Mac and without optimizing, which is much quicker.
- **Rust in another folder?** `git config selancar.rust <folder>`, where the folder holds `rustup/` and `cargo/`. Finished builds of the core are then kept there and shared between checkouts.
- **Opening the package in Xcode or with `swift build`** needs `make core` once before.

- **No code from other GPL or AGPL projects.** Code under MIT, BSD or Apache-2.0 is fine when its notice is kept.
- **Layers.** No WebKit type outside `SelancarWebKit`. No interface code in `SelancarCore`.
- **SwiftUI first.** Move a part to AppKit only when a measurement shows it is needed, and record that measurement.
- **Large surfaces move in `StageView`.** They take their final place once, and Core Animation plays the way there. SwiftUI draws what is inside them.
- **One way to AI.** The app talks to the core in `core/` and to nothing else. Every action of an AI passes the permission gate there. See [docs/ai-core.md](docs/ai-core.md).
- **One place for AI in the interface.** Everything that belongs to AI is wrapped in `AIItem`, so it is gone when AI is off. A test looks for what was forgotten.
- **Colors live in `Theme.swift`, corners in `Corner.swift`.**
- **Springs live in `Motion.swift`.** Do not write durations or curves anywhere else.
- **Every animation can be interrupted.** It continues from where it is, at the speed it has. Nobody waits for an animation, and keyboard actions are close to instant.
- **Reduce Motion, Reduce Transparency and Increase Contrast** must keep working.
- **Selection, group and split rules live in `SelancarCore`.** Views only show the result, and every way to change something (pointer, keyboard, menu, VoiceOver) uses the same rule.
- **Something held never loses its view.** AppKit stops sending the mouse to a hidden view, so a page in the hand turns invisible instead.
- **Glass only for the sidebar**, because it also slides over the page. The tabs lie in front of it, never inside it. The command bar is blurred, everything else is solid.
- **Measure motion changes** with `make bench`, before and after, on the same Mac.
- Tests cover tabs, addresses and geometry. A fix in `SelancarCore` comes with a test.

Commits are small and say what changed in plain words.
