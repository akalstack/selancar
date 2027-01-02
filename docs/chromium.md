# Our Chromium build

Nua shows pages with its own build of Chromium. Without it, `make dev` uses WebKit, says so, and everything else works.

## What it needs
- A Mac with Apple silicon and Xcode (tried with 27.3). 16 GB of memory works with four to six compilers at once.
- About 70 GB on a fast disk for the source and one architecture, 85 GB with both. Everything goes into one folder outside this repository. `git config nua.chromium <folder>` names it once for this checkout, `CHROMIUM_ROOT` for one command, and without either it is `nua-chromium` in your home folder.
- Several hours. The scripts can be stopped at any time and continue where they were.

Nothing is installed on the system. Apple's Metal compiler is the one thing Xcode does not include: `fetch.sh` saves a copy in the same folder and mounts it for a build. If it was not installed before, it is removed from the system again.

## Build it
```sh
git config nua.chromium /path/with/space/nua-chromium
scripts/chromium/fetch.sh          # the source of the version in chromium/VERSION, without history
scripts/chromium/patch.sh          # puts our files and patches into it
scripts/chromium/build.sh arm64    # or x64; JOBS=6 for more compilers at once, when the Mac does nothing else
make build                         # the app itself, for both architectures
scripts/chromium/bundle.sh arm64   # joins them: build/chromium-arm64/Nua.app
# or, with our signature, so that the Keychain and saved passwords work:
NUA_SIGN_TIME=none scripts/with-signature.sh scripts/chromium/bundle.sh arm64
open -R build/chromium-arm64/Nua.app   # shows it in the Finder. A double click there opens it with your data
```

For plain Chromium, leave out `patch.sh` and start `src/out/arm64/Chromium.app`.

An app with Chromium inside uses it. `--webkit` makes it use WebKit instead. An app made with `make build` has no Chromium and always uses WebKit.

**`make dev` uses a finished build, and knows whether it is from this code.** It looks in that folder, joins the build with the new app in `build/chromium-dev`, and starts that. Before that it compares `chromium/VERSION`, `args`, `patches` and `nua` with what the build was made from (`scripts/chromium/fit.sh`, a tenth of a second when it fits):

| What it finds | What it does |
| --- | --- |
| It is from this code | Starts |
| A small change, up to 300 build steps, about a quarter of an hour | Says so in one line, builds it, starts |
| Another version, other settings, or more steps | Builds nothing. Says the command, because it can take hours |
| Edits in the source that no checkout has | Touches nothing. `patch.sh --export` saves them |
| Another build runs, a patch does not fit, or the build fails | Says so and stops |
| No Chromium at all | Says so and uses WebKit |

An old engine is never used without a word. `make dev ARGS=--webkit` never looks at Chromium. Only a person at a terminal starts a build this way, as with `--my-data`: a script or an AI is told the command instead, because a build keeps the whole Mac busy.

**Going from one to the other keeps tabs, history, bookmarks, spaces, settings, chats and saved passwords,** in both directions. Cookies are not copied, so sites ask to sign in again, and Nua says that once.

Check the result with `APP=build/chromium-arm64/Nua.app scripts/check-engine.sh chromium`, and its movements with `APP=build/chromium-arm64/Nua.app scripts/bench.sh chromium`.

**While you work, run only the parts your change touches:** add `--parts input,crash`. The parts are `loading` (always runs), `history`, `everyday`, `files`, `calls`, `video`, `pages`, `passkeys`, `data`, `failures`, `input`, `resizing`, `windows`, `control`, `actions`, `crash`, `hidden`, `sleeping`, `tabs`, `extensions`, `panel`, `passwords`, `apple`, `bitwarden`, `blocker`, `profiles`, `forms`, `warnings`, `proxy`, `media`, `codecs`, `solve`, `blocking`, `clicks`, and with `--ai` also `hands` and `offers`. The Swift tests have the same with `make test ONLY=RoutineTests`. Run everything once at the end, and after a move to a newer Chromium.

