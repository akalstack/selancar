# Stage 0A findings

Written on 22 December 2026. Measured on one Mac: Apple silicon, 10 cores, 16 GB, macOS 27.0.1, **60 Hz display**, while other work kept it busy (load 4 to 17).

**In short:** SwiftUI is fast enough. In the last full run none of 1,310 frames on screen was missed while something moved, and all 20 behaviour checks passed. No part had to move to AppKit. **120 frames per second is not proven**, because no 120 Hz display was available.

## What works

- Browsing real sites with WebKit behind an engine protocol: Wikipedia, Hacker News and Apple's site were tried. Links that open a new window become a tab.
- Vertical tabs: open, close, reopen in the same place, reorder by dragging, pin by dragging.
- One bar for addresses, searches, open tabs and commands.
- An AI panel that opens, takes typing, and says it is not connected.
- Motion settings: automatic, full, lighter and reduced. Reduce Motion, Reduce Transparency and Increase Contrast are followed.
- One app for Apple silicon and Intel (`lipo -archs`: `x86_64 arm64`).
- 30 unit tests for tabs, addresses, the command bar and geometry.

## Motion decisions

| Decision | Why |
| --- | --- |
| The AI panel slides in like the sidebar | Growing out of its button was slower to use |
| Switching tabs and the command bar are close to instant from the keyboard | Nobody should wait for an animation |
| The page is laid out once per panel change, not on every frame | Laying out a page is the most expensive step. A picture of the page covers the moment it changes size |
| A dragged tab carries its own background | A shared highlight could lag behind the pointer |
| Browser shortcuts skip the menu bar | Its flash held up the next frames by about 100 ms |

## Glass

Apple's guidance is to use Liquid Glass sparingly, for navigation and controls, and standard material where people read.

| Part | Material on macOS 26 and later | Why |
| --- | --- | --- |
| Sidebar | Liquid Glass | It is navigation |
| Menus | Whatever the system gives them | They are the system's own |
| Command bar | Standard blur with a strong tint | It lies on the page and holds small text. On glass, the hint text vanished and the page's colours came through |
| AI panel | Standard blur with a strong tint | It will hold long answers |
| Web page | None | It is the content |

Older macOS versions use the standard blur everywhere. Lighter effects, Reduce Transparency and Increase Contrast use a solid colour.

Text stayed readable in light and dark over a test page with bright stripes and bold text.

**Glass can be expensive, depending on where it is.** At first the tabs were inside the glass. macOS then rendered the glass again for every change, and a dragged tab moved only once every 53 ms, about 19 times a second. With the glass as a separate layer behind the tabs, the cost is gone:

| Sidebar | Dragged tab moves every | Missed on screen while moving |
| --- | --- | --- |
| Tabs inside the glass | 53 ms | 0 of 1,309 |
| Glass behind the tabs (now) | 16.6 ms | 0 of 1,310 |
| No glass, standard blur | 16.7 ms | 8 of 1,290 |

The first row shows why counting frames is not enough: the screen refreshed on time while the tab moved in steps. `make bench` now reports both. **Rule: never put moving content inside glass.**

## Frame timing

`make bench` plays every movement in the real app. The app notes when each of its frames is due. A second program records the window and counts the frames that really changed.

| Run | Load | Missed by the app | Missed on screen while moving |
| --- | --- | --- | --- |
| Last full run, with glass | 5 | 59 of 2,507, of which 43 in the system's window zoom | 0 of 1,310 |
| Same build without the measuring square (the recording) | 4 | 54 of 2,521 | 3 of 1,302 |
| Intel build through Rosetta, lighter effects | 6 | 81 of 2,460, of which 44 in the window zoom | 6 of 1,287, all in the window zoom |
| Earlier build, screen unlocked, before glass | up to 16 | 47 of 2,469, of which 44 in the window zoom | 19 of 1,275, of which 12 in the window zoom |

- **Dragging:** the tab was drawn about 13 ms after the pointer moved (median) and within 15 ms for 95% of the events. That is less than one refresh at 60 Hz.
- **Interrupting:** when a movement was reversed or caught halfway, position and speed carried on without a jump, for the tab highlight, tabs, page, panel and command bar. The report flags one spot while a tab is dragged. There the benchmark's own pointer paused for about 70 ms and then moved on, and the tab followed it exactly.
- **Page layouts:** exactly one per panel or sidebar change.

The last runs were made while the Mac was locked. The benchmark sends its mouse and keyboard events inside the app and tells the app that it is active, so the normal code handles them. macOS also marks web pages as hidden on a locked Mac, until the window is recorded.

## Not tested, or not proven

- **120 Hz.** The display runs at 60 Hz.
- **A real Intel Mac.** Rosetta shows that the Intel build runs. It says nothing about how smooth it is on Intel hardware.
- **The final build by hand.** An earlier build was used with a real mouse and keyboard. The final one was driven only by the benchmark.
- **macOS 14 to 26.** Only macOS 27 was available, so the blurred look was checked by switching glass off.
- **Settings window and full screen by eye**, VoiceOver, and more than one display.

## Known gaps

- With more tabs than fit, the list scrolls, but dragging a tab to the edge does not scroll it.
- A site can show an alert or ask for confirmation, but not ask for text.
- Nothing is saved when the app quits. This is on purpose in Stage 0A.
- The app icon is a placeholder until the design is ready.

## Risks

- **SwiftUI animates on the main thread.** In one run with the Mac overloaded (load 23 to 39), a debug build missed about a quarter of its frames. If Chromium keeps the main thread busy, the interface will stutter. Measure this first in Stage 0B.
- **System window zoom** misses frames. macOS animates it and lays out the page on every step.
- **macOS 14 minimum** leaves out Macs that stop at macOS 13.

## What Stage 0B needs from the engine

The shell knows a page only through `PageEngine` in `Sources/SelancarEngine`. Chromium must give it:

1. **An NSView that the shell can size and clip.** It must accept a size different from the visible area, because the page is laid out before or after the movement, not during it.
2. **`snapshot()` in well under 250 ms.** After that the shell stops waiting and changes the size without a cover.
3. **`didRenderCurrentSize()`**, a clear signal that a frame at the new size is ready. Without it the cover fades too early and the page flashes.
4. **State changes sent together** on the main thread: address, title, progress, icon, back and forward, failure or crash.
5. **New windows as pages that already exist**, so that scripts keep their link to the page that opened them.
6. **No work on the main thread** during a movement, and keys that go to the shell before the page.

Still missing from the protocol, and to be designed with Chromium: permissions, downloads, find in page, zoom, page dialogs, profiles, extensions, and handing the tab list to Chromium's own tab model.
