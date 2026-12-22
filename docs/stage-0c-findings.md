# Stage 0C findings

Written on 22 December 2026. Measured on one Mac: Apple silicon, 10 cores, 16 GB, macOS 27.0.1, 120 Hz display. A Chromium build and other work ran the whole time, with a load between 8 and 17, so the numbers below are not from a calm Mac.

**In short:** the new tab, the chat, the first-run setup and the AI switches work, with a pretend AI that is labelled Demo everywhere. The large movements now go on while the app itself is blocked. **Not reached:** the goal of less than 4 ms of work on the main thread during a movement.

## What works

- **New tab.** Logo, greeting, one input, a quiet blue light under it, up to three suggestions and pinned sites. Letters are taken within 15 to 31 ms of Cmd+T.
- **Where Return goes** is decided on the Mac by simple rules, and shown before you press it. Tab changes it. When unsure, it searches.
- **Chat.** The input travels down and becomes the chat. When AI opens a page, the page slides in and the same chat becomes the side panel. It waits while someone types, selects or reads further up, and shows **Show page** instead.
- **How AI shows its work.** One status line, grouped steps, answers that fade in by a few words, questions, approvals, important actions and problems.
- **Setup** in five steps. It plays once, and **Show Setup Again** in the Selancar menu opens it again. The import is a demo and reads nothing.
- **AI switches.** One place decides. A test goes through the real window with AI off and fails if any AI item, menu entry or shortcut is left.

## Decisions

| Decision | Why |
| --- | --- |
| Core Animation moves the sidebar, AI panel, page and input | See the table below. SwiftUI draws what is inside them |
| Setup steps, tabs and the command bar stay in SwiftUI | They are small, and nothing was gained by moving them |
| New words are shown by removing a cover, not by drawing the text again | Lines that are on screen never move, and text stays selectable |
| The sidebar is glass, with a strong near-black or near-white layer on it | Chosen by the owner, because it will also slide over the page. See "Glass" below |
| The address is typed where it is shown, in the same size | The bar used to grow into a larger one. Only below 320 points it still gets wider, or there is no room to type |
| The text cursor in the input stands still after ten seconds, the logo and the light after about fourteen | A blinking cursor made macOS draw the window again on every refresh |
| Buttons in a corner have equal gaps, and a radius that follows the corner | One rule in `Corner.swift`, used by the toolbar, the panel, the input and the command bar |
| The transcript follows its newest line with our own code | SwiftUI's anchor let go of chats that began shorter than the window |
| The greeting and the setup titles use the font of the logo | Everything else stays in the system's font |

## With the main thread blocked

The app was blocked for 200 ms at the beginning of every large movement. Frames missed on screen while something moved:

| Movement | Before (SwiftUI) | Now (Core Animation) |
| --- | --- | --- |
| AI panel, open and close | 40 of 151 | 3 of 189 |
| Sidebar, hide and show | 6 of 90 | 1 of 95 |
| AI panel, interrupted | 8 | 5 |
| Sidebar, interrupted | 5 | 2 |
| New tab to chat to page | not there | 1 of 567 |
| Setup, with its end | not there | 10 of 353 |

## Normal use

| Part | Load | Missed on screen while moving | Main thread, 95 of 100 below |
| --- | --- | --- | --- |
| Tabs | 10 | 11 of 642 | 8 to 20 ms |
| Dragging tabs | 9 | 13 of 473 | 9 to 15 ms |
| Sidebar, panel, command bar, window zoom | 10 | 30 of 1,336 | 2 to 17 ms |
| Page loading | 9 | 7 of 353 | 3 ms |
| New tab, chat and page | 10 | 11 of 553 | 8 to 17 ms |
| Long answer, and 100 steps | 9 | 74 of 2,764 | 6 to 8 ms |
| Setup | 10 | 19 of 341 | 14 to 41 ms |

