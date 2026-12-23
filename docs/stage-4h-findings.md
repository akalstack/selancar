# Stage 4H: Tasks on the right, a calm answer, and profiles in one window

What was built, what was chosen, what was measured and what was not tested. The plan is [section 2](PLAN.md): "Watch the AI, or keep browsing", "Switching profiles", and "Motion" in section 4.

## Tasks

- **One source of truth.** The button, the list, the marks and the panel all read the same task state of the chat. A page AI opened belongs to its chat (`aside` in `TabList`), so it cannot appear among the tabs by mistake.
- **A click on a task opens its chat, always.** `openTask` decides by what is in view, as the table in the plan says. Before, the page of task A in view led a click on task B back to A. The test for it failed first, with the keyboard and from the menu bar, in every shape of the window.
- **On the start page** a task opens as a full chat, because there is no page to stand beside.
- **The live picture** is the real page, drawn small. It is not drawn while hidden, and it wakes no sleeping tab.

## Messages that move

- **One reusable movement**, `MessageFlight`. The bubble is laid out once at its final place. A finished layer moves there and changes from the look of the input or the card to the look of the bubble. Text is never laid out again, so it cannot wrap differently.
- It is sent before the movement begins. A second message can leave while the first one moves.
- Out of view, long text or Reduce Motion: a fade.
- **Known limit:** the input writes with 16 points and the bubble with 14, so the words change their size on the way, as one picture.
- Only cards with a question move their answer. Approval cards never do. Stage 4D uses the same for its cards.
- A message sent while AI works waits as "Sent next", and moves there.

## A calm answer

- **The room below the question is as high as the view**, and stays until the next message. So the answer grows into empty space and nothing scrolls.
- **Text appears line by line**, when a line is full, or 0.3 seconds after its words arrived. Before, it appeared word by word. The old tests of that rule (`TextPaceTests`) are now `LinePaceTests`: the rule changed, they were not weakened.
- A last word without a space after it is held back until the answer is complete or 0.3 seconds have passed, so no word jumps to the next line.
- **Known limit:** an open `*` or `` ` `` is shown as it is until its partner arrives. Within that one line, letters can then move sideways. No line moves up or down.
- **The status line is outside of the scrolling text.** The steps, once opened, stay in the chat and fold before the first line.

## Sound

- WebKit has no public way to mute a page. `_setPageMuted:` is used when it is there, and nothing happens when it is not. Chromium can do it, but our bridge does not offer it yet, see [what is deferred](DEFERRED.md#stage-4h).
- A tab AI opened is heard once the person turns the sound on, keeps the tab or takes it over.

## The light theme

- The rim of macOS glass was the hard line. In the light theme it is cut away, and a soft shadow takes its place. Increase Contrast draws a clear line instead. The dark theme is the same to the pixel at the edge of the sidebar.
- The address bar at rest is 3.5 % darker than its surroundings. Before, it was 5.5 %.

## Profiles in one window

| What | How |
| --- | --- |
| Each profile keeps its own `StageView` and `ShellModel` | Switching only changes which one the window shows, so nothing loads, scrolls or gets lost. What is away is hidden, takes no focus and draws nothing |
| A swipe | Finished pictures of the tabs beside it follow the fingers. The other profile is only made when the hand lets go |
| Closing a window | Closes the tabs in view there. The other profile of that window moves to another window with all its tabs |
| The next start | A window comes back with the same profiles, and the same one in view. Older files are read as before |
| Private windows, and one profile only | No swipe, no shortcut, no rule and no menu item |
| "Always open this site in" | Only for an address the person types, clicks or opens from another app. Clicks are told apart by the press of the mouse on the page in the last 1.5 seconds. Never for forms, forwarding, sign-ins for another site, scripts, AI or routines |

- **One new setting**, the tint of the sidebar, because the plan says that it can be turned off.
- On Chromium each profile is an engine of its own. When a profile moves to another window, its pages move first and only then the old window is let go.
