# Selancar

The calm browser that works with your own AI. Free, open source. For Mac, by akalstack.

Selancar (se-lan-char), Indonesian for surfing.

Selancar is at an early stage. The native interface, the everyday browser and the chat with a real AI work. It browses real sites with Selancar's own build of Chromium ([findings](docs/stage-0b-findings.md)), or, without that build, with the engine that comes with macOS. The [complete plan](docs/PLAN.md) says what comes when, and the findings of [Stage 0A](docs/stage-0a-findings.md), [Stage 0C](docs/stage-0c-findings.md), [Stage 1](docs/stage-1-findings.md), [Stage 2](docs/stage-2-findings.md) and [Stage 3](docs/stage-3-findings.md) say what works, what was measured and what was not tested.

**Not ready for daily use.** It is young, and much will still change. AI answers with Claude Code, Codex or OpenCode if they are installed, or with a local model or API you add in Settings. Large added models work through [OpenCode](https://github.com/anomalyco/opencode) (MIT license), which Selancar can fetch after you click.

## Run it

You need a Mac with Apple silicon, macOS 14 or later, Xcode with Swift 6.2 or later, and Rust 1.98 or later for the AI part ([rustup.rs](https://rustup.rs)). Intel may follow.

```sh
git clone git@github.com:akalstack/selancar.git
cd selancar
make dev
```

`make dev` builds from source and starts the app. The first build takes a few minutes, most of it for the AI part. After that only what changed is built. Open a page straight away with `make dev ARGS="https://example.com"`.

With a finished build of our Chromium in `CHROMIUM_ROOT`, the app runs on it. The first build takes hours, so `make dev` never starts that by itself. It only builds small changes to it: see [docs/chromium.md](docs/chromium.md). Without one, pages show with WebKit, which comes with macOS, and `make dev` says so. `make dev ARGS="--webkit"` always uses that.

| Command | What it does |
| --- | --- |
| `make dev` | Build from source and run |
| `make build` | Build `build/Selancar.app` for Apple silicon |
| `make test` | Test what your change touches ([more](docs/testing.md)) |
| `make test-all` | Test everything, once when a part of the work is done |
| `make check` | Compile, and check that the layers stay apart |
| `make lint`, `make format` | Check or fix the code style |
| `make bench` | Play every movement and measure the frame timing |
| `make memory` | Measure how much memory 100 sleeping tabs give back |
| `make try-update` | Update a test app from a server on this Mac, also with a wrong signature and a broken download |
| `make release` | Practice a release: dmg and feed, without an account ([more](docs/releasing.md)) |
| `make demo` | Serve local test pages |
| `make clean` | Remove everything that was built |

The app is not signed by a registered developer. Build it on the Mac you run it on, and macOS opens it without questions. It does not look for updates: get the newest code and build again.

`make bench` records the app's window, so macOS asks to allow Screen Recording for your terminal.

## Shortcuts

| Keys | Action |
| --- | --- |
| Cmd+T | New tab |
| Cmd+L | Edit the current address |
| Cmd+Shift+P | Commands |
| Cmd+W, Cmd+Shift+T | Close tab, reopen it |
| Cmd+1 to Cmd+8, Cmd+9 | Go to a tab, go to the last one |
| Ctrl+Tab, Ctrl+Shift+Tab | Next, previous tab |
| Shift+click, Cmd+click | Select several tabs |
| Shift+click on a link | Look at it over the page. Cmd+Return keeps it as a tab, Escape closes it |
| Cmd+Option+T | Go to the tab list. Then arrows, Shift, Space, Return, Delete and Escape |
| Ctrl+Cmd+Up, Ctrl+Cmd+Down | Move the tab |
| Ctrl+Cmd+G | New group with the tab or the selected tabs |
| Ctrl+Cmd+Shift+F | Fold or open the group |
| Cmd+Option+\ | Open side by side |
| Ctrl+Cmd+Option+arrows | Move the page in split view |
| Ctrl+Cmd+=, Ctrl+Cmd+-, Ctrl+Cmd+0 | Page wider, narrower, all equal |
| Cmd+Shift+D | Pin or unpin the tab |
| Cmd+S | Show or hide the sidebar |
| Cmd+E | Open or close the AI panel |
| Cmd+[ and Cmd+], Cmd+R | Back and forward, reload |
| Cmd+Shift+C | Copy the address |
| Cmd+N, Cmd+Shift+N | New window, new private window |
| Cmd+F, Cmd+G | Find in page, next place |
| Cmd+D, Cmd+Option+B | Bookmark the page, show bookmarks |
| Cmd+Y, Cmd+Shift+J | History, downloads |
| Cmd+=, Cmd+-, Cmd+0 | Zoom, which each site remembers |
| Cmd+Option+M | Slow motion, to look closely at an animation |

Every key can be changed in **Settings > Shortcuts**.

## How it is put together

| Folder | What is in it |
| --- | --- |
| `Sources/SelancarCore` | Tabs, addresses, the command bar's results and the window's geometry. No interface code, covered by unit tests |
| `Sources/SelancarEngine` | The protocol every web engine must follow |
| `Sources/SelancarWebKit` | The WebKit engine, for working without a Chromium build. The only place that may import WebKit |
| `Sources/SelancarChromium` | The Chromium engine. The only place that may use the bridge |
| `chromium` | The bridge's C++ side, our patches to Chromium and its build settings |
| `Sources/SelancarAssistant` | The protocol an AI must follow, and the demo that pretends to be one |
| `Sources/Selancar` | The app, in SwiftUI. AppKit is used for the window, for the large surfaces that move, and for text that is typed or streamed |
| `website` | The website, online at [selancar.akalstack.com](https://selancar.akalstack.com) |
| `Tools` | The frame meter and the local test pages |

Every spring is in one file, `Sources/Selancar/Motion/Motion.swift`.

**Why a Swift package and not an Xcode project?** A package is a short text file that people can read and review, and it builds with one command, without opening Xcode. It has no project file to generate or to cause merge conflicts. The cost is a small script, `scripts/build.sh`, that puts the app bundle together and joins the two architectures. You can still open the folder in Xcode.

**Why macOS 14?** It is the first version with the SwiftUI features the motion depends on: springs that take over the speed of a drag, and precise observation, so only what changed is drawn again.

## Contributing

Sites that open with Protected playback are in [lists/protected-playback.json](lists/protected-playback.json). A site gets in with [this form](https://github.com/akalstack/selancar/issues/new?template=protected_site.yml): under `sites` once somebody saw it play, under `offers` with a source that says its videos are protected.

Bug reports and feedback on how the motion feels are welcome. Outside code cannot be accepted yet: [CONTRIBUTING.md](CONTRIBUTING.md) explains why. Please report security problems [privately](SECURITY.md).

## Inspired by

Selancar learned from browsers we like: [Dia](https://www.diabrowser.com) for its calm window and for AI beside the page, [Safari](https://www.apple.com/safari/) for its few buttons and its feeling of belonging on the Mac, and [Chrome](https://www.google.com/chrome/) for tabs that simply work. We took ideas from them, not their code, icons or artwork. Selancar is not connected with or endorsed by any of them.

## License

[GPL-3.0](LICENSE). The code may be copied under that license. The Selancar name may not be used for other products.

The titles of setup use [Plus Jakarta Sans](https://github.com/tokotype/PlusJakartaSans), under the [SIL Open Font License](Resources/Fonts/PlusJakartaSans-OFL.txt). Updates use [Sparkle](https://sparkle-project.org), under the MIT license. How to talk to Apple Passwords was learned from [icloud-passwords-firefox](https://github.com/au2001/icloud-passwords-firefox) (Apache-2.0) and apwlib (MIT); the code is our own. The Gallery checks its list with [ed25519-dalek](https://github.com/dalek-cryptography/curve25519-dalek), under the BSD 3-Clause license.
