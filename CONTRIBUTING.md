# Contributing

## Outside code is not accepted yet

Contributors will first have to agree that akalstack may also use their code under other licenses. You would keep your copyright, and Nua stays under the GPL. That agreement is not ready yet. Until it is, please do not open pull requests with code: they will be closed, however good they are.

Very welcome now:

- **Bug reports**, with the steps and your macOS version.
- **Feedback on motion.** Say which movement, what you did and what felt wrong. Slow motion (Cmd+Option+M) helps.
- **Ideas**, after a look at the [roadmap](docs/roadmap.md) and at [what was decided](docs/decisions.md).
- **Trying what we cannot**, such as your bank, a real TV or VoiceOver. [The list](docs/roadmap.md#not-tried-yet).
- **Sites with protected videos.** Those that open with Protected playback are in [lists/protected-playback.json](lists/protected-playback.json). A site gets in with [this form](https://github.com/akalstack/nua/issues/new?template=protected_site.yml): under `sites` once somebody saw it play, under `offers` with a source that says its videos are protected.

## Build it

You need a Mac with Apple silicon, macOS 14 or later, Xcode with Swift 6.2 or later, and Rust.

1. Install Rust 1.98 or later once from [rustup.rs](https://rustup.rs). `rustup update` brings an older one up to date
2. `git clone https://github.com/akalstack/nua.git && cd nua`
3. `make dev`

Intel may follow. `make build UNIVERSAL=1` makes an app for both kinds of Mac, after `rustup target add x86_64-apple-darwin`, but nobody tries it for now.

The first build takes a few minutes. You do not need an Apple Developer account or our Chromium build: without one, pages show with WebKit, which comes with macOS. [docs/chromium.md](docs/chromium.md) says how to get one.

`make dev` in a terminal uses the same data as an installed Nua. Started by a script or by an AI that writes code, the app always begins empty and says so. To leave your data alone yourself, use `make dev ARGS="--scratch"`: it starts empty and forgets everything when it quits.

- **Working on the core?** A change in it costs about 20 seconds before the app can use it. Only `make build` and a release optimize it once more as a whole, which takes minutes and changes nothing you would notice while you work.
- **Rust in another folder?** `git config nua.rust <folder>`, where the folder holds `rustup/` and `cargo/`. Finished builds of the core are then kept there and shared between checkouts.
- **Opening the package in Xcode** needs `make core` once before.
- **Use the commands here instead of a plain `swift build`.** They tell Swift not to look into your Keychain for a login while it loads Sparkle.

## How the layers fit

```
Nua            the app: windows, views, movements, menus
  NuaCore      tabs, groups, addresses, files on disk, import. No interface code
  NuaEngine    what the app needs from any web engine
    NuaWebKit    the same with WebKit
    NuaChromium  the same with our Chromium, through the bridge in chromium/
  NuaAssistant what the app needs from an AI
    core/             the AI part in Rust: talks to AI programs, and asks before they act
```

A layer never knows the one above it. `make check` fails when one reaches around that, for example when WebKit is used outside `NuaWebKit`.

| You want to change | Start in |
| --- | --- |
| What tabs, groups or split views do | `Sources/NuaCore`, with a test |
| How something looks or moves | `Sources/Nua`, in the folder of that part |
| Import from a browser | `Sources/NuaCore/Import` |
| Updates | `Sources/Nua/Updates` and [docs/releasing.md](docs/releasing.md) |
| What AI may do | `core/` and [docs/ai-core.md](docs/ai-core.md) |
| The website | `website/` |

## Test it

```sh
make test ONLY=RoutineTests   # while you work: only the part you change
make test                     # what your change touches, compared with origin/main
make test-all                 # everything, once, when your work is done
```

A fix comes with a test that fails without it. [docs/testing.md](docs/testing.md) says how tests are chosen, has one to copy for each kind, and shows how to take pictures of the app. **Never test with real browser data.** Working with an AI agent? It reads [AGENTS.md](AGENTS.md).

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
- **Never copy from GPL or AGPL projects,** although Nua itself is GPL. We could not offer that code under another license. That includes several browsers you may look at for ideas, and "translating" their code into Swift.
- Formats of files may be learned from documents and from files you made yourself.
- If an AI tool wrote a large part, say so, and check it as if it were your own.

## Rules of the code

- **Layers.** No WebKit type outside `NuaWebKit`. No interface code in `NuaCore`.
- **SwiftUI first.** Move a part to AppKit only when a measurement shows it is needed, and record that measurement.
- **Large surfaces move in `StageView`.** They take their final place once, and Core Animation plays the way there. SwiftUI draws what is inside them.
- **One way to AI.** The app talks to the core in `core/` and to nothing else. Every action of an AI passes the permission gate there. See [docs/ai-core.md](docs/ai-core.md).
- **One place for AI in the interface.** Everything that belongs to AI is wrapped in `AIItem`, so it is gone when AI is off. A test looks for what was forgotten.
- **Every text a person reads goes through `say("…")`**, in the core through `say!`, and is translated in each file of `Languages/`. Whole sentences, never put together from parts, with a sentence of their own for one and for several. Leave room for words that are a third longer. See [docs/languages.md](docs/languages.md). Never decide anything by what a text says.
- **Colors live in `Theme.swift`, corners in `Corner.swift`.**
- **A button in a corner has the same gap to both edges.** What stands below something else shares its left and right edge, also where the Mac always shows scroll bars. `CornerTests` measures it. A plain button has a soft fill and no border; borders are for fields, cards and Increase Contrast.
- **Springs live in `Motion.swift`.** Do not write durations or curves anywhere else.
- **Every animation can be interrupted.** It continues from where it is, at the speed it has. Nobody waits for an animation, and keyboard actions are close to instant.
- **Reduce Motion, Reduce Transparency, Increase Contrast and Differentiate Without Color** must keep working. Ask `DisplayNeeds.shared`, never the system, so tests and pictures can choose them.
- **Selection, group and split rules live in `NuaCore`.** Views only show the result, and every way to change something (pointer, keyboard, menu, VoiceOver) uses the same rule.
- **Something held never loses its view.** AppKit stops sending the mouse to a hidden view, so a page in the hand turns invisible instead.
- **Glass only for the sidebar**, because it also slides over the page. The tabs lie in front of it, never inside it. The command bar is blurred, everything else is solid.
- **Measure motion changes** with `make bench`, before and after, on the same Mac.
- **Count work, not only time.** Time depends on how busy the Mac is. `MovementTests` count which views are built and which surfaces are laid out during a movement, and fail when a change adds more. `python3 scripts/bench-report.py <run> --work` says which ones.
- **`withAnimation` reaches every surface that reads what changed**, and has it laid out on every frame. A surface with nothing to animate is made with `isCalm: true`. A list that does not change while its surroundings move goes into `Steady`.
- **An idle window does nothing.** No timer faster than a minute, and nothing that repeats for ever while nobody waits for it. `make idle` measures it.
