# Stage 1 findings

Stage 1 is built in parts. This file starts with part 1A, tabs and layout. Written on 23 December 2026.

**In short:** selecting, groups, split view for up to four pages, the sidebar that slides out, the layout choices, the command bar and Apps with unread counts all work with the temporary WebKit engine. **Not proven yet:** how it feels in the hand, and VoiceOver by ear.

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

## For 1B

- `TabList` holds tabs, groups and splits, and can be written to disk and read back. Nothing is saved yet.
- `activity()` is the check to ask before a tab sleeps.
- Tabs in Earlier are good candidates to sleep first.