**`SKIPPED` means a check could not look.** What our engine can do never counts as skipped: when the app does not find it, the check fails. Four checks look at the real window. macOS shows the layers that Chromium's GPU process draws only to programs with permission to record the screen, and a terminal or a background service may not have it. Give it that permission, or run `--parts loading,crash,hidden,tabs --in-process-gpu` as well: the layers are then in our own process, and all four can look.

**Keep a Mac with 16 GB free for a full build.** One that ran beside tests and other builds used up the memory, and macOS ended the login with all open apps.

The scripts run at low priority and watch both disks and the memory. They look at swap, not at how busy the Mac is. When space runs low they pause, and they stop before a disk is full. `logs/machine.log` in `CHROMIUM_ROOT` has one line a minute.

## How it is put together
```
Sources/NuaEngine      what the shell needs from any engine, in Swift
Sources/NuaChromium    the same for Chromium. Loads the framework from the app and calls the bridge
chromium/nua/public    the bridge itself: one C header, the only thing both sides share
chromium/nua/bridge    its Chromium side. Mac code only in native_mac.mm
chromium/nua/hooks.h   the only thing Chromium's own files know about us
chromium/patches            one small patch for each changed Chromium file
chromium/args/common.gn     build settings
```

- We build on Chromium's browser layer (`chrome/`), not only on its page layer. Its tabs, profiles, extensions, permissions, downloads and Memory Saver keep working underneath, and the shell shows them.
- Chromium asks for a browser window. The hook gives it ours, `NuaWindow`, which has no interface and forwards everything to Swift. Pop-ups and DevTools still get Chromium's own window.
- Swift starts first, loads the framework and gives it the main thread. Chromium then calls `ready`, and Swift opens the window. Nothing in Swift may touch `NSApplication.shared` before that.
- Everything runs on the main thread. No call waits: what takes time answers through a callback, and changes of pages arrive at most once per frame. `make check` looks for both.
- Change the number in `nua_bridge.h` with every change to that header. The app refuses to start with a Chromium built from another version.

## Change our code or a patch
Edit in `CHROMIUM_ROOT/src`, run `build.sh`, then `scripts/chromium/patch.sh --export` brings the changes back here. Or edit here and run `make dev`, or `patch.sh --renew` and `build.sh`. `--renew` gives the source exactly what is here and touches only files that differ, so little is built. It overwrites edits made in the source. A change to our own files builds in minutes.

Keep each patch as small as a hook. Our own logic belongs in `chromium/nua`.

## H.264, HEVC and AAC

They are patented, so the build has no decoder or encoder of its own for them. The Mac's parts do it: VideoToolbox for pictures, also in calls and recordings, and AudioToolbox for sound.

- FFmpeg is built as in plain Chromium, without them. It only takes files apart, which needs its parser for AAC (`chromium/patches/ffmpeg`).
- OpenH264 is off (`media_use_openh264 = false`), also the one in WebRTC.
- `decodeAudioData` runs inside the page's process, where the Mac's decoder is not reachable. It asks the process that has it.
- FFmpeg reads the rate and the length of plain AAC files from their first bytes, because it has no decoder to ask (`chromium/patches/ffmpeg`).
- Calls offer H.264 only with the Mac's own encoder, in the profile Constrained Baseline.
- What the Mac cannot decode does not play: H.264 with 10 bits or full color, which almost no site uses.
- A SOCKS5 proxy with a password does not work, because Chromium cannot sign in there. Nua says so and has no field for it. HTTP and HTTPS proxies take one.
- `scripts/chromium/codecs.sh arm64` checks the finished build, and the page `/media/codecs` of `Tools/demo/server.py` tries each of them.

## Actions of pages (WebMCP)

`bridge/offers.cc` asks a page for the actions it offers to AI and uses one. The standard is not finished: its names are only there, and its switch is in `main.cc`. Run the part `offers` after every move to a newer Chromium.

## One click does one thing

