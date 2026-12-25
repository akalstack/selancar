# Every movement, and whether it is right

Checked on 2026-12-24, with WebKit and with painted pages. What touches a page is looked at once more with Chromium.

- **measured:** a test judges positions or pictures of the window, and fails when it breaks. The tests are in `MotionFilmTests`, `MotionCheckTests`, `MovementTests`, `CalmAnswerTests`, `AddressBarTests`, `SmallWindowTests` and `ProfileSwitchTests`.
- **filmed:** pictures of the window were compared once, and there is no test of its own.
- **read only:** the code was read, and nobody saw it move.

The commit is where a fault was fixed. "None" means no fault was found.

## All of them

| Movement | Where | How | Fault | Fixed in |
|---|---|---|---|---|
| Everything Core Animation moves | `LayerMotion` | measured | About one in twenty showed its end for one picture, before it began | 18fa15d |
| Everything that can be pressed again halfway | `Move` in the tests, 13 movements | measured | None. Each goes back from where it is, and nothing runs on | |
| Everything with Reduce Motion | `MotionSettings` | measured | Nothing travels. The turning ring went on when Reduce Motion was turned on meanwhile | 71a67d5 |

## The window

| Movement | Where | How | Fault | Fixed in |
|---|---|---|---|---|
| The AI panel opens and closes, by click and by keyboard, in about 0.2 s since 2026-12-25 | `StageView`, `ChatSurface` | measured with the slower spring | The page was laid out before or after the panel, and flashed | 18fa15d |
| The sidebar opens and closes, left and right | `StageView` | measured | The same | 18fa15d |
| The sidebar looks in from the edge | `StageView.peek` | measured | None | |
| A pinned tab, or pages side by side, is chosen in the list | `TabStrip.field` | measured | The highlight of the list traveled to it and lay on its background. There is no such highlight since 2026-12-25 | 803be8f |
| The tabs move to the top and back | `StageView.fitTabs` | measured | They lay over the address on their way | 18fa15d |
| A page changes its size | `PageFit`, `PageHost` | tests written, not measured yet | It moved and blended together with the panel. Since 2026-12-25 it has its new size at the click, and only the panel slides, into a room that has its color already (the owner) | |
| A real page with a bar at its top, or wider than the window, grows | `PageFit` | not measured anew yet, also not with our Chromium | The new strip was white for 40 to 80 ms, see 9c68f19. Now it has the color of the page until the page has drawn itself | |
| Pages come beside each other | `PagesView` | measured | The new one faded in over dark ground | 18fa15d |
| A page beside another one closes | `PagesView` | measured | It left a hole | 18fa15d |
| The line between pages, the edge of the sidebar and of the panel follow the hand | `SurfaceEdge`, `PageDivider` | measured | None. Nothing glides behind the hand and no picture covers the page | |
| These lines light up below the pointer | `SidebarViews`, `PagesView` | measured | One lit through what covered it, and one that was lit when it went away came back lit | 71a67d5 |
| Another page beside others becomes the active one | `PaneBarView`, `StageView.arrangeAddress` | looked at in pictures, not measured | None. Only the ink of the bars changes, within 0.12 s. No bar has a field at rest since 2026-12-25 | |
| A tab is dragged beside a page | `HeldPage`, `GhostView` | measured | None | |
| The full chat becomes the panel, and back | `ChatSurface.cross`, `StageView.crossing` | tests written, not measured yet | Each part was smooth when it was measured alone, but the chat, the page, the live picture, the address and the input all went their own way at once (the owner, 2026-12-25). Now one edge moves over a page that stands still, for about 0.25 s: old words out, edge, new words in, live picture and **Show page** last | |
| A task opens over its page, and back | `TaskList`, `TaskTabs` | measured | None | |
| The list of tasks slides aside | `TaskList` | measured | None | |
| Another profile, by click or keyboard | `BrowserWindow.show` | measured | The old one was there for one picture with half of its light gone, and the light grew again | c785fc4 |
| Another profile, by a letter at the bottom of the sidebar | `ProfileRowView`, `BrowserWindow.show` | measured | None. The page and the chat are there at once, the list of tabs fades in within 0.12 s | |
| Another profile, with Shift and the wheel of a mouse | `ProfileSwipe.step`, `WheelSteps` | test written, not measured yet | The way of the trackpad from the place at rest. One turn is one profile, and 0.3 s pass before the next | |
| Another profile, with two fingers | `ProfileSwipe` | read only | None found. Needs a real trackpad | |
| Setup opens into the window | `BrowserWindow` | measured | Its words shone through the window | c785fc4 |
| The steps of setup, and its small window | `SetupView`, `WindowPicture` | read only | None found | |
| A window closes in the middle of a movement | `PageFit` | measured | None | |

## Switching

