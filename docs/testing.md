# Testing

[AGENTS.md](../AGENTS.md) says which test to run when. This page is about how it works, how to write a test, and what to do when one fails.

- [What there is](#what-there-is)
- [How tests are chosen](#how-tests-are-chosen)
- [What a run does](#what-a-run-does)
- [Nobody notices a run](#nobody-notices-a-run)
- [Write a test](#write-a-test)
- [Look at it](#look-at-it)
- [Measure it](#measure-it)
- [A test that fails now and then](#a-test-that-fails-now-and-then)
- [How long it takes](#how-long-it-takes) and [on GitHub](#on-github)

## What there is

| Group | What it tests | How |
| --- | --- | --- |
| `rules` | Tabs, groups, addresses, files, import | `NuaCore` alone, without the app |
| `window` | Everything a person can reach, names for VoiceOver, contrast, AI that is off, memory that is given back | The real window, with pages that show nothing |
| `movement` | How much is built and laid out while something moves | The real window, and it counts work instead of time |
| `ai` | Chats, approvals, routines, connectors, several windows and profiles, pages that give orders | The real window, WebKit, the core, and a pretend AI |
| `core` | The AI core: the gate, hostile pages, AI apps, connectors, routines. Its style and lint too | Rust, with a pretend browser and a pretend model |
| `engine` | Loading, typing, tabs, crashes, AI on real pages. Up to four apps share the parts, see `[engine]` in the map. What measures or needs an even pace comes after them, alone | A built app, only by name |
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
4. The AI core and the window tests, side by side. Window tests wait most of the time, so there is a process for each core but one, from six to nine, with one test at a time in each. Up to three of them first get the files of `[in pairs]` in the map, which film something or count what is done while it moves, so never more than three films at once, and then take part in the rest. The runner deals the files out by how long they took the last time, so that all end at about the same time. Long films are in several files, because a file is never divided. `NUA_LANES` sets another number of processes.
5. The files of `[alone]`, with no other window test beside them: they measure how long something takes, or need the whole Mac.

**Waiting is what costs time**, not computing. So the fades of a test window take a twentieth of their usual time. A test about a fade or a movement sets `shell.motion.override(.full)`, and all plays as it does for a person.

**A display that sleeps.** macOS then has only empty pictures of all windows, whatever our code does. So the runner turns the display on and keeps it on while windows are tested. The screen may be locked and stays so. If it stays dark all the same, what is in `[awake]` in the map is left out, named at the end as "NOT RUN" with the command for later, and `make test-all` does not count as passed.

**The core is built in two ways.** Tests and `make dev` use one that is optimized but not once more as a whole at the end. `make build` and a release do that too. The tests of the core itself do not force every file onto the disk (`core/.cargo/config.toml`): on a Mac that empties the memory of the whole disk each time, and was most of their time. The app always does it.

**One screen.** A few processes run window tests at the same time, of one checkout or of several. Together they need about 350 MB each. Measurements and the engine check have the Mac for themselves. Another one waits up to 40 minutes and says for whom (`NUA_TEST_WAIT` in seconds). macOS gives the place back when a process is gone, also after a crash.

**You go first.** Builds and tests run at a lower priority than the apps you use, and take half the jobs while another checkout builds (`scripts/gently.sh`). Window tests hardly compute and mostly wait for a moment, so they run at the usual one: at the priority of a build macOS lets a wait of 20 ms take 150 ms, which made them take twice as long. `make bench`, `idle`, `memory` and the app of `make dev` do not.

**Nothing hangs.** A window test ends after two minutes. Any other is ended, with all it started, when nothing was heard of it for three minutes. A part of the engine check has five minutes. Then the app writes down what its threads were doing and ends, and the runner starts it again for the parts that are left. The same happens after a crash, so one bad part never hides the others.

**Nothing stays.** Each program of a run has a temporary folder of its own (`DIRHELPER_USER_DIR_SUFFIX`, because macOS ignores `TMPDIR`). At the end everything that still works in it is ended and the folder is removed, also after a failure or Ctrl+C. What a killed run left is removed by the next one.

**Room.** With less than 5 GB free on a disk nothing starts. A further app for the engine check starts only while there are 3 GB of free memory. One always runs.

**The end tells everything.** The last lines are the slowest tests, and every failure with a number, also in `.build/test/failures.txt`. The command fails when there is one. Read the end, and never only that it ended: `| tail` takes the exit code away. The pretend AI and the pages take a free port, and end with the test.

**A run that passed is remembered** by `make test-all`, for a hash of every file but words, the versions of Swift, Rust, macOS and the installed AI apps. The same code in another checkout counts too. `make test-all FORCE=1` runs it anyway. A run that failed, was only a part, or had files change meanwhile is never remembered.

**One part of the engine check** is `make test ONLY=engine/peek`, and several in one start are `ONLY=engine/peek+links`. The parts of one start share one window, so a part begins with what the ones before it left open. The runner starts the servers a part needs and ends them with it.

Logs, pictures and the ten slowest tests of each process are in `.build/test/`.

## Nobody notices a run

Somebody works on this Mac while tests run. Nothing of them may appear, sound, or take the front, the keyboard or the clipboard. [`HandsOff`](../Sources/Nua/Development/HandsOff.swift) sees to that for window tests, the engine check and `--steps`, at the places in macOS that everything goes through, so it also holds for Chromium:

| What | In a run |
| --- | --- |
| Windows, menus, panels | Behind the picture of the desktop, without clicks. Never in front, no full screen |
| Dock, menu bar | No icon |
| Clipboard | One of the run. The person's is never read or changed |
| Sounds and voices | None |
| Links, Finder, other apps, default browser | Not opened, and noted in `HandsOff.opened` |
| Questions of Nua, panels for files | Refused at once, and the test or check fails. One that is about a question sets `HandsOff.answer` |
| Touch ID, notifications | Refused, or not sent |
| Keychain | Pretend keys, see `LaunchOptions.usesPretendKeychain` |
| A crash | Prints where it was and ends, without "quit unexpectedly" |

**The runner looks at the screen meanwhile.** A message of macOS, or a window of ours that is in front, fails the run and names the check that was at it.

**What needs the real screen has a command of its own**: `make test-screen` for full screen and for a site as an app in the Dock. `make bench`, `make typing` and `make test ONLY=updates` show windows too, and `ONLY=engine/cast` may make macOS ask about the network. Nothing else runs these. Tell the person first.

Rules for a new check:

- **What a person does is checked in a real tab of Nua, with the real control**: the pointer on the button, the key of the shortcut. `element.click()` in a script, `page.engine.load` or a window that Chromium draws by itself prove something else, and have missed a crash.
- **Something new that macOS could ask or show** gets a stand-in in `HandsOff` first.
- **What macOS loads for Nua through a proxy** (`URLSession`) takes `NoProxyQuestions` as its delegate, or macOS asks the person for the password.
- **`page` and `page(of:)`** never end the run. A page that is missing fails that one check.

## Write a test

Put it as low as it can be: a rule into `NuaCore`, what the AI may do into `core/`, and only what needs a window into `Tests/NuaTests`.

### A rule

```swift
import Testing

@testable import NuaCore

struct TabPickerTests {
    @Test(arguments: [("boards", ["Boards"]), ("zzz", [])])
    func `a search looks at names`(query: String, found: [String]) {
        #expect(rows(tabs, query: query).map(\.title) == found)
    }
}
```

Several inputs for one rule are `arguments`, so each fails by itself. Time is a parameter: `sweep(olderThan:now:)`.

### A window with made-up tabs

`testWindow()`, `until` and `rest` are in `Tests/NuaTests/AppTests.swift`. Everything with a window goes into `AppTests`, or it would run at the same time as the others.

```swift
import AppKit
import NuaCore
import Testing

@testable import Nua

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

A sheet, a card or a small window over the page goes into `Dialog` in `DialogTests.swift`, with a short and a long content. That test opens it as the app does, in a large and in the smallest window, in English and Indonesian, and finds what is cut. macOS sizes each kind in another way, so `fittingSize` alone proves nothing.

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

`RealPointer` in `Tests/NuaTests` takes the way of the real pointer: AppKit finds out what it is on. Use it for everything that lights up, has a name or changes the shape of the pointer. `Pointer` calls the views by itself and is only for tests about what a view does then. In the app `PointerLook` is the one place that decides what is below the pointer, and `KeyboardRing` when a ring shows. A new button needs nothing of its own for either.

## When a signed app is checked, or timers run late

- **A signed app belongs on the internal disk for its check.** From another disk macOS first asks the person whether it may read there, and behind a locked screen its video encoder waits for that answer without an end. The part `codecs` then hangs.
- **`calls` hangs at the microphone while macOS waits for an answer.** The permission counts for the app that started the check, such as a terminal, and the question can stand behind a locked screen. Chrome started from the same place hangs too. Unlock the Mac and answer it.
- **macOS delays the timers of a program that runs behind a locked screen for hours.** A pause of 20 ms can take 120 ms, so films play at half their speed and `codecs` says "stands still". `python3 -c "import time; t=time.time(); [time.sleep(.02) for _ in range(50)]; print(time.time()-t)"` should say about 1.2. When it says 5, what measures time has to wait.

## Traps of macOS in a test

- **The crash of SwiftUI on macOS 27** in [Known limits](roadmap.md#known-limits) ends the app with signal 11 and no crash report. Read the accessibility tree only when nothing moves any more (`AccessibilityTree.settled`).
- **A locked Mac** marks web pages as hidden, and they may not draw. Chromium's hidden pages behave in another way than WebKit's, so a result from a locked screen counts only against another one from a locked screen.
- **A folder of its own comes before anything else.** Window tests once read and wrote the real data folder, because they made a window before they asked for an empty one. Now only the start of the real app can choose the real folder (`AppFolders.isTheApp`), and `ScratchTests` checks it.

## Look at it

The app can play steps and take a picture of itself. All steps are in `Sources/Nua/Development/Rehearsal.swift`.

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
| `make writes` | What each process and each file writes to the disk. Uses `build/chromium-arm64/Nua.app` and the internet. `ARGS="ai --seconds 300"` for one scene and longer |

- **Count work first.** A calm Mac is not faster: single blocks are as long as under load, most likely because an idle Mac runs its processor slower. The counts of built views and laid out surfaces are the same at any load.
- **The goal of 4 ms in [motion.md](motion.md#smoothness) is not met everywhere.** The first picture of something new, such as the command window or a list, took up to about 20 ms.

## A test that fails now and then

It is a bug, in the test or in the app. Run it alone, then its group. Look for a fixed time, for something left by the test before it, and for a value read before it is there. The usual cure is `until`.

Does it only fail on GitHub? Its Macs are slower and do more at once. `NUA_FILM_SLOWNESS=3 taskpolicy -b make test ONLY="…"` runs a test here on the slow cores, with movements as slow as there. One that looks at a movement needs enough looks, and not a fixed time: `watch` in `MotionRoom.swift` and `Film.record` see to that.

If it cannot be found soon, the test goes into `[quarantine]` in `scripts/testing/map.ini`, with the reason and the date. It still runs and is still reported, but does not fail the run. Such a run is not remembered as passed. **The list is empty, and should stay that way.**

## How long it takes

On an M4 with 10 cores and 16 GB: one file of rules 7 seconds, `make test-all` about 10 minutes, code that passed already half a second, and the whole engine check about 10 minutes more.

## On GitHub

**GitHub's Macs decide nothing for now.** Since 2026-12-28 the checks that need a Mac run on a Mac of ours, because the free ones of GitHub were nearly always taken. `make test-all` runs all that the job for a Mac ran: style, rules, the core, building the app, and all tests with a window. Its result on the commit counts, also for a release. A green mark on GitHub only says that the Linux part passed.

[`ci.yml`](../.github/workflows/ci.yml) runs for every push to main and every pull request, on Linux only:

- **Texts, scripts and layers** tells most mistakes within a minute. **Check** fails when it fails.

The job for a Mac is still there, by hand: `gh workflow run ci.yml --ref main`. It may wait for hours. What is good to know about it:

- **It runs everything**, one job on one Mac: all repositories of an account share its few free Macs. A failure does not stop the steps after it, so one wait tells everything.
- **With macOS 26 and its Xcode**, not `xcode-27`, because GitHub rarely has a Mac for that one. The Mac you work on has Xcode 27, so only this job tries the older one. What only macOS 27 has stands behind `#if compiler(>=6.4)`.
- **The core stays on a Mac**, although Rust runs on Linux: it uses the sandbox, the signatures and the archives of macOS, and its tests look at exactly those.
- **It goes on from its last build**, as your own checkout does: main keeps `.build`, and `scripts/testing/kept_build.py` gives every file that is the same to the last byte the time it had then, so the compiler takes only the others for changed. Swift 6.3 has no cache of compiled files that would do this. When Xcode, `Package.swift` or `scripts/swift.sh` changes, it begins anew.
- **Only main writes the caches**, of the finished core, of Rust, of the app and of how long each test took. Pull requests read them. A run started by hand on another branch keeps its own.
- **What a hanging test was doing** is in the logs as `…-hangs.txt`, and the picture in which something flashed as `film-….png`.
- Its Macs have three cores, a screen 1024 points wide, and ask for less motion and transparency. Tests set what they need themselves (`DisplayNeeds`), so none may read it from the Mac.