A click does what the thing under the pointer says, and only that. What comes on top is held back: a second tab, or the page itself going elsewhere. It takes one strong sign, such as a script of an ad, an invisible layer, or one click that wants two things. Another site alone is never enough. A link with a visible address, Command-click, a form, and windows to sign in or pay are never held back.

`nua/click.cc` runs inside the page and looks at the press: what lay under the pointer, whose script or frame it was, and whether a real link was there. `bridge/one_click.cc` decides in the browser, for a new window in `holds_window` and for the page itself in `guard.cc`, because only there it is known which site is another one, what the person allowed, and whether an AI is at work. Chromium's own marks for ads are used, its pop-up blocker is not: it only knows windows without a click.

The pages that try it are in `Tools/demo/clicks.py`. Add one there for each trick that gets through, and one for each real button that is held back. In an `onclick` say `window.open`, because `open` alone is `document.open` there and empties the page.

## Sites as apps

`bridge/site_apps.cc` asks Chromium to install, list, open and remove them, and Chromium makes the app shim. We changed four things: the name of the folder, the name of the browser in their menus, that a link to another site goes to a window of ours, and that links are never caught by an app (`PwaNavigationCapturing` is off). `make test-screen` makes one in an empty home folder and removes it again. A build that is started by hand needs `CFFIXED_USER_HOME` for that, `HOME` alone still leads to the real one.

## Blocking ads and trackers

Chromium's own subresource filter compares the addresses, with our rules in place of Google's. `core/src/blocking.rs` reads the lists and writes them in Chromium's format. `bridge/blocking.cc` decides for which page they count.

**Why not `adblock`, the Rust filter of Brave:** it understands more rules. But it would work in our process, so every request of every page would wait for an answer from there. Frames, workers, redirects, web sockets, beacons and closing the empty places would each need a patch. Chromium's filter works in the page's process, shares one file between all processes, and has all of that.

- It understands addresses, kinds of requests, sites and exceptions. It knows no regular expressions and no replaced scripts.
- **What a site sends itself always stays,** whatever a list says. So ads that come from the site itself stay too, such as those in YouTube's videos.
- An empty frame around a missing ad can stay. Chromium closes only the picture or frame that was blocked.
- Requests that a service worker makes by itself, without a page, are not compared. Tabs with the player of macOS have no blocking.
- The rules are not ready in the first seconds after the very first start.
- When Chromium was stopped while it prepared the rules, it never tries that version again. The next start gives them another name.
- The lists are fetched without an `ETag` on purpose: a server could give everybody another one and know them by it. They are fetched directly, also when a profile has a proxy.
- Peter Lowe's list and DuckDuckGo's Tracker Radar are not used, because their licenses do not allow every use.

## Sleeping tabs

Chromium's own Memory Saver decides. Nua adds no rules of its own. The bridge has to say which tab is shown, and to follow a tab that gets a new id when it is unloaded.

- The three levels put a hidden tab to sleep after 6, 4 or 2 hours. These times are fixed in Chromium's source. Nobody has seen this timer run out yet: in our tries, low memory came first.
- Tabs of one site can share a process, so putting one to sleep can free less at once.
- Chromium notes the scroll position of a hidden page only every five seconds.
- Its own number for the memory saved is 0 for young tabs. Do not show it.

## Notifications of websites

macOS has an old and a new way for notifications, and an app may use only one. Nua's own news use the new one, so Chromium has to use it too, or macOS shows nothing of it and tells nobody. The log of macOS then says "You can't mix modern clients with legacy clients". The patch is in `mac_notification_provider_impl.mm`.

- A check cannot see this fault, because test runs send no notifications. Look at a signed build after every change there.
- Messages for sites that are closed come through Google's push service. They need **no** key from Google. Chromium connects to it only once a site signs up.
- All of them come under the name Nua. Chromium would show those that stay until they are closed with a second app. How long they stay is now a choice in System Settings.
- Private windows never notify. The site gets its no after a moment, so it cannot tell why.

## Passkeys of this Mac

Chromium makes and keeps them: the key never leaves the chip of the Mac, so a passkey cannot be moved. They need the part of the Keychain that comes with our signature. A build without it offers none.

