# Stage 4O findings: typing without lag

Written on 23 December 2026.

**In short:** Every letter searched and sorted everything on the main thread, several times, before it could be drawn. With 300 tabs a letter in a new tab took 61 ms in the middle and 119 ms at worst, and in the search of the bookmarks 7 seconds. Now the letter is drawn first and the search runs beside the main thread. In the same measurement a new tab took 4 ms and at worst 20 ms. On a busy Mac some inputs were still late, and the last changes were neither tested nor measured, see [below](#not-tested-and-not-measured).

## What blocked

Found by sampling the release build while a program typed.

| What | Where |
| --- | --- |
| The rows for the bar and the new tab were found on the main thread, several times for each letter | Address bar, command bar, new tab |
| About three quarters of that were two commands, Tidy and Put Others to Sleep. To know whether they can be used, they compared each tab with every other one | The same |
| The whole view of the bookmarks was built again for each letter, with a search in all of them | Library |
| Every letter asked the whole menu whether it is a shortcut, and each command whether it can be used | Every input |
| Every letter drew all 500 lines of a long text again | Chat |
| The app ended when many bookmarks matched. A list that was only worked out when it was read counted wrong | Address bar, command bar |

**How much came from the load:** the main thread's own time was measured apart only in the late runs. In a chat with 500 lines at a load of 7, it computed 9 ms of the 14 ms a letter took, so about a third was waiting for a busy Mac. The version before the change was not measured that way. With little data and a load of 8 to 5 it was mostly fast, so the lag came from much data on the main thread, and a busy Mac made it longer. The load of 40 at which the owner felt it was not measured.

## Before and after

Release build, 60 Hz, a program that types on a clock of its own. From the key to the turn of the main thread that sends the letter to the screen. "Late" is more than two frames, 33 ms.

**Much:** 300 tabs, 100,000 pages of history, 2,000 bookmarks, 200 chats, all made up. Load 15 to 12 before, 9 to 5 after, so a part of the difference is the calmer Mac.

| Input | Middle before | Middle after | Slowest before | Slowest after | Late before | Late after |
| --- | --- | --- | --- | --- | --- | --- |
| Address bar | 27.6 ms | 3.5 ms | 49.8 ms | 18.7 ms | 2 | 0 |
| Command bar | 30 ms | 3.3 ms | 52 ms | 14.6 ms | 8 | 0 |
| New tab | 61.5 ms | 4.2 ms | 119 ms | 19.6 ms | 29 of 32 | 0 |
| New tab, key held | 52.7 ms | 10 ms | 172 ms | 13 ms | 40 of 40 | 0 |
| Chat with 500 lines | 363 ms | 44 ms | 539 ms | 53 ms | 8 of 8 | 8 of 8 |
| Search in history | 50.6 ms | 10 ms | 80 ms | 21 ms | 7 of 10 | 0 |
| Search in bookmarks | 7066 ms | 7.7 ms | 7280 ms | 13.3 ms | 10 of 10 | 0 |

**Busy:** the same, while a page loads again and again and an AI writes. There were two runs after the change, and they do not agree. The app was the same but for clocks added to the measurement, so what made the first one slow is not known. "Middle / slowest", late letters behind it.

| Input | Before, load 12 to 8 | After, first run, load 5 | After, second run, load 6 to 8 |
| --- | --- | --- | --- |
| New tab | 427 / 1644 ms, 30 late | 6.6 / 9 ms, 0 late | 3.9 / 23 ms, 0 late |
| New tab, key held | 165 / 583 ms, 40 late | **83 / 504 ms, 26 late** | 5.1 / 15 ms, 0 late |
| Chat with 500 lines | 49 / 62 ms, 8 late | 43 / 57 ms, 8 late | 10 to 14 / 28 to 41 ms, 0 to 1 late |
| Search in bookmarks | 48 / 136 ms, 7 late | **249 / 316 ms, 8 late** | 12.5 / 67 ms |
| Search in tasks | 12 / 27 ms, 0 late | 4.4 / 35 ms, 1 late | **28 / 75 ms, 3 late** |

With little data every input was fine, except for some single late letters in the chat, the names of groups and the search in history, at the moment the load went from 5 to 8.

**The goal is not shown to be met.** 99 of 100 letters within two frames and none over 50 ms held for the address bar, the command bar and a new tab with much data. It did not hold for a held key, the search in bookmarks and the search in tasks on a busy Mac, nor for 500 lines in the runs above. Two changes came after the last measurement: the menu is not asked for plain letters, and the list of tasks does not move its rows during a search. Whether they are enough is not known.

## How it works now

- `LiveSearch` takes a question and lets the letter go to the screen first. Then it takes plain values and searches on another thread. There is one search at a time, a newer one ends the older one, and the old rows stay until there are new ones.
- Return, Tab and the arrow keys wait for the rows of what is typed now, and never use an older row. Return for an address does not need rows and goes at once.
- `SearchCount` counts searches on the main thread, and tests fail when there is one.
- A long text grows to about eight lines and at most a third of the window, then scrolls in its box.

## Not tested and not measured

The owner stopped all tests on 2026-12-23, to run them once everything is on main.

**Passed before that:** the rules (262), the AI core (245), layers, scripts and style, on the typing work before the last merge. In the box tests, all but one passed on an earlier version.

**Known to have failed the last time it ran:** `InputBoxTests/pasted text stays in its box`, with 500 lines, after undo. The cause was found and fixed in a small program with 9, 50 and 500 lines. The test itself did not run again.

**Never run on this code, look here first:**
- `TypingTests`. 10 of 12 passed on an earlier version. The other two typed a space after "@", which ends the name, so those tests were corrected and not run again
- `SkillTests`. The "/" list is now searched beside the main thread too, and two tests wait for it. Never run
- `AIOffTests`, `RoutineTests`, `RealAITests` and `ChatInputTests`, which use the bar or the lists
- `MovementTests` and `make bench`
- That a test fails when a search is put back on the main thread. The tests are written for it, but nobody has tried it

**Never measured:**
- The debug build of `make dev`
- The "/" list and the search for an AI model
- What changed last: the menu is no longer asked for plain letters, the list of tasks does not move its rows while somebody searches, and the merge with Stage 4D
- Pictures in light and dark after the line with the text cursor was moved out of the soft edge
