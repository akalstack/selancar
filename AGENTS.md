# For AI agents working on Nua

A browser for Mac with Apple silicon: Swift, SwiftUI and AppKit, an AI core in Rust in `core/`, and our own Chromium in `chromium/`. [CONTRIBUTING.md](CONTRIBUTING.md) has the rules of the code, [docs/decisions.md](docs/decisions.md) what was decided and why, [docs/roadmap.md](docs/roadmap.md) what is open, and [docs/README.md](docs/README.md) leads to the rest.

## Layers

`Sources/Nua` (windows, views, movements) uses `NuaCore` (tabs, groups, files, import, without any interface), `NuaEngine` (what a web engine must do; `NuaWebKit` and `NuaChromium` do it) and the AI core. A layer never knows the one above it, and `make test` fails when one does.

## Which test when

| When | Run |
| --- | --- |
| While you work on something | `make test ONLY=RoutineTests` |
| A small fix is done | `make test`, then push |
| A whole part is done, once, before its push | `make test-all` |
| After a merge or a rebase | `make check`, `make lint` and `make test` |
| Nothing changed since it passed | Nothing. `make test-all` says so by itself |

- `ONLY` takes a file (`RoutineTests`), a part of a test's name (`"TabsAndSplitTests/a page moves"`), a Rust module (`hostile`, `gate`) or a group: `rules`, `window`, `movement`, `ai`, `core`. Several go in one run with commas between them.
- `make test` compares with origin/main, with files that are not committed, and says which groups it chose and why. When a full run already had your work, it compares with that run instead. `make test PLAN=1` only says it. If you doubt its choice, correct `scripts/testing/map.ini`.
- **Do not run everything again and again.** After a failure, fix it, run the line that begins with `again:`, and only then go on.
- **A merge needs no new full run.** `make test` then runs what came in and what you changed to solve conflicts, and the rest has passed.
- `make test` ends with "Not tested here" when a change also needs a built app: `make test ONLY=engine` or `ONLY=updates`.
- Words only (`.md`, `docs/`, `website/`) need no tests.
- **What needs a Mac is tested on this Mac, for now.** GitHub only checks texts, scripts and layers for a push, on Linux. Its green mark says nothing about the app: `make test` and `make test-all` do.

## Texts

Every text a person reads or hears goes through `say("Open \(site)?")`, in the core `say!`, and gets its translation in every file of `Languages/` in the same change. Whole sentences, never glued together. What only an AI, a page or a log reads stays plain English. `make check` fails when something is missing. [docs/languages.md](docs/languages.md) has the words to use in Indonesian and how to add a language.

## Reading the result

One line for each group. After a failure: the test, its file and line, what was expected and found, how to run only that again, and where the log and a picture of the window are. Look at the picture. Everything else is in `.build/test/`, so there is no reason to pipe the output through `grep` or `tail`, or to run something twice to see more.

- "waiting for the screen": other checkouts run window tests, or one measures. Let it wait.
- "NOT RUN, because the display stays dark": not a failure, but not tested either. Say so, and run the line below it when the display is on. A locked screen is fine.
- "macOS does not know who is logged in": the Mac needs a restart. It is not your change. Say so, do not work around it.
- The last lines name every failure again. "On the person's screen appeared …" means that a test bothered the person: find out which, it is a bug.
- A test that fails now and then is broken. Find out why. Never run it again until it happens to pass.

## Writing a test

[docs/testing.md](docs/testing.md) has one to copy for each kind.

- **A fix begins with a test that fails** without it. See it fail.
- **Test what a person or a caller sees**, not how the code does it. A test that repeats the code proves nothing.
- **One reason to fail**, and the name is a sentence that says what is true: `` `a pinned tab stays when it is closed` ``.
- **Put it as low as it can be.** A rule belongs into `NuaCore`, where a test takes a millisecond. Only what needs a window gets one.
- **Wait for a condition, never for a time**: `try await until("the answer") { … }`, `await window.rest()`.
- **`try #require`, never `!` or `[0]` on what may be missing.** A crash ends all tests that come after.
- **Made-up data only**, no real network. Pages come from `PretendAI.shared.pages`, an AI from `PretendAI`, times from a parameter.
- **A test that measures time or counts work** goes into `[alone]` in `scripts/testing/map.ini`. All others run beside each other, so they must not depend on how quick the Mac is.
- A new test file goes into `scripts/testing/map.ini`, and so does a new source folder. `make test` fails until it does.

## When to look with your own eyes

Tests do not see that something is ugly. After a change to how something looks or moves, take a picture in the light and the dark theme, see [Look at it](docs/testing.md#look-at-it), and measure movements with `make bench` before and after.

## The name

The browser was called Selancar until 0.1.2. Everything is called Nua now, but names that are saved on people's Macs or known to others stay, or somebody loses tabs, passwords or a connected app. They are in `OldName.swift`, `old_name.rs` and `old_name.h`. `make check` fails when the old name stands anywhere else. [docs/name.md](docs/name.md) says what would be lost. A new name that gets saved is written out as text, never made from the name of a type or a module.

## Never

- Weaken, skip or delete a test to get green. If a test is wrong, say why in the commit.
- Read real data: browsers, passwords, chats, the Keychain. `python3 Tools/demo/browsers.py <folder>` makes up browsers.
- Let a test show anything on this Mac, see [Nobody notices a run](docs/testing.md#nobody-notices-a-run). `make test-screen` does, so ask the person first.
- Start the app with the person's data. It begins empty when a script or an AI starts it. Never work around that, and still say `--scratch`.
- Run a plain `swift test` or `swift build`. They can ask the Keychain, and nothing keeps two window tests apart.
- Say that something passes that you did not run.
- Copy code from GPL or AGPL projects.
- Publish a build or a release, spend money, or write to others in the owner's name.
- Commit anything private. The repository is public since 2026-12-24, so every push can be read by everybody at once: no keys, real names, accounts, addresses or pictures of real data.
