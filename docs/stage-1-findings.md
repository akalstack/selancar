# Stage 1 findings

Stage 1 is built in parts. Part 1A is tabs and layout, part 1B is what a browser needs every day. Written on 23 December 2026.

**In short:** selecting, groups, split view for up to four pages, the sidebar that slides out, the layout choices, the command bar and Apps with unread counts all work with the temporary WebKit engine. So do restoring after a restart, history, bookmarks, downloads, private windows, profiles, sleeping tabs and import. **Waits for Chromium:** passwords, extensions and notifications. **Not proven yet:** how it feels in the hand, VoiceOver by ear, and import from a real Chrome.

## 1A: choices made

The owner asked not to be asked. These were chosen, and all of them are easy to change.

| Choice | Why |
| --- | --- |
| Pages make room while a tab is still held, and letting go only makes it real | The person sees the result before deciding. Pages are not laid out again until they let go |
| A page needs at least 240 by 180 points. Where they do not fit, only the active page shows, with a short note | Nothing is lost: with more room the others come back |
| A held tab that was in view shows the page the person came from below it | Otherwise the tab could only be put beside itself |
| The page handle swaps in the middle of another page, and moves at its sides. Over the tab list it leaves the split view | One handle does everything, and a click on it opens a menu with the same actions |
| Split pages share one row in the tab list and one AI panel | They are one thing to the person. Back stays inside its own page |
| A folded group still shows the tab in view | It is always clear where one is |
| Suggestions need three tabs from the same search or page. "No" three times for one kind ends that kind | Few and useful, never a second question about the same tabs |
| Earlier after three days. Settings can change it or turn it off | Pinned tabs and tabs that play, record or hold unsent text never go there |
| Closing several tabs shows Undo for a few seconds, and Reopen brings back all of them at once | No question before closing |
| Selecting with the pointer shows no ring, the keyboard does | The ring only helps someone who uses the arrows |
| An empty tab or a chat is never part of a split view. In a stack of selected tabs, only the pages open | There would be nothing to show beside the page |
| Tabs on top keep the same groups, splits and keys. Only the arrangement differs | One set of rules in SelancarCore, two ways to place it |

## What an engine must support

Everything goes through `PageEngine`. For Chromium in Stage 0B, these parts are new or matter more now:

- **Several views at once.** Up to four pages are visible and live at the same time, and each one may move and be clipped by the shell.
- **Being invisible without being hidden.** A page in the hand keeps its view at zero opacity.
- `didRenderCurrentSize()` and `snapshot()`: used to hide the moment between a new size and the new drawing.
- `linkCatcher`: asked first about every link dragged over the page, with its place in the window, so a link can open beside the page. When it says no, the website gets the drag.
- `LinkPlacement.beside`: a link opened with Option.
- `activity()`: whether the page plays, records or holds unsent text. Earlier uses it now, and sleeping tabs will in 1B.
- `PageState.faviconURL`: some sites only show news by changing their icon.

## Tab sizes

| | Comfortable (default) | Compact |
| --- | --- | --- |
| Row | 36 pt | 28 pt |
| Between rows | 4 pt | 2 pt |
| Text and site icon | 13 pt, 16 pt | 13 pt, 16 pt |

- **Comfortable keeps 4 pt.** 2 and 3 pt were compared with it side by side, in both themes, with a group and with several tabs selected. An ordinary list looks almost the same and only about one more tab fits, while selected tabs look calmer with 4 pt. The owner wanted a change only if it is clearly better.
- **Compact uses 2 pt.** With 5, 20 and 60 tabs, the current tab, selected tabs and a group next to each other still look separate.
- **Compact keeps 13 pt text.** It reads well in 28 pt rows, and the text does not change its size while the rows glide.
- **No dead space:** the room between two rows is shared by both, and a tab in a group reaches over the padding of the group.
- **Changing the size** keeps the current tab on the same spot of the screen. When it is out of sight, the first visible row stays. Near the end of the list it moves a little, because the shorter list ends. Checked frame by frame in recordings with 60 tabs, also near the end and when turned around halfway.
- **How it glides:** the rows are only shifted while they change, with the same effect that places them, and the list scrolls in one step once they are at rest. Scrolling at the same time made the tab jump near the end of the list.
- **Found on the way:** a long list never followed the current tab or the arrow keys, because SwiftUI could not find the tab to scroll to. AppKit scrolls the list now.

