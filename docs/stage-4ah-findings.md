# Stage 4AH: developer tools in the tab
Written on 2026-12-25. Not built or tested yet: that happens once for all open parts together.

## Chromium already does most of it
Its tools can stand beside a page in every window that says where. Until now ours said nothing, so they always opened in a window of their own. `bridge/docked_tools.cc` says it now. Four functions in one header of Chromium had to become replaceable, which is the whole patch.

- **Chromium draws the edge** between page and tools and tells us where the page goes. So the size, the console, the chosen element and the breakpoints stay when the tools move: it is the same document all the time, and only its place changes.
- **The choice in the ··· menu** is the one of Chromium. The menu bar and the command window press the same switch in the tools, and Chromium keeps the place and the size in the profile.
- **The page is in one view with its tools.** Side by side, a look at a link and a tab moved to another window needed nothing new, because they all move that view.

## In a narrow place
Below 700 points the tools stand at the bottom, and from 760 on they go back. The gap between both numbers keeps them from jumping while somebody holds the edge of the window there. The profile still keeps what was chosen. Who puts them beside a narrow page on purpose keeps them there until the page was wide once.

When they are opened in a narrow place, they appear at the chosen side first and go to the bottom as soon as they are ready.

## What had to learn that a page can be smaller than its place
A press on a link, the menu for macros, the suggestions below a password field, the color of the toolbar, the picture of a part and videos over the whole screen. All of them ask `contentPlace` now. The soft change between two sizes is left out beside tools, because a stretched picture would not follow the edge.

## Keys
The browser takes its shortcuts before a page can. While the keyboard is in the tools, those that Chromium's tools use go to them first: Shift-Command-D, Command-F, Command-P and some more, listed in `Shortcut.ofDeveloperTools`. Closing a tab, a new tab, the address and opening or closing the tools work everywhere.

## Who gets in
Only the person: a menu, a shortcut, the command window or **Inspect** in the menu of a right click. AI, macros and routines have no command for them. They open on addresses of the web, files and extensions, never on Selancar's own pages. The bridge checks that, not the interface.