| Movement | Where | How | Fault | Fixed in |
|---|---|---|---|---|
| To a tab with the same chat, another chat, no chat, a full chat, a list of tasks, pages side by side, a new tab, a sleeping tab | `StageView.arrange` | measured | Chat, address, light, AI button and new tab faded for 170 ms each time | 18fa15d |
| The background of the chosen tab | `TabStrip` | test written, not measured yet | None by design. It no longer travels: it is behind the new tab in the same picture as the page (the owner, 2026-12-25). A name keeps its weight, ink and place | |
| The text in the input | `InputBarView` | measured | It came one picture late | 18fa15d |
| The old page until the new one is drawn | `PageHostView.swap` | measured | None. It stays about one picture | |
| Another window, or back from another app | `LogoView`, `GlowView` | measured | The S and the light jumped back, and began anew each time. The S stands still since 2026-12-25 | 71a67d5 |

## Address, command window and small windows

| Movement | Where | How | Fault | Fixed in |
|---|---|---|---|---|
| The address opens where it stands, and closes | `AddressBarView`, `CommandBarView` | measured | None | |
| A click on the domain and the title | `AddressHead`, `CommandBarView` | test written, not measured yet | None by design. The glide from the middle is gone (the owner, 2026-12-25): the domain stays, and the address takes the place of the title in one step | |
| The toolbar takes the color of the page | `StageView.showTint`, `PageHost.showTint` | test written, not measured yet | One step, no fade. With another tab it waits for the picture of the new page. On a page that loads it follows the first picture by the time one small look at the page takes | |
| The title of the next page comes | `PageModel.heading` | test written, not measured yet | There at once, without a fade, and never beside the domain of another site | |
| The command window opens and closes | `CommandBarView` | measured | The box crossed the page on its way, which showed once the veil got lighter. It appears where it belongs now. Closed at once, the veil jumped to its darkest | 2026-12-25 |
| The command window becomes the first message | `MessageFlight` | measured | None | |
| An address or a search opens, from there or from a new tab | `ShellModel.load`, `StageView.keepGround` | tests written, not measured yet | The box flew to the address bar and pulled the eye away from the page (the owner, 2026-12-25). Nothing travels now, and the ground of the new tab stays until the page is painted | |
| The address lights up below the pointer | `AddressBarView` | measured | It lit together with a button that lay over it | 71a67d5 |
| The panel of the site | `SitePanel` | measured | None | |
| Find in the page | `PageTools` | measured | None | |
| Lists beside the input | `PickerView` | measured | A long list ended in the middle of a row, and the chosen row could lie at the cut | da01d3e |
| What AI did | `ActivityList` | measured | It opened before it knew its steps, about one and a half rows high | da01d3e |
| A look at a file or a tab | `CardPreview` | read only | It opened at one size and jumped to another | da01d3e |
| Problems of a page, the words of a skill, questions of extensions | `FadingScroll` | measured | Lines were cut through the middle | da01d3e |
| Saved passwords below a field | `PasswordsOnPage` | read only | The same | da01d3e |
| Skills, routines, memories and the Gallery | `FadingScroll` | read only | The same | da01d3e |
| Names of buttons | `HoverLabels` | measured | From one button to the next it slid over and faded in anew. Found by the owner, because it was only looked at alone | 984b53c |

## The chat

| Movement | Where | How | Fault | Fixed in |
|---|---|---|---|---|
| A message leaves the input and becomes a bubble | `MessageFlight` | measured | None | |
| An answer leaves its card | `MessageFlight` | measured | None | |
| The question glides near the top | `Reading` | measured | None | |
| New lines fade in | `AnswerView` | measured | None. No line moves after it was seen | |
| Steps open and fold | `WorkView` | measured | None | |
| The light over the line about the work | `LightText` | measured | It ran on in a window nobody saw | 71a67d5 |
| The arrow to the newest text | `ReachButtons` | measured | None. The text goes on beside it, and nothing shows through it or behind the input | |
| Buttons below an answer | `TranscriptView` | read only | None found | |
| Cards of files and tabs in the input | `InputBarView` | read only | None found | |
| Something is held over the chat | `ChatDrop` | measured | None | |
| The live picture of a task, in the panel and at the top right of a full chat | `LivePicture` | read only | It lit up through what covered it | 71a67d5 |
| The pointer and the mark of AI on a page | `PageHost`, `ChatController` | read only | None found | |

## Tabs, notices and cards on the page

| Movement | Where | How | Fault | Fixed in |
|---|---|---|---|---|
| A tab opens, closes, is pinned or not | `TabStrip` | measured | None | |
| Tabs become a group, it folds, opens and goes | `TabStrip`, `TabParts` | measured | None | |
| Tabs go to Earlier, and it opens and closes | `TabStrip` | measured | None | |
| A tab is dragged in the list | `TabStrip` | read only | None found | |
| The ring while a page loads | `LoadingGlyph` | measured | It ran on in a window nobody saw | 71a67d5 |
| A notice comes, changes and goes | `NoticeView` | measured | None | |
| A site asks, and is answered | `PageTools` | measured | None | |
| Passwords and codes ask | `PageTools` | read only | None found. They come in as the question of a site does | |
| Downloads and updates in the toolbar | `KeptButtons`, `StageView.arrangePlayer` | read only | They stood after back and forward and pushed the address aside. Since 2026-12-25 they are at the other end, and the address only gives way there | |
| The empty tile for pinned tabs goes away, and the dashed one while a tab is held | `TabStrip.pinPlace` | read only | The rows below move once, when the hint is closed. When a tab is held nothing moves for the tile | |