## Motion

Recorded with `scripts/bench.sh`, group `split`.

<!-- numbers -->
Release build, load 25 on 10 cores, display at 60 Hz:

| Movement | Missed on screen while moving | Main thread, 95 of 100 below |
| --- | --- | --- |
| Hold a tab beside the page and drop it | 0 of 110 | 10 ms |
| Line between pages | 0 of 127 | 10 ms |
| Pages change places | 0 of 106 | 2 ms |
| Leave and return to the pages | 0 of 96 | 10 ms |
| Fold and unfold a group | 0 of 123 | 7 ms |
| Sidebar width | 0 of 96 | 34 ms |
| Sidebar over the page | 0 of 115 | 1 ms |
<!-- end -->

- **All behaviour checks passed**, also those of the older groups: tabs, drag, surfaces and the tab list.
- The screen was locked, and Chromium was building. Pages do not always draw by themselves then, so these numbers need one more run on a calm, unlocked Mac.
- **Dragging the sidebar's edge** is the heaviest new movement, because the whole tab list is laid out for every new width. It took up to 34 ms at a load of 25. If that stays on a calm Mac, it needs work before the beta.

## Problems found on the way

- **A page moved by its handle stayed in the air.** Making room hid the view that had the mouse, and AppKit never sent the release. The view now stays and turns invisible.
- **Rows ran through each other when a group folded.** The group's edge now covers its tabs. SwiftUI keeps the first transition of a view, so every tab has the same kind from the start.
- **Closed tabs shrank towards the top of the list**, because the middle of a moved view is not the middle of its layout.

## Tests

- 157 tests for the rules in SelancarCore, and 21 in a real window with pages that show nothing.
- Looked at in pictures: both themes, tabs on both sides and on top, compact size, a small window, one to four pages, Reduce Motion.

## Not tested, or not proven

- **By hand.** Every drag came from a pretend pointer.
- **VoiceOver by ear.** Labels, values and actions exist for groups, lines and handles.
- **Real sites with unread counts**, and real websites that take dropped links themselves.
- **macOS 14 to 26, and Intel Macs.**

## 1B: choices made

Again nobody was asked. All of these are easy to change.

| Choice | Why |
| --- | --- |
| After a crash everything comes back by itself, with a short note | A question would only be one more click |
| After two crashes in a row, the page that was in view stays asleep behind a new tab | It may be the page that causes them |
| A window with only an empty new tab is not restored | There is nothing in it |
| History keeps one row for each page, with the last visit | Short lists and fast search. "Clear the last hour" removes pages that were last seen in that hour |
| Deleted history is also overwritten in the file | Deleted should mean gone |
| Each profile has its own window. One click on its letter at the bottom of the sidebar shows it, and in the toolbar when the tabs are on top or the sidebar is hidden | Work and personal logins never mix in one window |
| A private window uses the bookmarks of its profile, and downloaded files stay | Both are things the person saves on purpose. The new tab says so |
| AI is off in a private window, until **Use AI in This Window**. That chat is gone when the window closes | Private means that nothing is sent anywhere by surprise |
| AI is in one window at a time, and moves by command, in Settings, or when its window closes | Two AI cores would write over each other's chats |
| Zoom and permissions belong to a site, not to a page | It is what people expect |
| What was deleted in Selancar stays deleted when Chrome is followed | Otherwise it would come back every hour |
| Following Chrome brings bookmarks and history, never open tabs | Tabs that appear by themselves would be a surprise |
| A tab let go 24 points or more outside its window moves to the window below it, or to a new one | A quick hand does not open windows by accident. Only between windows of the same profile, because the logins differ |
| A moved tab leaves its chat behind, and stays while AI works in it | AI is in one window at a time |
| A link in an App opens apart only when it leads from the App's own site to another. Forms and scripts stay | Signing in often goes through another site and has to come back |
| Password import is not there | Passwords come with Chromium |

