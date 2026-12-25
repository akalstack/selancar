# Stage 0B findings

Finished on 2026-12-23 for Apple silicon. Intel is [put off by the owner](DEFERRED.md#stage-0b). Each part says whether it was **measured** here, only **read** in Chromium's source or documents, or is an **estimate**.

## Decision: go
**Go for Apple silicon.** Our own Chromium carries Selancar, and nothing we found speaks against building the browser on it.

| Question | Answer | |
|---|---|---|
| Does a real Chromium tab run in our Swift window? | Yes, with 17 small patches | [More](#where-it-stands) |
| Do calls to Chromium ever make the interface wait? | No. Changes arrive at most once per frame | [More](#the-main-thread) |
| Do our movements stay smooth while pages load? | Yes, as smooth as with WebKit. Chromium's own work is typically about 1 ms, the longest was 9 to 17 ms and once 149 ms. No movement had to change because of it | [More](#the-main-thread) |
| Do extensions work? | Yes, uBlock Origin Lite and one that uses tabs. Installing from the store came with [Stage 4L](stage-4l-findings.md#extensions) | [More](#extensions) |
| Can AI work in a tab nobody looks at? | Yes, at full speed, without touching the keyboard, the pointer or the front window. It appears without an empty frame | [More](#working-in-a-tab-that-is-not-in-view) |
| Does Chromium's own tab unloading work with our window? | Yes. It freed about 325 MB of a heavy tab. It needs the bridge to say which tab is shown and to follow a tab that gets a new id, and both are done | [More](#sleeping-tabs) |
| Can we keep up with Chromium? | Yes. One big version took under an hour of attention and 4 hours of building | [More](#moving-to-a-newer-chromium) |

**What the go depends on:**
1. **A build machine with at least 32 GB of memory.** This Mac can make test builds only. Chromium brings a new version every two weeks, so this is needed before anybody outside uses it.
2. ~~**A real signature**, so that the pretend keychain can go.~~ Done in [Stage 4L](stage-4l-findings.md).
3. ~~**The [known gaps](#known-gaps) are closed**, before Chromium becomes the default engine.~~ Done on 2026-12-24.

**All speed numbers here come from a less optimized test build**, without link-time optimization and speed profiles. They show that Swift and Chromium fit together, not how fast Selancar will be. A released version should be faster, never compare these with Chrome.

**Not shown:** 120 Hz, real sites by hand, a real Intel Mac, and the time an official build takes.

## Conditions
- Apple M4, 10 cores, 16 GB memory, macOS 27. Built and measured first with Chromium 159.0.8154.113, then moved to 160.0.8195.45. The motion and main-thread numbers come from 159, the engine check from 160.
- Our build is a release build without link-time optimization and without speed profiles. It is slower than a released Chrome, so its numbers must not be compared with Chrome.
- The motion results come from a display at 60 Hz, as in Stage 0A. The screen was locked and other work was running, so they are compared with WebKit measured again under the same conditions, not with the Stage 0A table.

## The official, fully optimized build
Not run here. It is what a released Selancar needs (`is_official_build = true`, which turns on link-time optimization and speed profiles on Mac).

| | Needs | How we know |
|---|---|---|
| Memory | Chromium reserves 20 GB for each large link with link-time optimization, and 10 GB for the rest of the machine | Read: `build/toolchain/concurrent_links.gni` |
| Speed profiles | One file for each architecture: 88.6 MB for Apple silicon, 90.0 MB for Intel. Chromium publishes them for every version | Read: `chrome/build/mac-arm.pgo.txt`, `mac.pgo.txt`, and the size the server reports |
| Extra setup | `checkout_pgo_profiles` in the fetch settings, then the hooks once more | Read: `docs/pgo.md` |
| Disk | Plan 150 GB free. The source is 54 GB. Our own build folder is 7.4 GB for one architecture, and an official one is larger, because link-time optimization keeps its files in a second form | Source and our build: measured. The rest: estimate |
| Time | Longer than our build, which took 4 to 5½ hours here. Plan a night for each architecture on a machine with enough memory (estimate). A Chromium developer says link-time optimization is what costs time and the profiles add little. No figure for a Mac like this one was found | Read: [chromium-dev](https://groups.google.com/a/chromium.org/g/chromium-dev/c/-0t4s0RlmOI) |

This Mac has 16 GB, less than the 20 GB for one link alone. An official build here would depend on heavy swapping, on an internal disk that has only a few GB free. Plan a machine with at least 32 GB for it, for both architectures.

## Where it stands
**Measured:** a real Chromium tab runs in Selancar's Swift window on Apple silicon, through our own bridge. All 89 checks of `scripts/check-engine.sh` pass in one run: loading, back, forward, reload, stop, title, address, icon, typing, clicking, scrolling, resizing, pictures of a page, tabs, page control, everything AI needs, a hidden page, sleeping, crash recovery and two extensions. The WebKit engine passes the 48 that apply to it.

**Measured:** movements of the window are as smooth with Chromium as with WebKit, also while six real sites load.

**Measured:** the same with Chromium 160 after the update below: all 89 checks pass. That was with permission to record the screen. In a run after a restart of the Mac, without it, 85 passed. The other four look at the real window, where macOS then leaves out what Chromium's GPU process draws. A small program without Chromium shows the same. With the GPU inside our own process these four pass too, and the check now says when it could not look.

**Intel is not done.** The build ran for about an hour without an error and got through about a third of its steps, then the owner put it off. So nothing is known yet about how the Intel app runs under Rosetta.

## What it took
| | Result |
|---|---|
| Plain Chromium for Apple silicon, first build | About 5 h 34 min on this Mac, with 4 to 6 compilers at low priority beside other work |
| Our code and patches on top | About 1 minute |
| Build folder | 8 GB |
| `Selancar.app` with Chromium | 583 MB for one architecture, of which Chromium is 557 MB. Without it: 29 MB for both |
| Changes to Chromium | 17 small patches with 73 changed lines together. Everything else is in our own folder |

Things that cost time and are worth knowing:
- **Chromium builds without Google's name switch on Google's running experiments.** One of them keeps the process of a closed page for another 23 seconds, so closing a tab seemed to free nothing. `disable_fieldtrial_testing_config = true` turns them all off. In the runs after that the app used less memory, and a hidden page came into view in about 20 ms instead of 168 ms.
- **About 60 places in Chromium ask for Chrome's own window directly**, and many of them end the app when it is another one. Nearly all belong to buttons and bubbles that we do not have. The ones that touch normal tabs are handled: the page after a crash, the side panel and short messages. Any question for a permission, even only for a second download, ended the app this way until the bridge asked our own cards instead. This is the first place to look after every update.
- Chromium ends the app in its own way and never asks an app delegate. One patch asks the interface first, so open tabs are saved also when the Dock or macOS ends the app.
- Chromium does not allow changes to its tabs while it makes or reports one. The bridge puts such changes off to the next turn of the main loop.
- **A tab opened in the background stayed empty when it was chosen**, although Chromium itself had a fine picture of it. Chromium makes such a view hidden, and only Chrome's own window shows it. The first engine check missed this, because it asked Chromium for a picture. It now also looks at the window.
- Chromium drops clicks and keys until a page has drawn for the first time.
- Chromium lets go of the profile when the last tab closes. The bridge holds on to it until the app quits.
- A new tab that is left within a second, in a covered window or behind a locked screen, counted as visible for good. It would never sleep. The bridge now tells Chromium itself which tab is shown.

## Moving to a newer Chromium
**Measured** once, from 159.0.8154.113 to 160.0.8195.45, the next big version:

| Step | Time |
|---|---|
| Fetching the new source and putting the patches in | 24 min |
| Changing our own code until everything of ours compiled | About 20 min |
| Building all of Chromium for Apple silicon | 4 h |

- **All 16 patches fitted, none had a conflict.** Two landed on lines that had moved, and only needed a look.
- **Three places in our own code had to change**, because Chromium changed the classes they use: pages that ask for full screen, the side panel and the tab observer. Full screen needed one small new patch, so there are 17 now.
- Comparing the headers we use between both versions showed these places before the compiler did. Building only our own files first (`build.sh arm64 selancar:bridge`) shows the rest within minutes instead of hours.
- Nothing that worked before was lost.

So a new version costs under an hour of attention and most of a day of this Mac for both architectures.

**Read** in `docs/process/release_cycle.md`: Chromium now brings a new version every **two** weeks, and security fixes every week. So the move above comes every two weeks, not once in a while. It needs a machine that builds without the owner, see [the official build](#the-official-fully-optimized-build).

There is a slower way: every fourth version is an "extended stable" one that gets security fixes for eight weeks, also for browsers built on Chromium. But Chromium recommends the normal one where security comes first, because large fixes are sometimes left out of the other. For a browser that is the right choice. The slower one is the way out when a move takes too long.

The weekly fixes stay inside one version and should need less. That was not tried.

## Extensions
**Measured** with uBlock Origin Lite 2026.1218.1630 and our own test extension, both loaded from a folder.
- uBlock Origin Lite blocks an advertisement script that comes without it. Its button shows the count, its popup opens in the right size and closes.
- The test extension lists, opens, moves, pins, activates and closes tabs. After every step it sees the same list as our sidebar.

Installing from the Chrome Web Store, keyboard shortcuts, more than six buttons and side panels came with [Stage 4L](stage-4l-findings.md#extensions).

## Sleeping tabs
We use Chromium's own Memory Saver and add no rules of our own (owner's decision). **It works with our window** and needed two things from the bridge: to say which tab is shown and whether our window is active, and to follow a tab that gets a new id.

**Measured** with a hidden page that holds 300 MB:
- All processes together went from 533 MB to 208 MB.
- The tab kept its place, title and icon, and the shell saw it as asleep.
- Choosing it woke it in 141 ms (a page from this Mac, so without network time), at the same scroll position.
- Chromium refused to put the page to sleep that is shown, and a page with typed text.

Good to know:
- Tabs of the same site can share a process. Putting one of them to sleep frees less at once.
- Chromium notes the scroll position of a hidden page only every five seconds. This matters only for a tab that is put to sleep by hand right after scrolling.
- Chromium's own estimate of the memory saved was 0 MB here, because it measures only every few minutes. Do not show it for young tabs.

**Measured** without anyone asking for it: a hidden tab with 300 MB was put to sleep by Chromium itself after 37 minutes, and all processes together went from 495 MB to 169 MB. This was most likely **not** the timer below. The Mac was short of memory at that moment (a build ran beside it, and swap grew from 6 to 8 GB), and Chromium has a second rule for that: when macOS reports critical memory pressure, it unloads tabs that have been hidden for more than 10 minutes. The test did not record Chromium's reason.

**Read** in the source, not measured:
- Memory Saver has three levels: a hidden tab sleeps after 6, 4 or 2 hours. They match Light, Balanced and Maximum in the plan. The times are fixed in the source, and a tab that is visited often is left out. **Nobody has seen this timer run out yet**: on this Mac the rule for low memory came first.
- It also spares pages that play sound, are in a call, share the screen or are pinned, and a list of sites that stay awake.

## The main thread
Rules the bridge follows (`make check` looks for calls that wait):
- No call waits for an answer. Whatever takes time comes back through a callback.
- Changes of all pages are combined and sent at most once per frame at 60 Hz. The first change after a pause goes out at once.

**Measured** with `scripts/bench.sh`: the same app, the same pages, WebKit and Chromium one after the other, release build on Apple silicon at 60 Hz. The screen was locked and other work was running, with a load of 5 to 19 on 10 cores. So compare the two columns with each other, not with other days.

| Movement | Frames missed by the app, WebKit | Chromium | Missed on the screen while moving, both |
|---|---|---|---|
| Tabs: switch, open, close | 2 to 31 of about 700 | 1 to 12 of about 710 | 0 |
| Drag a tab, pin it | 0 of 418 | 2 of 412 | 0 |
| Sidebar, AI panel, command bar, window zoom | 48 to 60 of about 1,660 | 48 to 64 of about 1,650 | 0 |
| Split view | 0 to 3 of about 1,110 | 0 to 4 of about 1,090 | 0 |
| Six real sites load at once while the sidebar and the AI panel move, four runs | 18, 21, 30, 43 of about 550 | 0, 2, 16, 61 of about 550 | 0 and 0, in 1,200 frames each |

Nearly all misses in the third row are the window zoom, a single block of about 370 ms that is just as long with WebKit. It is our own layout, not the engine.

**How long Chromium keeps the main thread**, with tasks of 0.5 ms or more:

| | Typical | 95 of 100 are under | Longest | Share of the time |
|---|---|---|---|---|
| Light local pages | 0.7 to 1.1 ms | 2 to 9 ms | 9 ms | 0.1 to 0.2% |
| Six real sites at once, four runs | 0.9 to 1.0 ms | 3 to 11 ms | 11, 14, 17 and once 149 ms | 1.6 to 2.0% |

- The 149 ms came once in four runs, on a Mac with a load of 18, while Chromium wrote its history. The task before and after took under 1 ms, so it probably waited for a processor. It can happen on a full Mac.
- Most of the time goes to messages from pages and the network, a few hundred short ones.

**What it means for our movements:** a typical task fits into a frame at 120 Hz (8.3 ms), but a few per page load do not. So the owner's rule stands: large movements (sidebar, AI panel, pages, split view, the drawer) run in Core Animation, which goes on during a block. They did, and lost no frame on the screen. Small SwiftUI effects can skip a frame while a heavy page loads. Nothing has to move to Core Animation because of Chromium.

Not proven: 120 Hz. The display ran at 60 Hz while it was locked.

## Working in a tab that is not in view
**Measured:** a hidden tab was typed into, scrolled and clicked through the bridge while another tab was typed into like a person does. The person's text was untouched. The keyboard, the pointer, the front app and the shown tab did not change.

| Hidden page | Timers a second (set to 25) | Frames a second | Waits of 20 ms in three seconds | All processes |
|---|---|---|---|---|
| Left alone | 1 | 0 | not measured | 1 to 3% of one core, 235 MB |
| Controlled | 24 | 60 | 136 to 139 | 3 to 11% of one core, 245 MB |
| The same page in view | 26 | 60 | 137 to 138 | |

- **The first version of this test was too kind, and hid a real problem.** It only compared with the page in view, which was sometimes slowed as well. Counted properly, a script that waits again and again got 16 waits instead of 138, with 159 and with 160: Chromium told macOS to hold back the process of the hidden page, although the page itself counted as visible. The bridge now tells Chromium that work goes on in the tab, the same way Chrome does for Google's own AI. This needs no patch, and is on only while a page is controlled.
- Waiting for a page to draw never ended when other windows covered ours, because Chromium then stops drawing. AI could have waited forever for a picture. The bridge now answers after one second at the latest.
- It is laid out in the size of the page in view, and came into view without an empty frame about 50 to 90 ms after it was chosen. The page before stays until the new one is there.
- Control uses Chromium's official way (`Emulation.setFocusEmulationEnabled` of its DevTools protocol). The page then counts as visible and believes it has the keyboard. Clicks and keys go straight to the page's process.
- We switch it on only while a page is controlled, because the page then costs as much as a page in view. Chromium does not put such a page to sleep.

**Measured** in a recording of the window: the frame after the old page is the full new page. Before the fix there was one white frame. In ordinary tab switches there is none either. During very quick switching (every 0.1 s) a single empty frame can still slip through, as with WebKit.

## AI in Chromium pages
**Measured:** Selancar's own AI core, with a pretend AI, filled in a form in a Chromium page. In a shop it opened a tab of its own that was not in view, pressed **Add to cart**, showed the card before **Buy now**, and bought only after **Allow once**. The check covers each part, and WebKit passes the same ones:
- Our scripts run in a world of their own that the page cannot see. They can wait, and their errors come back. Chromium's official call for this does not wait for a result, which one changed line adds.
- While AI works in a page, the page asks before it goes to another address, follows a redirect, opens a window or starts a download, and waits for the answer. Its own questions and messages go to AI as well.
- Pages that Chromium would load ahead are turned off for such a page, because they would leave without a question.
- The bridge says which cookies a site has, never their values.

A script that AI runs counts as an action of the person, as in WebKit. Without that Chromium blocks new windows.

## Known gaps
**Closed with Stage 4S and the first half of Stage 4X on 2026-12-24.** Tests and engine checks are written for each point. They run once when all planned parts are done, so until then only short tries say that it works.

What was missing here now comes from Chromium's own parts:
- **Pages:** find, zoom, printing, and the history of a tab after a restart
- **Downloads** in our list, with pause, continue and a question for a dangerous file
- **Permissions,** which only Chromium keeps now, and notifications
- **Sleeping** with Chromium's real times, and the sites that stay awake
- **Full screen** over the whole screen, muting, and links that leave an App or open in another space
- **Deleting pages** from Chromium's own history together with ours
- **What goes wrong in a page,** for AI when somebody asks what is wrong with it. It comes from Chromium's console and not from a script in the page

43 patches with 402 changed lines are left. None of them does what a setting can do.

**What stays, and why:**
- Pop-ups of sites and developer tools open in Chromium's own window. They are rare, and it keeps the address in view
- Addresses and cards in forms come with the second half of [Stage 4X](PLAN.md#stage-4x-ready-for-everyday-sites)
- A notification of a site that is closed needs Google's push service with a key of the publisher, see [what waits for the owner](DEFERRED.md#stage-4x)
- The bridge's own page control does not read frames from other sites. That belongs to Stage 4R
- Chromium's timer for Memory Saver was not seen running out, see [Sleeping tabs](#sleeping-tabs). The check for it takes two hours and runs at the end

### Chromium's own settings page
The last row of Privacy opens it in a tab of its own beside Settings (until 2026-12-25 in the same tab). There is one such tab in a window, and closing it leads back to Settings. A link there to something Selancar does itself, such as clearing data or the search engine, brings Settings to the front (`EngineSettingsAddress`). The search of our Settings also finds nine rare things that only exist there, such as fonts, certificates and secure DNS. Two small patches hide what Selancar does itself: accounts, saved data, search engine, look, start, downloads, extensions and Google's AI. The routes of two hidden pages have to stay, because other pages need them.

### What still talks to Google
**Measured** on 2026-12-24 with Chromium's own network log, in a new profile that had one local page open for 75 seconds:

| Address | What for | Why it stays |
|---|---|---|
| `update.googleapis.com`, `edgedl.me.gvt1.com` | Chromium's small parts, such as lists of withdrawn certificates, dangerous files and known bad extensions | Security. They carry no account |
| `clients2.google.com/time` | The right time, to judge certificates on a Mac with a wrong clock | Security |
| `accounts.google.com/ListAccounts` | Asks which Google accounts are signed in on the web, once at each start | It does not: a small patch leaves the question out since 2026-12-24. It is in the next Chromium build |

A request for Google's AI search (`www.google.com/async/folae`) went out too and is turned off now. Extensions from the store ask Google for their updates. Suggestions, spelling, translation, reports about pages, sync and advertising were turned off before.

### How to close them
**Kept from before the work.** Read in the source of Chromium 160, and not tried when it was written. Paths start at Chromium's `src/`. "Our window" is `SelancarWindow` in `chromium/selancar/bridge/browser_window.cc`. Every new call also needs a line in `selancar_bridge.h` and a new number there.

| Gap | What to use | Good to know |
|---|---|---|
| Find in page | `find_in_page::FindTabHelper` of the page: `StartFinding`, `StopFinding`, `find_result()`. Results arrive through `FindResultObserver` | Chromium's own find bar is not needed. Our window returns none from `CreateFindBar` |
| Zoom | `zoom::PageZoom::Zoom` for one step, `zoom::ZoomController::FromWebContents` for a number and to hear about changes | Chromium keeps the zoom of each site itself, so our own list must not set it again |
| Printing | `printing::StartBasicPrint` in `chrome/browser/printing/print_view_manager_common.h` opens the print window of macOS | Chromium's preview is a page in a dialog. Our window is the host for such dialogs, but the preview was not tried |
| History after a restart | Save: `sessions::ContentSerializedNavigationBuilder::FromNavigationEntry`, then `SerializedNavigationEntry::WriteToPickle`. Bring back: `ReadFromPickle`, `ToNavigationEntries`, then `NavigationController::Restore` before the first load | Fits `savedState` and `restore` in `PageEngine`. Each engine needs a mark of its own in the saved data, because it cannot read the other's |
| Downloads | Watch `DownloadManager` and each `download::DownloadItem`: `Pause`, `Resume`, `Cancel`, `IsDangerous`, `ValidateDangerousDownload`. The place is chosen in `ChromeDownloadManagerDelegate`, where our `check_download` hook already is | Our window returns none from `GetDownloadBubbleUIController`, so Chromium shows nothing of its own. A dangerous file waits until someone answers, so the card for it must come with the list |
| Other permissions | `NameOf` in `bridge/permission_prompt.cc` lists the kinds our card knows. All others are refused there | A new kind needs a name there, a case in `PagePermission` and a text on the card |
| Notifications | The question works. Showing them goes through `NotificationPlatformBridge`, on the Mac in `chrome/browser/notifications/mac` | macOS ties them to the app that sends them, so test this with a signed app |
| ~~More profiles~~ done | `ProfileManager::CreateProfileAsync` with a folder for each | `Engine` in `bridge/engine.cc` holds one `profile_` and one window. Both must become one for each profile, and `create_window` must compare with the right one |
| ~~Private windows~~ done | `Profile::GetPrimaryOTRProfile` of the profile | Chromium has one private profile for each profile, shared by all its private windows. It must be destroyed when the last one closes, or its cookies stay |
| ~~Several windows~~ done | One `SelancarWindow` for each window of the shell, with the tabs moved between their `TabStripModel`s | Then extensions see several windows too |
| ~~Passwords: saving~~ done | `ManagePasswordsUIController` of the page: it knows when a password was sent, and has `SavePassword` and `NeverSavePassword` | Needs the real keychain first. Its bubble needs Chromium's own window, so our card must take its place |
| Addresses and cards: filling. Passwords are done | `ChromeAutofillClient` shows the suggestions through `AutofillSuggestionController` and `AutofillPopupView::Create` | This list is Chromium's own small window. Whether it opens over our page was not tried |
| ~~Extensions screen~~ done | `chrome://extensions` is a page and shows everything. For our own screen: `extensions::ExtensionRegistrar` with `EnableExtension`, `DisableExtension` and `UninstallExtension` | Installing from the store asks through `ExtensionInstallPrompt::GetDefaultShowDialogCallback`. That is the place for a hook to our card |
| Sites that stay awake | The setting `performance_manager::user_tuning::prefs::kTabDiscardingExceptionsWithTime` | The list counts for the timer and for low memory |
| Deleting pages from the history | `history::HistoryService::DeleteURLs` and `ExpireHistoryBetween` | Ours stays the one that is shown |