## From one to the next

What shows for one thing, and then for another. The tests are in `NextOneTests` and film the way between the two, also in the middle of a fade.

| From one to the next | Where | How | Fault | Fixed in |
|---|---|---|---|---|
| The names of two buttons | `HoverLabels` | measured | It slid over and faded in anew | 984b53c |
| A covered page, on the way to another tab | `PageHost` | measured | It was seen for a moment | 984b53c |
| A pinned tab after an ordinary one | `TabStrip` | test written, not measured yet | The highlight lay on its background. With tabs on top it still did, until it went on 2026-12-25 | 803be8f |
| What a site asks, a password, the find bar, with another tab | `PageTools` | measured | They slid and faded for 200 ms, although only the tab was another one | f9a2148 |
| The input of a new tab, its button and what goes with a question, with another tab | `InputBarView`, `StartView` | read only | They faded, although only the tab was another one | see git log |
| The ring of a page that loads, with another tab | `AddressSite` | read only | It closed over the icon of the next page | see git log |
| What the page of AI says at its bottom, with another tab | `NoticeView` | measured | The same | f9a2148 |
| Two notices of the same kind | `NoticeView` | measured | The card grew or shrank, and its words slid | f9a2148 |
| Two lists over the input | `PickerView` | measured | The one that closed jumped to the place of the next, and lay over the input | f9a2148 |
| What the AI button says | `AssistantButton`, `StageView` | measured | "Needs you" slid in by its whole width | f9a2148 |
| The tabs of a task, with another chat | `TaskTabs` | measured | They folded or opened because the other chat had them so | f9a2148 |
| The arrow to the newest text, and what stands beside it | `ReachButtons` | measured | The button beside it moved aside. Now the arrow floats in the middle and nothing makes room for it | f9a2148 |
| Names below one field and the next | `PasswordsOnPage` | measured | None | |
| The pointer of AI, on another page | `PageHost` | measured | None | |
| The marks of AI on tabs | `TabStrip` | measured | None | |

## Only passing

Color changes at once when the pointer comes. Something new waits until the pointer has rested for 0.3 seconds. The tests are in `PassingPointerTests` and `TaskPanelTests`.

| What would appear | Where | How | Fault | Fixed in |
|---|---|---|---|---|
| The handles between two parts | `SidebarViews`, `PagesView` | measured | They came at once | 984b53c |
| The sign on the live picture | `LivePicture` | measured | The same | f9a2148 |
| Names of buttons, the live picture beside the list, the hidden sidebar | `HoverLabels`, `TaskList`, `SidebarViews` | measured | None. Each has its own wait | |
| Buttons on a tab, an answer, a question and a step | `TabStrip`, `TranscriptView`, `WorkView` | read only | None. They come at once, and nothing beside them moves | |
| Buttons on a tab of a task | `TaskTabs` | read only | The marks beside them moved aside | f9a2148 |

## The S and the light

| Movement | Where | How | Fault | Fixed in |
|---|---|---|---|---|
| The S arrives in setup | `LogoView` | measured | None | |
| The pictures of Skills, Routines, Tasks and Gallery, below the pointer or with the keyboard on them | `FeaturePictureView` | test written, not measured yet | Core Animation moves one part inside each picture, once, in 0.5 s, and back to its first look. Leaving early takes 0.16 s from where it is. The word, the neighbors and the input stand still. Not with Reduce Motion, on battery saving or in a window behind | |
| The S of a new tab | `LogoView` | measured | It swayed for 14 seconds each time. The owner did not like it, so it stands still | 2026-12-25 |
| The arc around the symbol of a chat at work | `WorkArcView` | measured, as the turning S it replaced | It ran on in a window nobody saw | 71a67d5 |
| The light behind a new tab | `GlowView` | measured | It jumped when the window changed its keyboard | 71a67d5 |

## Not built yet

Peek, small windows, translating a page, the floating video, the media player, and the cards for drafts, results and buying. They are in the table of [PLAN.md](PLAN.md) and get a line here when they are made.

## What only an eye can judge

- Two fingers on a trackpad.
- A screen with 120 pictures a second. This Mac shows 60.

## How smooth it is

The same movements before this check (af8d8bb) and after it, twice each and in turn, with the app's own clock on a screen with 60 pictures a second: 177 and 126 of about 7,200 pictures were late before, 188 and 139 after. That is the same. The screen itself was not recorded, because the Mac was locked and the recorder has no permission there. A double click on the empty toolbar is the longest wait, 0.36 seconds: macOS makes the window larger and gives the app nothing to do meanwhile.