## What changes with Chromium

The shell only talks to `PageEngine` and `BrowserEngine`. These parts were added in 1B, with what WebKit does and what Chromium should bring. **All of them are built since 2026-12-24** ([Stage 4S](stage-0b-findings.md#known-gaps)), and Chromium is the usual engine:

| Part | With WebKit | With Chromium |
| --- | --- | --- |
| `savedState`, `restore` | WebKit's own state, with the scroll position | Chromium's navigation entries |
| Sleeping | The page is closed. A picture and its state are kept | Discarding tabs, as Memory Saver does. `SleepPlan` still chooses which |
| `memoryUse` | The size of the page's process | Chromium's own numbers |
| `find` | Search and mark, and a count by a script | Chromium counts and says which one is in view |
| `zoom` | Kept by Selancar for each site | Chromium keeps it for each site, so our list can go |
| Permissions | Camera, microphone and, on macOS 27, location. Kept by Selancar | Chromium asks for all of them and keeps the answers. Our card stays |
| Notifications | Not possible: WebKit offers them to Safari only | Chromium's, shown by macOS |
| Downloads | Started and stopped. No pause, and none go on after quitting | Pause, continue, and its warnings about dangerous files |
| Profiles | A data store for each profile, and one in memory for private windows | Chromium's profiles and its incognito |
| Passwords and extensions | Not built | Chromium's own |
| `opensApart` | Which addresses belong to one site is estimated from the name | Chromium has the full list of endings |
| Printing | WebKit and the print window of macOS | Chromium's preview, or the same window |

History, bookmarks, the session and import stay ours: they work the same with every engine, and the command bar needs them.

## Memory of 100 tabs

`make memory` opens 100 local pages, lets all but one sleep and adds up what Activity Monitor counts.

| | App | Page processes | Together |
| --- | --- | --- | --- |
| 100 tabs awake | 64 MB | 1321 MB in 101 | 1385 MB |
| 100 tabs asleep | 60 MB | 0 | 60 MB |

- 100 tabs fell asleep in 2.7 seconds.
- **These pages are very light**, about 13 MB each. Real sites often need ten times as much, so they would give back more. The comparison with Chrome waits for the Chromium engine.
- Measured with a debug build.

## Motion after 1B

Release build, groups `tabs` and `split`, load 11 to 13 on 10 cores, 60 Hz, screen locked:

- **2 of 1109 moving frames were missed on the screen**, both while the sidebar slides over the page. All behaviour checks passed.
- **Dragging the sidebar's edge** missed none this time, so its slow frames in 1A came from the busy Mac.

## Problems found on the way in 1B

- **The benchmark never ended by itself**, for the same reason as the next point. It does now.
- **Quitting could hang** when it started from work on the main queue, because saving waited for the same queue.
- **A restored page had no size** until the window was resized.
- **A new tab on a site with its own zoom** opened without it.
- **A download that failed** left half a file behind. It is removed now.
- **A window that closed while AI was starting** crashed the app.

## Tests of 1B

- 200 tests for the rules in SelancarCore, and 59 in a real window.
- **The app was killed twice** while tabs, a group and a page were open. Everything came back with the note, and after the second time the page stayed asleep.
- **Import and following Chrome** ran with a made-up browser from `Tools/demo/browsers.py`: first all bookmarks, then only the new one, also after a restart, and nothing twice.
- Looked at in pictures: Library, downloads, private window, profiles, Settings, import, find bar and permission card, in dark and light, at 760 by 480 points, with tabs on top and with Reduce Motion.

## Not tested, or not proven in 1B

- **A real Chrome profile, and real Edge, Brave, Vivaldi and Opera.** The owner's data was not touched.
- **The real camera, microphone and location questions**, because macOS asks first.
- **A moved tab on the screen.** The Mac was locked, and pages are not drawn on the screen then. The engine's own picture of the page was right.
- **A real printer**, and VoiceOver by ear.
- **The live comparison with Chrome's Memory Saver.**
