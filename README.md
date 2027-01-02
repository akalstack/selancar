<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="design/logo/nua/lockup/horizontal-on-dark.svg">
    <img src="design/logo/nua/lockup/horizontal-color.svg" alt="Nua" height="72">
  </picture>
</p>

<p align="center">The calm browser that works with your own AI. Free, open source, for the Mac.</p>

<p align="center">
  <a href="https://selancar-downloads.akalstack.com/Nua-0.2.0-arm64.dmg"><b>Download 0.2.0 for Mac</b></a>
  &nbsp;·&nbsp; <a href="https://nua.akalstack.com">Website</a>
  &nbsp;·&nbsp; <a href="CHANGELOG.md">What is new</a>
</p>

<p align="center"><sub>A beta, for Macs with Apple silicon and macOS 14 or later. 175 MB.</sub></p>

<p>
<picture>
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="website/images/task-card-dark-close.webp">
  <source media="(max-width: 600px)" srcset="website/images/task-card-light-close.webp">
  <source media="(prefers-color-scheme: dark)" srcset="website/images/task-card-dark-2x.webp">
  <img src="docs/images/task-card-light.webp" alt="AI filled in a form for a surf lesson. Before it sends the booking, Nua shows what is in it and asks: Buy, Change or Don't buy.">
</picture>
</p>

## What it does

**Your own AI.** Nua sells no AI. It works with Claude Code, Codex, OpenCode, Muse, Grok Build and Antigravity, with an API key, or with a model that stays on your Mac. Ask about the page you read, or hand over a task. You can also turn all of it off, and the rest is still a whole browser.

**It asks before it matters.** AI works in tabs of its own while you go on. Before it buys, sends or deletes something, Nua shows you what is about to happen and waits for your yes. You can give it full access for one task, but buying, signing in and deleting an account always ask. AI can sign in for you without ever seeing your password.

**Replay.** Afterwards you can go through the task step by step, and see what was clicked and typed. Private fields are covered before a picture is kept.

**Tabs that stay tidy.** In the sidebar or on top, with groups, pinned tabs and up to four pages side by side. Tabs you have not used for a while sleep. Bookmarks, history and open tabs come along from Chrome, Safari, Firefox, Arc, Dia and others.

<p>
<picture>
  <source media="(max-width: 600px) and (prefers-color-scheme: dark)" srcset="website/images/split-dark-small.webp">
  <source media="(max-width: 600px)" srcset="website/images/split-light-small.webp">
  <source media="(prefers-color-scheme: dark)" srcset="website/images/split-dark-2x.webp">
  <img src="docs/images/split-light.webp" alt="Two pages side by side in one window, with tabs and a tab group in the sidebar.">
</picture>
</p>

**Themes.** A theme changes the whole window: colors, letters, corners and the picture behind a new tab. Take a ready one, or make your own from a photo or a few words.

**Private.** No tracking, no usage statistics and no automatic crash reports. History, bookmarks and chats are files on your Mac. Ads and trackers are blocked. An online AI gets your question and the pages it works with, a model on your Mac keeps them there. The [privacy page](https://nua.akalstack.com/privacy) names every connection Nua makes.

There is more: skills, macros, routines, extensions from the Chrome Web Store, and [`nua` for the terminal](docs/command.md).

## What does not work yet

Nua is young. Keep your other browser for banking.

- **Apple Passwords** does not work until Apple allows it. Nua saves, fills in and imports passwords itself.
- **Languages:** English and Indonesian.
- **No Intel Macs, Windows, Linux or phones.**

The [roadmap](docs/roadmap.md) says what may come next. If something feels wrong, [tell us](https://github.com/akalstack/nua/issues/new/choose).

## Build it

You need a Mac with Apple silicon, macOS 14 or later, Xcode with Swift 6.2 or later, and [Rust](https://rustup.rs) 1.98 or later.

```sh
git clone https://github.com/akalstack/nua.git
cd nua
make dev
```

The first build takes a few minutes. You need no Apple Developer account. Pages show with WebKit, which comes with macOS, until you [build our Chromium](docs/chromium.md). That takes hours, and what depends on it, such as extensions, is missing without it. `make help` lists all commands.

| Folder | What is in it |
| --- | --- |
| `Sources/Nua` | The app, in SwiftUI and AppKit |
| `Sources/NuaCore` | Tabs, groups, addresses, import. No interface |
| `Sources/NuaEngine`, `NuaWebKit`, `NuaChromium` | What the app needs from a web engine, and the two that do it |
| `core` | The AI part, in Rust. Every action of an AI passes its permission gate |
| `chromium` | Our bridge to Chromium, and our patches |
| `gallery` | Skills, connectors and themes of the Gallery |
| `website` | [nua.akalstack.com](https://nua.akalstack.com) |
| `docs` | [How things work, and why](docs/README.md) |

## Help

Bug reports, ideas and feedback on how the motion feels are very welcome. Code from outside cannot be accepted yet: [CONTRIBUTING.md](CONTRIBUTING.md) says why. Please report security problems [privately](SECURITY.md).

## License

[GPL-3.0](LICENSE). The code may be copied under that license. The Nua name may not be used for other products.

Nua is built on [Chromium](https://www.chromium.org/Home/). Updates use [Sparkle](https://sparkle-project.org) (MIT). Large titles use [Plus Jakarta Sans](https://github.com/tokotype/PlusJakartaSans) ([SIL Open Font License](Resources/Fonts/PlusJakartaSans-OFL.txt)). How to talk to Apple Passwords was learned from [icloud-passwords-firefox](https://github.com/au2001/icloud-passwords-firefox) (Apache-2.0) and apwlib (MIT); the code is our own. The licenses of the AI part are in [AI-core-LICENSES.txt](Resources/AI-core-LICENSES.txt).

Nua learned from browsers we like, above all [Dia](https://www.diabrowser.com), Safari and Chrome. We took ideas from them, not code, icons or artwork, and Nua is not connected with any of them.

<sub>Nua, said "NOO-ah", is Irish for "new". It was called Selancar until version 0.1.2, and [a few names](docs/name.md) still say so.</sub>