- **Long answers:** nearly all missed frames are single ones, one every 0.4 seconds. The same beat shows while nothing moves, so it most likely comes from outside the app. An earlier run missed 1 of 2,907, but the chat did not follow its newest line in that build.
- **Setup** misses up to ten frames in a row when a step is built for the first time.
- **A dragged tab** moves every 9.1 ms. The benchmark now sends one pointer event per refresh. Its old timer was slowed down to 35 ms by macOS, which looked like a slow tab.
- **Checks:** all behaviour checks passed in the last run of every group. "Every clicked tab becomes active" failed in 1 of 8 runs, and once the tab group did not finish while it was recorded. Neither happened again, and the cause is not known.

## Glass

The sidebar was solid for a day and is glass again. The same build was measured with both, one after the other, at a load between 15 and 21:

| | Glass | Solid |
| --- | --- | --- |
| Sidebar, hide, show and interrupt: missed on screen | 5 of 213 | 5 of 214 |
| A dragged tab moves every (three runs) | 11.6, 10.3 and 9.1 ms | 8.7, 8.6 and 11.1 ms |
| Dragging: missed on screen (three runs) | 39 of 1,439 | 27 of 1,420 |

- Dragging may cost a little more with glass. The runs differ more among themselves than the two versions do, and both are far from the 53 ms of tabs inside the glass.
- **Color:** the glass alone is grey in the dark theme, because macOS brightens what is behind it. A layer of 78% near black on it gives #08090E to #0F1115. The solid version was #080B12.
- **Text** over a page of bright stripes, white and black: at least 5.5:1 in the dark theme and 4.7:1 in the light one. This was measured in pictures, with the page moved below the sidebar by hand. The sidebar that slides out comes in Stage 1.

## The tab list and the address bar

- **Tried with** 0, 1, 3, 30 and 300 tabs, very long titles, no site icons, the narrow side panel and both themes. The list stays inside the window and off the input.
- **300 tabs:** opening it misses 2 of 190 frames on screen, and searching 17 of 84, at a load of 21. The list needs up to 90 ms of work once when it opens, and up to 78 ms for a letter (95 of 100 pieces of work stay below 27 ms). The first version let SwiftUI scale the list, which laid out the whole window again on every frame. Now Core Animation does it.
- **Return in the address bar** opened a row when the pointer happened to rest on it. Pointing only lights a row up now, and a test checks that Return goes to the address.
- **Recent pages** are those of this run. Nothing is written to the disk yet.
- **Adding a whole group** of tabs is missing, because groups come in Stage 1.
- An address bar narrower than 320 points still gets wider when it opens, or there is no room to type.

## Not built

**Watch** (follow the AI, or keep browsing) and the marks on tabs are planned in PLAN.md, but not started. Until then, a page that AI opens still comes into view by itself when the person is not typing, selecting or reading.

## An idle new tab

- **Processor:** 0 to 0.2% for the app at rest, up to 1.5% while the logo and the light move.
- **Graphics:** in a steady series, macOS spent about 7% of the time drawing with an ordinary page in front, 29% with only the text cursor blinking, and 48% with logo and light moving. At rest the new tab now has no running animation at all.
- A repeat after that change was not usable: other apps used the graphics chip as much without Selancar as with it. The shares are also read at a low clock speed, so they look higher than the power they cost.
- The light does not move with Reduce Motion, on Low Power Mode, or when the window is not in front.

## Not tested, or not proven

- **120 frames per second.** The numbers are close, but this Mac was never calm.
- **Less than 4 ms on the main thread.** Asking a question takes up to 80 ms in one piece, spread over many SwiftUI views.
- **macOS 14 to 26, and Intel Macs.** Only macOS 27 on Apple silicon was available.
- **VoiceOver by ear.** Labels and order were read by a test, not listened to.
- **A real AI.** Speed, errors and sign-in are pretended. The sites in the demo steps are made up, and only the wave question opens real pages.
- **Saving.** Chats and tabs are gone after quitting. Only the choices for AI and look, and that setup was seen, are kept.