`Passkeys::MayUse` adds rules, because Chromium would say yes to all of these:

| Who asks | Nua |
| --- | --- |
| A page that AI works in | No passkey of this Mac |
| A private window that wants to make one | None is made, because it would stay after the window. One that is there can be used |
| An extension that names a site it can read | None. It may only ask for itself |
| A payment (Secure Payment Confirmation) | None, because Nua has no window that shows the price |

- When a private window asks whether this Mac can keep passkeys, it still hears yes. A no would tell the site that the window is private.
- **Touch ID can appear without a click,** as in Chrome: when a site asks with a list of passkeys and one of them is on this Mac. The page has to be in view and can only name its own.

## Extensions

- An extension that is off on any site cannot use the debugger at all. That is Chromium's rule for blocked sites.
- For an extension that reads all sites, Chromium has one switch for all of them, not one for each site.
- Ask what an extension can do, never which one it is. The only list of names is for the offer to turn Nua's passwords off after a known password extension was added.
- The first profile keeps the folder name `Default` for good, and no other one gets it. Apple's list of browsers has a field for the folder of extensions, so another name would break Apple Passwords later.

## Take back a change to a header

The build goes by the dates of files. When a header that many files include is changed and changed back, giving it its old date saves an hour, but then **everything compiled in between has to go too**: `find out/arm64/obj -newermt <time>` finds it. Otherwise some files know one layout and some another, and pages crash in places that have nothing to do with it.

## Move to a newer Chromium
```sh
scripts/chromium/patch.sh --remove
echo 160.0.8195.88 > chromium/VERSION   # the newest stable Mac version
scripts/chromium/fetch.sh
scripts/chromium/patch.sh               # says which patches do not fit any more
scripts/chromium/build.sh arm64
```
Fix a patch that does not fit in the source itself, then run `patch.sh --export`. Code that Chromium renamed or moved shows up as compile errors in `nua/`.

Worth knowing:

- Compare the headers we use between both versions first. Then build only our own files with `scripts/chromium/build.sh arm64 nua:bridge`. That shows most of what has to change in minutes instead of hours.
- Plan the time: one big version took under an hour of attention and about four hours of building on an M4 with 16 GB (2026-12-23, when there were fewer patches).
- Chromium brings a big version every two weeks, and security fixes every week. Every fourth one is an "extended stable" with fixes for eight weeks. Chromium advises against it where security comes first, because large fixes are sometimes left out. It is the way out when a move takes too long.

## Traps in Chromium

- **Many places in Chromium ask for Chrome's own window (`BrowserView`) directly, and end the app when it is another one.** Nearly all belong to buttons and bubbles that Nua does not have. Look here first when the app ends after a move to a newer version. A permission question, the page after a crash and the warning of a site without encryption all did this.
- **Chromium allows no change to its tabs while it makes one or tells about one.** Put the change off to the next turn of the main loop.
- **A fine picture from Chromium does not prove that the person sees the page.** A tab opened in the background once stayed empty in the window while Chromium had a good picture of it. A check has to look at the window too.
- **Chromium drops clicks and keys until a page has drawn for the first time.**
- **A hidden page that AI uses needs two things to run at full speed:** the focus emulation of DevTools, and the word to Chromium that work goes on in the tab. Without the second one macOS slows the process, and a wait of 20 ms takes about 180. Do not check this only against the same page in view, which can be slowed as well. Both are on only while the page is controlled, because it then costs as much as a page in view and does not sleep.
- **Some routes of Chromium's settings page must stay,** although Nua hides most of it: other pages need the ones of `performance` and `safetyHub`.
- **Chromium's service for saved tab groups has to stay,** because about 80 places count on it and the engine does not start without it. It is told nothing about our groups. A group that it knows and did not save is a mistake for it, and it closes the tabs.
- **Turning off Google's check of downloads can also turn off Chromium's list of dangerous kinds of files.** That happened once. After every change there, try a file that can change the Mac.
