# Contributing

## Outside code is not accepted yet

Contributors will first have to agree that akalstack may also use their code under other licenses. That agreement has to be checked by a lawyer first. A [draft](docs/contributor-agreement-draft.md) shows where it is going. Until it is ready, please do not open pull requests with code: they will be closed, however good they are.

Very welcome now:

- **Bug reports**, with the steps and your macOS version.
- **Feedback on motion.** Say which movement, what you did and what felt wrong. Slow motion (Cmd+Option+M) helps.
- **Ideas**, after a look at the [plan](docs/PLAN.md).

## Build it

You need macOS 14 or later, Xcode with Swift 6.2 or later, and Rust.

1. Install Rust once from [rustup.rs](https://rustup.rs), then `rustup target add aarch64-apple-darwin x86_64-apple-darwin`
2. `git clone https://github.com/akalstack/selancar.git && cd selancar`
3. `make dev`

The first build takes a few minutes. You do not need an Apple Developer account or our Chromium build: pages show with WebKit, which comes with macOS. [docs/chromium.md](docs/chromium.md) is for working on the engine.

`make dev` uses the same data as an installed Selancar. To leave that alone, use `make dev ARGS="--scratch"`: it starts empty and forgets everything when it quits.

- **Working on the core?** `SELANCAR_CORE=fast make dev` builds it only for your Mac and without optimizing, which is much quicker.
- **Rust in another folder?** `git config selancar.rust <folder>`, where the folder holds `rustup/` and `cargo/`. Finished builds of the core are then kept there and shared between checkouts.
- **Opening the package in Xcode** needs `make core` once before.
- **Use the commands here instead of a plain `swift build`.** They tell Swift not to look into your Keychain for a login while it loads Sparkle.

## How the layers fit

```
Selancar            the app: windows, views, movements, menus
  SelancarCore      tabs, groups, addresses, files on disk, import. No interface code
  SelancarEngine    what the app needs from any web engine
    SelancarWebKit    the same with WebKit
    SelancarChromium  the same with our Chromium, through the bridge in chromium/
  SelancarAssistant what the app needs from an AI
    core/             the AI part in Rust: talks to AI programs, and asks before they act
```

A layer never knows the one above it. `make check` fails when one reaches around that, for example when WebKit is used outside `SelancarWebKit`.

| You want to change | Start in |
| --- | --- |
| What tabs, groups or split views do | `Sources/SelancarCore`, with a test |
| How something looks or moves | `Sources/Selancar`, in the folder of that part |
| Import from a browser | `Sources/SelancarCore/Import` |
| Updates | `Sources/Selancar/Updates` and [docs/releasing.md](docs/releasing.md) |
| What AI may do | `core/` and [docs/ai-core.md](docs/ai-core.md) |
| The website | `website/` |

## Test it

```sh
make test ONLY=RoutineTests   # while you work: only the part you changed
make core-test ONLY=profiles  # the same for the AI core

make test         # all tests of the app, a few minutes
make check        # compile, and check that the layers stay apart
make lint         # code style. make format fixes most of it
make core-check   # style, lint and tests of the AI core, when you changed core/
make try-update   # when you touched updates, signing or scripts/build.sh
```

- **While you work, run only the tests of the part you change. Run everything once, on the exact code you are about to push,** and again only when something changed since, such as a merge.
- A fix in `SelancarCore` comes with a test.
- **Look at it too,** in the light and the dark theme. The app can play steps and take a picture of itself:
  ```sh
  make demo &   # local test pages
  make dev ARGS='--scratch --steps "open:http://127.0.0.1:8124;wait:1;shot:/tmp/page.png;quit"'
  ```
  All steps are listed in `Sources/Selancar/Development/Rehearsal.swift`.
- **Never test with real browser data.** `python3 Tools/demo/browsers.py <folder>` makes up browsers to import from. `--browsers <folder>` points the app at them.

## Pull requests we will welcome

Once the agreement is ready:

- Fixes for a bug that is described in an issue
- Tests for something that broke before
- Import from another browser, or a format that changed
- VoiceOver, keyboard use, Increase Contrast and Reduce Motion
- Making something quicker, with a measurement before and after

Please talk first, in an issue, about new features, new dependencies, new settings, and changes to movements or the look. We will say no to anything that tracks people, and to anything that makes AI hard to turn off.

Keep a pull request to one thing. Say what changed in plain words, and add a picture when it can be seen. Commits are small and say what changed.

## Where code may come from

- **Write it yourself, or use code under MIT, BSD or Apache-2.0** and keep its notice.
- **Never copy from GPL or AGPL projects,** although Selancar itself is GPL. We could not offer that code under another license. That includes several browsers you may look at for ideas, and "translating" their code into Swift.
- Formats of files may be learned from documents and from files you made yourself.
- If an AI tool wrote a large part, say so, and check it as if it were your own.

## Rules of the code

- **Layers.** No WebKit type outside `SelancarWebKit`. No interface code in `SelancarCore`.
- **SwiftUI first.** Move a part to AppKit only when a measurement shows it is needed, and record that measurement.
- **Large surfaces move in `StageView`.** They take their final place once, and Core Animation plays the way there. SwiftUI draws what is inside them.
- **One way to AI.** The app talks to the core in `core/` and to nothing else. Every action of an AI passes the permission gate there. See [docs/ai-core.md](docs/ai-core.md).
- **One place for AI in the interface.** Everything that belongs to AI is wrapped in `AIItem`, so it is gone when AI is off. A test looks for what was forgotten.
- **Colors live in `Theme.swift`, corners in `Corner.swift`.**
- **Springs live in `Motion.swift`.** Do not write durations or curves anywhere else.
- **Every animation can be interrupted.** It continues from where it is, at the speed it has. Nobody waits for an animation, and keyboard actions are close to instant.
- **Reduce Motion, Reduce Transparency, Increase Contrast and Differentiate Without Color** must keep working. Ask `DisplayNeeds.shared`, never the system, so tests and pictures can choose them.
- **Selection, group and split rules live in `SelancarCore`.** Views only show the result, and every way to change something (pointer, keyboard, menu, VoiceOver) uses the same rule.
- **Something held never loses its view.** AppKit stops sending the mouse to a hidden view, so a page in the hand turns invisible instead.
- **Glass only for the sidebar**, because it also slides over the page. The tabs lie in front of it, never inside it. The command bar is blurred, everything else is solid.
- **Measure motion changes** with `make bench`, before and after, on the same Mac.
- **Count work, not only time.** Time depends on how busy the Mac is. `MovementTests` count which views are built and which surfaces are laid out during a movement, and fail when a change adds more. `python3 scripts/bench-report.py <run> --work` says which ones.
- **`withAnimation` reaches every surface that reads what changed**, and has it laid out on every frame. A surface with nothing to animate is made with `isCalm: true`. A list that does not change while its surroundings move goes into `Steady`.
- **An idle window does nothing.** No timer faster than a minute, and nothing that repeats for ever while nobody waits for it. `make idle` measures it.
