# Testing

[AGENTS.md](../AGENTS.md) says which test to run when. This page is about how it works, how to write a test, and what to do when one fails.

- [What there is](#what-there-is)
- [How tests are chosen](#how-tests-are-chosen)
- [What a run does](#what-a-run-does)
- [Write a test](#write-a-test)
- [Look at it](#look-at-it)
- [Measure it](#measure-it)
- [A test that fails now and then](#a-test-that-fails-now-and-then)
- [What was measured](#what-was-measured)
- [Where the ideas come from](#where-the-ideas-come-from)

## What there is

| Group | What it tests | How |
| --- | --- | --- |
| `rules` | Tabs, groups, addresses, files, import | `SelancarCore` alone, without the app |
| `window` | Everything a person can reach, names for VoiceOver, contrast, AI that is off, memory that is given back | The real window, with pages that show nothing |
| `movement` | How much is built and laid out while something moves | The real window, and it counts work instead of time |
| `ai` | Chats, approvals, routines, connectors, several windows and profiles, pages that give orders | The real window, WebKit, the core, and a pretend AI |
| `core` | The AI core: the gate, hostile pages, AI apps, connectors, routines. Its style and lint too | Rust, with a pretend browser and a pretend model |
| `engine` | Loading, typing, tabs, crashes | A built app, only by name |
| `updates` | A test app that updates itself, also with a wrong signature and with routines that go on after quitting. Only from the login session, such as Terminal | A built app, only by name |

`make test-all` runs all but the last two, with the style, the layers and the scripts. Tests of the installed AI apps are in `core`, and are skipped where an app is not installed.

## How tests are chosen

`make test` takes the files that differ from origin/main, with those not committed, and looks each up in [`scripts/testing/map.ini`](../scripts/testing/map.ini). The longest match counts. A changed test runs only its own group. **What is not in the map runs everything**, and so do `Package.swift`, the `Makefile`, the interface of the engine and the scripts for building and testing.

The map is a choice for quick work, so it may miss something far away. That is what one `make test-all` for each finished part is for.

**After a merge** no new full run is needed. `make test-all` keeps a hash of every file it passed with. When some of your work that is not on origin/main yet was in such a run, `make test` compares with that run and not with origin/main. So it chooses what came in, and what you changed to solve conflicts. Other versions of Swift, Rust, macOS or the AI apps, or no such run: it compares with origin/main as always.

The groups of `scripts/testing/map.ini` are files, so a new test file or a new folder in `Sources/` has to be added. The check for that runs with every `make test`.

## What a run does

1. Style of the changed files, the layers, and the scripts, side by side.
2. `rules`, which need only a small part of the build. When they fail, the app is not built.
3. Builds, one after the other, because two at once need too much memory.
4. The AI core and the window tests, side by side. Window tests run in as many processes as half the cores of the Mac, from three to six, one test at a time in each. The runner deals the files out by how long they took the last time, so that all end at about the same time. `SELANCAR_LANES` sets another number.
5. The files of `[in pairs]` in the map, two at a time: they count what is done while something moves, or film it. On a Mac with few cores one after the other.
6. The files of `[alone]`, with no other window test beside them: they measure how long something takes, or need the whole Mac.

**A display that sleeps.** macOS then has only empty pictures of all windows, whatever our code does. So the runner turns the display on and keeps it on while windows are tested. The screen may be locked and stays so. If it stays dark all the same, what is in `[awake]` in the map is left out, named at the end as "NOT RUN" with the command for later, and `make test-all` does not count as passed.

**The core is built in two ways.** Tests and `make dev` use one that is optimized but not once more as a whole at the end. `make build` and a release do that too. The tests of the core itself do not force every file onto the disk (`core/.cargo/config.toml`): on a Mac that empties the memory of the whole disk each time, and was most of their time. The app always does it.

**One screen.** A few processes run window tests at the same time, of one checkout or of several. Together they need about 350 MB each. Measurements and the engine check have the Mac for themselves. Another one waits up to 40 minutes and says for whom (`SELANCAR_TEST_WAIT` in seconds). macOS gives the place back when a process is gone, also after a crash.

**You go first.** Builds and tests run at a lower priority than the apps you use, and take half the jobs while another checkout builds (`scripts/gently.sh`). Window tests hardly compute and mostly wait for a moment, so they run at the usual one: at the priority of a build macOS lets a wait of 20 ms take 150 ms, which made them take twice as long. `make bench`, `idle`, `memory` and the app of `make dev` do not.

**Nothing hangs.** A window test ends after two minutes. Any other is ended, with all it started, when nothing was heard of it for three minutes.

**Nothing stays.** Each run has a temporary folder of its own for files, settings and chats, which is removed at the end. What a killed run left is removed by the next one. The pretend AI and the pages take a free port, and end with the test.

**A run that passed is remembered** by `make test-all`, for a hash of every file but words, the versions of Swift, Rust, macOS and the installed AI apps. The same code in another checkout counts too. `make test-all FORCE=1` runs it anyway. A run that failed, was only a part, or had files change meanwhile is never remembered.

Logs, pictures and the ten slowest tests of each process are in `.build/test/`.

## Write a test

Put it as low as it can be: a rule into `SelancarCore`, what the AI may do into `core/`, and only what needs a window into `Tests/SelancarTests`.

### A rule

```swift
import Testing

@testable import SelancarCore

struct TabPickerTests {
    @Test(arguments: [("boards", ["Boards"]), ("zzz", [])])
    func `a search looks at names`(query: String, found: [String]) {
        #expect(rows(tabs, query: query).map(\.title) == found)
    }
}
```

Several inputs for one rule are `arguments`, so each fails by itself. Time is a parameter: `sweep(olderThan:now:)`.

### A window with made-up tabs

`testWindow()`, `until` and `rest` are in `Tests/SelancarTests/AppTests.swift`. Everything with a window goes into `AppTests`, or it would run at the same time as the others.

```swift
import AppKit
import SelancarCore
import Testing

@testable import Selancar

extension AppTests {
    @Suite struct ExampleTests {
        private let shell: ShellModel, window: BrowserWindow

        init() { (shell, window) = testWindow() }

        @Test func `a tab opened with the keyboard is in view`() async throws {
            let id = shell.store.open(URL(string: "https://site.example/")!, from: .keyboard)
            await window.rest()
            #expect(shell.store.tabs.activeID == id)
        }
    }
}
```

`BlankPage` stands for a page: `store.models[id]?.page?.engine as? BlankPage` can be given a title, sound or unsent text.

### A pretend AI on a local page

```swift
init() {
    (shell, window) = testWindow(engine: WebKitEngine(), ai: .temporary(api: PretendAI.shared.api))
    shell.ai.set(.all)
}

@Test func `it answers`() async throws {
    try await PretendAI.shared.will(.say("Yes."))
    shell.ask("Is it?")
    try await until("the end") { shell.chat?.isRunning == false }
    #expect(shell.chat?.entries.last?.content == .answer("Yes."))
    await shell.profile.end()
}
```

`will(.call("click", ["element": "Buy"]), …)` makes it use tools, and `seen()` is everything it was sent. The pages of `Tools/demo/server.py` are at `PretendAI.shared.pages`: a shop, a form, a mail that gives orders.

### In the AI core

`core/tests/it/world.rs` is a pretend browser, person and model. `core/tests/it/routines.rs` has a clock you control:

```rust
let days = Days::new("2026-12-01T08:00").await;
days.add(daily(9 * 60)).await;
days.at("2026-12-01T09:00").await;
```

### Rules for all of them

- See it fail first. Take the fix out, run the test, put the fix back.
- One reason to fail. The name says what is true, not what is called.
- Wait for a condition. `seconds:` of `until` is only how long a broken test takes, so be generous. A fixed time is right in one case: to show that something does **not** happen. Say so beside it.
- Look out for a condition that is already true. Right after a second `shell.ask()`, `isRunning == false` still holds from the first answer. Wait for the new answer itself.
- `try #require` for what may be missing. A crash ends the process, and all tests after it do not run.
- `NewCards` gives every question AI asks the person once, also when its card stays in view for a moment.
- Close what you open: `finish()` in the AI tests, `prepareToQuit()` for a `WindowCenter`.
- Count work instead of time. Times depend on what else the Mac does.

## What the pointer does

`RealPointer` in `Tests/SelancarTests` takes the way of the real pointer: AppKit finds out what it is on. Use it for everything that lights up, has a name or changes the shape of the pointer. `Pointer` calls the views by itself and is only for tests about what a view does then. In the app `PointerLook` is the one place that decides what is below the pointer, and `KeyboardRing` when a ring shows. A new button needs nothing of its own for either.

## Look at it

The app can play steps and take a picture of itself. All steps are in `Sources/Selancar/Development/Rehearsal.swift`.

```sh
make demo &   # local test pages
make dev ARGS='--scratch --steps "open:http://127.0.0.1:8124;wait:1;shot:/tmp/page.png;quit"'
```

With options `make dev` makes an app of its own in `build/chromium-try`, without our certificate. An app that carries the certificate opens what the person keeps, so it takes no options, whoever starts it.

`film:<folder>` saves ten pictures a second of all windows of the app. Pictures and films also work without permission to record the screen and while it is locked, then without the menu bar.

`python3 Tools/demo/browsers.py <folder>` makes up browsers to import from, and `--browsers <folder>` points the app at them.

## Measure it

| Command | What |
| --- | --- |
| `make bench` | Every movement, frame by frame. Before and after a change, on the same Mac |
| `make typing` | Every letter in every input, with much made-up data. `ARGS=--busy` adds a page that loads and an AI that writes |
| `make idle` | What an idle window uses, about six minutes |
| `make memory` | What 100 sleeping tabs give back |

## A test that fails now and then

It is a bug, in the test or in the app. Run it alone, then its group. Look for a fixed time, for something left by the test before it, and for a value read before it is there. The usual cure is `until`.

If it cannot be found soon, the test goes into `[quarantine]` in `scripts/testing/map.ini`, with the reason and the date. It still runs and is still reported, but does not fail the run. Such a run is not remembered as passed. **The list is empty, and should stay that way.**

## What was measured

On 2026-12-23, on a Mac with 10 cores and 16 GB that other checkouts used too. So these are single runs and not a fair comparison.

| What | Time |
| --- | --- |
| One file of rules, after a change | 7 s |
| A mistake in a rule, until it is reported | 5 to 6 s |
| One changed line in a rule or a view, all of `make test` | 180 to 190 s |
| `make test-all`, 107 tests with a window, load 5 and 11 | 136 and 174 s |
| `make test-all`, 173 tests with a window, load 6 to 18 | 294 to 656 s, with waiting for the screen |
| `make test-all` for code that passed | 0.5 s |
| Before all this: only the 107 tests with a window, without building and without the core | 127 s |

Sixteen mistakes were put into the code, one at a time. `make test` caught fourteen. The other two changed nothing that a person or a measurement could notice, and `make test-all` did not see them either. One of the fourteen, "place order" no longer being an important click, was caught only after a test for it was added.

On 2026-12-24 all 307 tests with a window, on the same Mac, load 4 to 15:

| What | Time |
| --- | --- |
| One process, at the priority of a build | 1088 s |
| One process, at the usual priority | 545 s |
| Three processes, then those that measure | 216 s |

On 2026-12-26 on the same Mac, which nobody else used:

| What | Before | After |
| --- | --- | --- |
| All tests of the core | 66 s | 22 s, most of it real AI apps that start |
| A changed line in the core, until the app can use it | about 170 s | 19 s |
| 818 tests with a window, three processes against five, and those that count work two at a time | 542 s | about 370 s |
| Everything `make test` can choose, with building. The screen was locked, so without films and drags | 1102 s | 419 s |

## On GitHub

[`ci.yml`](../.github/workflows/ci.yml) runs for every push to main and every pull request, on free Macs and Linux only.

- **What a change cannot touch is skipped**, by the same map as `make test`. Compared with the last run on main that passed, not with the last push.
- **Texts, scripts and layers** run on Linux, which is there in seconds and tells most mistakes within a minute.
- **All that needs a Mac is one job on one Mac**: style, rules, the core, building, and all tests with a window. All repositories of an account share its few free Macs, and on 2026-12-26 each job waited 10 to 60 minutes for one, whatever Mac it asked for. Six jobs, the last three after the first, took over two hours and worked for 11 minutes each at most. A failure does not stop the steps after it, so one wait tells everything.
- **With macOS 26 and its Xcode**, not `xcode-27`: GitHub gave up on four of nine such jobs, because it had no Mac for them for half an hour. The Mac you work on has Xcode 27, so both are tried. What only macOS 27 has stands behind `#if compiler(>=6.4)`.
- **When GitHub has no Mac** it gives the job up without starting it. [`no-mac.yml`](../.github/workflows/no-mac.yml) then asks again, up to seven times. It never repeats a job that began, so a test that fails stays failed.
- **The core stays on a Mac**, although Rust runs on Linux: it uses the sandbox, the signatures and the archives of macOS, and its tests look at exactly those.
- **Only main writes the caches**, of the finished core and of Rust. Pull requests read them. The app is compiled anew each time, in about 8 minutes: Swift 6.3 has no cache for it. Its newer build system has one, but cannot build this package, because a part and a product are both called Selancar (tried on 2026-12-26).
- **What a hanging test was doing** is in the logs as `…-hangs.txt`, and the picture in which something flashed as `film-….png`.
- Its Macs have three cores, a screen 1024 points wide, and ask for less motion and transparency. Tests set what they need themselves (`DisplayNeeds`), so none may read it from the Mac.

## Where the ideas come from

Only ideas were taken, no code.

- [Swift Testing](https://github.com/swiftlang/swift-testing/tree/main/Sources/Testing/Testing.docc): time limits, one test at a time only where something is shared, arguments instead of loops, and its event stream as what the runner reads.
- [cargo-nextest](https://nexte.st): say which test is slow or hangs and end it with everything it started. Its retries were left out on purpose, because they hide a flaky test.
- [Firefox](https://github.com/mozilla-firefox/firefox/blob/main/AGENTS.md): `mach test --auto` chooses by what changed, and long output goes to a file instead of being run twice.
- [Chromium](https://github.com/chromium/chromium/blob/main/docs/testing/on_disabling_tests.md): a test that is switched off needs a reason and somebody who brings it back.
- [Servo](https://github.com/servo/servo/blob/main/Cargo.toml): a profile of its own for every day, between a debug build and what is published.
- [Zed](https://github.com/zed-industries/zed/blob/main/.config/nextest.toml): the longest tests begin first.
- [DuckDuckGo for Mac](https://github.com/duckduckgo/apple-browsers): building and testing in one job, and a cache that only main writes. Its retries were left out, for the same reason as above.
- [Ladybird](https://github.com/LadybirdBrowser/ladybird): a cache of finished builds, and what needs no Mac runs on Linux.
- [Ghostty](https://github.com/ghostty-org/ghostty/blob/main/AGENTS.md) and [CodexBar](https://github.com/steipete/CodexBar/blob/main/AGENTS.md): a short AGENTS.md with commands first, and one test by name while working.
