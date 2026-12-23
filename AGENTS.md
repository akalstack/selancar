# For AI agents working on Selancar

A browser for Mac with Apple silicon: Swift, SwiftUI and AppKit, an AI core in Rust in `core/`, and our own Chromium in `chromium/`. [CONTRIBUTING.md](CONTRIBUTING.md) has the rules of the code, [docs/PLAN.md](docs/PLAN.md) the plan, [docs/DEFERRED.md](docs/DEFERRED.md) what waits for the owner.

## Layers

`Sources/Selancar` (windows, views, movements) uses `SelancarCore` (tabs, groups, files, import, without any interface), `SelancarEngine` (what a web engine must do; `SelancarWebKit` and `SelancarChromium` do it) and the AI core. A layer never knows the one above it, and `make test` fails when one does.

## Which test when

| When | Run |
| --- | --- |
| While you work on something | `make test ONLY=RoutineTests` |
| That part is done | `make test` |
| Before a push, once, on the exact code | `make test-all` |
| Nothing changed since it passed | Nothing. `make test-all` says so by itself |

- `ONLY` takes a file (`RoutineTests`), a part of a test's name (`"TabsAndSplitTests/a page moves"`), a Rust module (`hostile`, `gate`) or a group: `rules`, `window`, `movement`, `ai`, `core`. Several go in one run with commas between them.
- `make test` compares with origin/main, with files that are not committed, and says which groups it chose and why. `make test PLAN=1` only says it. If you doubt its choice, correct `scripts/testing/map.ini`.
- **Do not run everything again and again.** After a failure, fix it, run the line that begins with `again:`, and only then go on.
- After a merge the code is another one, so `make test-all` once more before the push.
- `make test` ends with "Not tested here" when a change also needs a built app: `make test ONLY=engine` or `ONLY=updates`.
- Words only (`.md`, `docs/`, `website/`) need no tests.

## Reading the result

One line for each group. After a failure: the test, its file and line, what was expected and found, how to run only that again, and where the log and a picture of the window are. Look at the picture. Everything else is in `.build/test/`, so there is no reason to pipe the output through `grep` or `tail`, or to run something twice to see more.

- "waiting for the screen": two other checkouts run window tests, or one measures. Let it wait.
- "macOS does not know who is logged in": the Mac needs a restart. It is not your change. Say so, do not work around it.
- A test that fails now and then is broken. Find out why. Never run it again until it happens to pass.

## Writing a test

[docs/testing.md](docs/testing.md) has one to copy for each kind.

- **A fix begins with a test that fails** without it. See it fail.
- **Test what a person or a caller sees**, not how the code does it. A test that repeats the code proves nothing.
- **One reason to fail**, and the name is a sentence that says what is true: `` `a pinned tab stays when it is closed` ``.
- **Put it as low as it can be.** A rule belongs into `SelancarCore`, where a test takes a millisecond. Only what needs a window gets one.
- **Wait for a condition, never for a time**: `try await until("the answer") { … }`, `await window.rest()`.
- **`try #require`, never `!` or `[0]` on what may be missing.** A crash ends all tests that come after.
- **Made-up data only**, no real network. Pages come from `PretendAI.shared.pages`, an AI from `PretendAI`, times from a parameter.
- A new test file goes into `scripts/testing/map.ini`, and so does a new source folder. `make test` fails until it does.

## When to look with your own eyes

Tests do not see that something is ugly. After a change to how something looks or moves, take a picture in the light and the dark theme, see [Look at it](docs/testing.md#look-at-it), and measure movements with `make bench` before and after.

## Never

- Weaken, skip or delete a test to get green. If a test is wrong, say why in the commit.
- Read real data: browsers, passwords, chats, the Keychain. `python3 Tools/demo/browsers.py <folder>` makes up browsers.
- Run a plain `swift test` or `swift build`. They can ask the Keychain, and nothing keeps two window tests apart.
- Say that something passes that you did not run.
- Copy code from GPL or AGPL projects.
- Make the repository or a build public, spend money, or write to others in the owner's name.
