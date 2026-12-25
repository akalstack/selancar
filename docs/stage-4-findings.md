# Stage 4 findings: smooth, usable by everyone, and quiet

The smoothness part of Stage 3 and the accessibility and battery checks of Stage 4. Written on 23 December 2026. Connectors and routines have [findings of their own](stage-4b-findings.md).

**In short:** The app does much less while something moves, no frame is missed on this 60 Hz screen, and it can be used by keyboard and by ear. An idle window uses about 0.02 % of one processor core. The strict goal of 4 ms is met by some movements and not by all: the first frame of something new still takes up to about 20 ms, and [the reasons are below](#what-still-misses-the-target). 120 Hz, a real ear and an unlocked screen are not proven.

## Smoothness

**The target:** none of our work takes the main thread longer than 4 ms while something moves, and no frame is missed.

**How it was measured:** release build, 60 Hz (this screen offers no more), screen locked, 10 cores. "Before" is main as it was when this work began, with the counters added. Old and new took turns for every group of movements, so both had the same Mac.

Calm Mac, load 2 to 5:

| Movement | Longest block | Blocks over 4 ms | Views built | Surfaces laid out |
| --- | --- | --- | --- | --- |
| AI panel open and close | 6 → 6 ms | 7 → 5 | 0 → 0 | 58 → 63 |
| AI panel interrupted | 5 → 8 ms | 4 → 11 | 0 → 0 | 112 → 110 |
| Sidebar hide and show | 10 → 7 ms | 24 → 3 | 0 → 0 | 200 → 28 |
| Double click on empty toolbar space | 358 → 359 ms | 3 → 2 | 82 → 84 | 1155 → 778 |
| Sidebar interrupted | 9 → 8 ms | 44 → 6 | 0 → 0 | 225 → 76 |
| Command bar open and close | 36 → 21 ms | 19 → 16 | 732 → 4 | 215 → 229 |
| Command bar interrupted | 15 → 14 ms | 24 → 17 | 444 → 8 | 136 → 124 |
| Command bar by keyboard | by keyboard, at once |  | 418 → 125 | 1598 → 595 |
| Tabs to the top and back | 12 → 13 ms | 27 → 21 | 106 → 100 | 163 → 161 |
| Switch tabs by click | 14 → 16 ms | 15 → 17 | 113 → 133 | 396 → 403 |
| Switch tabs quickly | 13 → 14 ms | 10 → 13 | 168 → 198 | 261 → 237 |
| Switch tabs by keyboard | by keyboard, at once |  | 68 → 88 | 68 → 49 |
| Open and close tabs | 8 → 6 ms | 24 → 10 | 117 → 131 | 906 → 519 |
| Reopen while closing | 18 → 23 ms | 22 → 15 | 198 → 214 | 678 → 343 |
| Hold a tab beside the page and drop it | 21 → 14 ms | 10 → 5 | 133 → 139 | 379 → 281 |
| Line between pages | 10 → 2 ms | 32 → 0 | 1152 → 0 | 1892 → 184 |
| Pages change places | 13 → 16 ms | 5 → 3 | 27 → 29 | 181 → 128 |
| Leave and return to the pages | 15 → 19 ms | 19 → 20 | 115 → 135 | 268 → 254 |
| Fold and unfold a group | 11 → 6 ms | 21 → 10 | 96 → 78 | 338 → 264 |
| Sidebar width | 16 → 7 ms | 20 → 26 | 315 → 315 | 620 → 564 |
| Sidebar over the page | 6 → 4 ms | 6 → 0 | 0 → 0 | 28 → 28 |
| New tab, ready to type | by keyboard, at once |  | 157 → 183 | 1750 → 530 |
| Ask, and the page slides in | 9 → 8 ms | 25 → 11 | 86 → 81 | 1364 → 419 |
| Chat and page interrupted | 20 → 14 ms | 101 → 35 | 160 → 163 | 3073 → 877 |
| Stopping | 9 → 11 ms | 4 → 6 | 57 → 63 | 766 → 274 |
| Typing holds the page back | 14 → 12 ms | 34 → 6 | 97 → 89 | 1541 → 529 |
| Leaving halfway | 17 → 11 ms | 22 → 2 | 141 → 149 | 1357 → 552 |
| A long answer in bursts | 25 → 22 ms | 75 → 89 | 221 → 221 | 1171 → 709 |
| Reading back while text arrives | by keyboard, at once |  | 125 → 125 | 318 → 315 |
| A hundred steps | 29 → 33 ms | 641 → 629 | 278 → 282 | 1758 → 1313 |
| Drag a tab and throw it | 11 → 11 ms | 11 → 5 | 261 → 240 | 483 → 237 |
| Catch a tab while it settles | 17 → 15 ms | 4 → 1 | 168 → 161 | 300 → 181 |
| Drag to pin and back | 14 → 14 ms | 17 → 7 | 342 → 323 | 498 → 314 |
| Tab list with 300 tabs | 23 → 21 ms | 16 → 16 | 16 → 16 | 398 → 236 |
| Search in 300 tabs | 12 → 16 ms | 27 → 27 | 0 → 0 | 60 → 60 |
| Loading | 26 → 31 ms | 5 → 4 | 29 → 36 | 1103 → 266 |

- **No frame was missed on the screen, in either build.** Two more rounds at a load of 25 to 60 missed 3 frames before and none after.
- **Calm is not faster.** Single blocks are as long as at load 10, most likely because an idle Mac runs its processor slower. The counts of views and surfaces are the honest measure of what changed, and they are the same at any load.

Over a page that keeps the processor and the graphics busy without a pause, in light, load 9 to 10:

| Movement | Longest block | Blocks over 4 ms |
| --- | --- | --- |
| AI panel open and close | 3 → 3 ms | 0 → 0 |
| Sidebar hide and show | 7 → 2 ms | 22 → 0 |
| Sidebar interrupted | 6 → 2 ms | 20 → 0 |
| Command bar open and close | 32 → 19 ms | 5 → 4 |
| Tabs to the top and back | 5 → 4 ms | 4 → 1 |
| Switch tabs by click | 6 → 6 ms | 1 → 1 |
| Open and close tabs | 17 → 5 ms | 17 → 4 |
| Line between pages | 7 → 1 ms | 2 → 0 |
| Sidebar width | 6 → 6 ms | 61 → 60 |

No frame was missed on the screen in either build. On a 60 Hz screen a frame has 16.7 ms, so most of the old blocks did not show either. They would at 120 Hz.

### What was slow, and what was done

| Cause, found with the profiler and the counters | Change |
| --- | --- |
| `withAnimation` has every surface that reads the change laid out on every frame, also when nothing on it moves | Such surfaces are "calm": they only play animations of their own |
| The address bar was animated by SwiftUI in every movement of a sidebar or panel | Core Animation moves it, as the other large surfaces |
| All rows of the command bar were built again on every frame of its opening | They are built once, and kept while it is closed. A second after a page has come to rest they are made ready |
| Finding matches for the command bar compared text again and again | The words of each candidate are kept. Same results, tested |
| The loading ring was drawn by SwiftUI on every frame of a load | Core Animation turns it: 1101 → 240 layouts for one load |
| Surfaces out of sight followed every animation | They wait, and catch up once, still out of sight |
| The line between two pages had the whole window follow the pointer | Only the two pages do: 1892 → 272 layouts |

Nothing was made shorter, simpler or plainer for a number. **Tried and taken back:** letting empty surfaces rest while the sidebar's width is dragged. It saved 40 % of the layouts and no time.

**Counting keeps it that way.** `MovementTests` count the views that are built and the surfaces SwiftUI animates during a movement. That does not depend on how busy the Mac is, so it fails the moment a change adds work.

### What still misses the target

- **The first frame of something new.** The command bar, the tab list, Settings and the Library build their rows with SwiftUI before they move. Settings and the Library take one block of about 30 ms when they open, with nothing moving yet.
- **Dragging the sidebar's width.** Every title gets a new width, and SwiftUI works on that in every frame. The time is spread over many small parts, with no single cause left.
- **A chat that takes a hundred steps in a few seconds.** The list moves with every step. A real AI is much slower than this test.
- **Setup:** 5 to 11 ms in 89 of 223 blocks at load 11, no missed frame. It draws a small window that changes with every choice, and is seen once.
- **Double click on the toolbar:** macOS zooms the window in a loop of its own, about 360 ms.

## Accessibility

Tests walk the tree of the real window, the one VoiceOver reads: every place of the window, setup, all pages of Settings, the Library, approval cards, downloads, find and the question of a site. Every control has a name, a place and a size that can be hit.

| What was wrong | Now |
| --- | --- |
| Tabs, the address, the input and the handles were announced as dimmed | They say that they can be used |
| After the command bar closed on a new tab, the keyboard belonged to nothing | It goes back to the input |
| The sidebar's width and the line between pages needed a mouse | Commands, and actions for VoiceOver |
| A finished answer was not announced | Its beginning is read once, when it is complete |
| "Allow once" said nothing about what is allowed | The card has the question as its name, and the button as its hint |
| Quiet text, warnings, switches that are off, and group colors were too faint in places | At least 4.5 to 1 for text and 3 to 1 for controls and marks, in both themes, and on glass over a black and a white page. A test works it out from the colors |
| Text of empty fields and small words in Settings used faint greys of the system | They use ours, measured in pictures. SwiftUI drops the color of a `prompt` in an app linked for the SDK of macOS 14, so `PromptField` draws these words itself |
| Increase Contrast changed little | Stronger text, solid edges, and a line around the open tab |
| Marks of AI at work relied on color | Each has a symbol and words of its own with Differentiate Without Color |
| With fewer than twelve tabs, the list could draw over the bottom edge of the sidebar in a small window | It is cut off by its real height |

- **Routines, connectors and dragging into the chat** are part of it: the window of routines and its editor, the connectors in Settings and the page for a new one. What is dragged into the chat can also be added with the plus button of the input, or by typing @ for a tab. Dragging over the chat builds no view, and a step takes half a millisecond even with 3 MB of text.
- **A window of 760 × 480** with names without an end, Arabic, Japanese, emoji and stacked accents: no button leaves the window or lies on another. A test checks it with the tabs on both sides.
- **Reduce Motion, Reduce Transparency, Increase Contrast and Differentiate Without Color** were chosen inside the app. The Mac's own settings were never touched.
- **Larger text:** macOS has no setting that reaches apps of other makers, and SwiftUI's own text sizes do nothing on a Mac. Pages can be zoomed. A text size for chats would be a feature of its own, and is on the list for the owner.

## Battery, memory and start

`make idle` measures what the app uses while nobody touches it. One minute each, load 8 to 14:

| Window | AI on, unused | Pretend AI |
| --- | --- | --- |
| A new tab, seen | 0.009 %, 0.1 wakeups a second | 0.025 %, 0.2 |
| Four pages, seen | 0.015 %, 0.9 | 0.009 %, 0.9 |
| Covered | 0.019 %, 0.9 | 0.012 %, 0.8 |
| Hidden | 0.032 %, 1.0 | 0.010 %, 1.0 |
| Minimized | 0.019 %, 0.8 | 0.012 %, 1.1 |

| Other states, 45 seconds each, load 2 to 4 | |
| --- | --- |
| AI off, a new tab | 0.011 %, 0.2 wakeups a second |
| AI off, four pages | 0.006 %, 0.7 |
| AI off, covered | 0.017 %, 1.2 |
| Three routines waiting, a new tab | 0.010 %, 0.2 |
| Three routines waiting, hidden | 0.002 %, 0.1 |

- **No animation is left running** in an idle window. The logo stands still, the light of a new tab breathes twice and rests, the cursor rests after ten seconds, and light and cursor stop when the window is covered.
- **Low Power Mode:** the look for tabs that may sleep comes every five minutes instead of every minute, and the logo stays still. Movements stay as they are.
- These numbers are the app itself. Pages have processes of their own, and what a site does there is the site's.

**Memory of the app:** 36 MB with a new tab, 50 MB with 1000 sleeping tabs, 57 MB with 50 pages awake.

| Opened and closed in one run | App afterwards |
| --- | --- |
| 3 tabs, then 100 more | 54 → 51 MB |
| 3 windows, then 40 more | 57 → 58 MB |
| 20 private windows | 61 MB |
| 30 chats | 59 MB |

Two leaks were found and fixed, and `LettingGoTests` watch for them:
- **A closed window kept its list of tabs for good.** One closure held the list it belonged to.
- **The page closed last stayed in memory, with its process,** until the list of tabs changed again. After closing one heavy tab, that could be hundreds of megabytes.

**Start to a window that takes typing:** the app's own part went from 789 to 565 ms (middle of 14 starts each, taking turns, load about 30), at best from 487 to 369 ms. Surfaces that show nothing yet now wait until after the first frame. The first start of a fresh build takes 2 to 3 seconds, because macOS checks it. A start after a restart of the Mac was not measured.

## Not proven

- **120 Hz.** This screen shows 60. The counts say that there is room, but nobody has seen it.
- **By eye, on an unlocked screen.** Recordings were looked at frame by frame. The screen was locked all the time, so an idle window was only told that it is seen.
- **By ear.** Nobody has listened with VoiceOver. The tests read what it would read.
- **Intel.** Nothing was measured there.
- **With Chromium.** All of this is with WebKit. The interface is the same, the pages are not.
- **Why 50 tabs once took 51 seconds to fall asleep,** in a long memory run on a busy Mac. It did not happen again: 15 take 0.1 seconds, and 50 take 0.34 (0.40 before this work).

## Quieter buttons

The window of routines, Settings, the Library and their sheets used the grey buttons of macOS side by side. They have the app's own quiet button now, and at most one filled button for the main thing: Answer, Save, Add. "Remove…" for a routine is in a menu at the other end of the row. Return, Escape, Tab and the names for VoiceOver work as before.

## Problems found on the way

- `make bench` could measure an error page when another program had its port. It takes a free one now, starts the app as the Finder does, and shows the blocks over 4 ms.
- Three older tests left windows behind that saved their session into the next test. They end cleanly now.
