# The look of Selancar

The rules every view follows. The values are in the code, in one place each, and views have no numbers of their own for these things.

## The idea

A window is **one ground with sheets on it**. The ground belongs to the theme. The sidebar is glass on that ground, so its color shines through. The page is a solid sheet, and the toolbar is the upper part of it, because back, reload and the address belong to the page. The AI panel is a second sheet of the same kind. Nothing else has an outline.

What is nearer is lighter. In the light that is a soft shadow, in the dark a little more light on the surface, because nobody sees a shadow on black. A line is the last choice, not the first.

## Space

4, 6, 8, 12, 16, 24, 32. Around every sheet, between two sheets, and from the edge of a sheet to the buttons in its corner it is **6** (`ShellLayout.margin`, `Corner.edge`). Between two buttons it is **4** (`Corner.gap`).

The window buttons stand 26 points below the top of the window. Everything in that row has the same middle.

## Pages beside each other

Each page has its own bar above it, 38 high in a lower row and as high as the toolbar in the top one: six small dots to take the page by, back, forward, reload and its address, and at its end ···, Fold and a cross. A click on the dots opens the same menu as ···. Nothing lies on a page. What belongs to the window, such as the button of the sidebar and the one of AI, stands once, at the ends of the toolbar. One page alone has the toolbar as always.

The active page has the full ink: its buttons and its domain. In the bars of the others both are quiet, and their pages are never dimmed. No bar has a field at rest. With Increase Contrast a line in the accent color stands below the active bar, and its address has an outline.

A bar in a narrow page keeps the icon and the domain to the last. The title goes first, then forward and reload go into ···, then Fold, then back. The dots stay. The numbers are in `PaneBar`.

## The address

Icon, domain, a quiet slash and the title of the page, right after back, forward and reload (`AddressSite`). The domain has the full ink and medium letters, the title quiet ink and regular ones. There is no box around them, only a faint field below the pointer. A click moves nothing: the rest of the address takes the place of the title.

The domain is never cut for the title. One that is longer than the bar loses its beginning, because its end says whose site it is. The title is written by the page, so it is one line without signs that turn text around (`AddressTitle`), fades out at its end, and is gone where less than 48 points are left for it. "Not secure" stands before the domain. Open, the field and its list are as wide as the bar at rest, however wide that is. In that list all words stay together at the left: the name, the site, and after a middle dot what the row is, or its keys. Only buttons are at the right, for the row that is chosen or below the pointer. On the way to another page there is only the domain.

### In the color of the page

The bar above a page has the color of the page's upper edge, so both are one sheet (`PageEdge`, `PageEdgeReader`, `Palette.on(page:)`). It only does so where it touches the page: the toolbar of the one page in view, and side by side the bar of each page, which is one sheet with that page (`PaneHead`). With tabs on top the open tab is a part of that sheet too (`JoinedShape`): it always has the color of the toolbar below it, and only its soft edge runs around it.

- Nine tenths of the first 12 points have to have one color. If not, and on a new tab, in chats, Settings, warnings and errors, the bar is as the theme has it.
- The page gives the ground and nothing else. Ink, quiet ink, symbols and what lies below the pointer follow from it, with at least 4.5 to 1, and 7 to 1 with Increase Contrast. Where no ink reaches that, the bar keeps the theme.
- "Not secure" and the marks of camera, microphone and screen bring a small ground of the theme along, so no page can choose a color that hides them.
- It changes in one step with the page, never by scrolling. The sidebar, tabs and AI panel never change. Settings, Appearance turns it off.

## Corners

A shape inside another one follows its corner: the outer radius less the space between them.

| What | Radius | Where |
| --- | --- | --- |
| Sheets: sidebar, page, AI panel, and small panels such as the one of a site | 14 | `Theme.sheetRadius` |
| In a sheet: buttons, tabs, the address, cards | 8 | `Theme.buttonRadius`, `Theme.tabRadius` |
| Pages side by side, 3 points inside their sheet | 11 | `Theme.paneRadius` |
| Inputs | 23 | `Theme.inputRadius` |
| Inputs of one line: the command window, and the input without AI | 28 | `Theme.lineRadius` |

The button that sends is a circle, `Rounded.circle`, and the only one that is always filled. The box follows it: the radius of the button and the space around it, which is the same to both edges (`Corner.radius(around:gap:)`).

A theme can make all of them rounder or square. So a view draws `Rounded`, never a shape of SwiftUI.

## Letters

The system's font in 11, 12, 13, 15 and 20, always with `.words(size, weight)`, so the font of a theme reaches them. Regular for reading, medium for what is chosen, semibold for a heading. Large titles use the font of the logo with `Theme.title`.

A title that is too long fades out at its end. It has no dots.

## Icons of websites

16 points in tabs, in the address bar and in rows of a list, 20 on a pinned tile (`LoadingGlyph`, `TabCell.iconSize`). The place around it is 20 in both, so names, crosses and the address stand where they are whatever the icon. A small mark sits at the corner of the icon, and the ring of a loading page ends where the icon does. The picture of a website is never cut or changed. One that would vanish on its ground gets a small tile (`SitePicture`).

## Color

Every surface, line and symbol takes its color from a role in `Theme`, and never writes one. That is how a theme can color everything.

In a theme with colors the ground is one gradient over the whole window. The sidebar and every sheet show that gradient through a layer of their own: `panelLayer` and `pageLayer` instead of a flat color (`WindowGround`, or `ground:` of a `SurfaceView`). In the standard look both are the flat colors they always were. `FixedColorTests` names every color a view writes itself.

Large areas are calmer than the color a person picks: they have its hue and less of its strength, and only the slider **Color** at its end gives them all of it (`PaletteMaker`). What is small, such as the accent, a symbol and the logo, keeps the full color. A theme with pictures takes its colors from them. The ready themes are chosen by eye, in the light and in the dark, never by formula.

What has no shadow is as far from its ground in every theme as in the standard look, also with the slider at its end: a card, the row below the pointer, the chosen tab and what the person said. `BlendTests` measures the steps. Where a warning could not be read, only the wash that is in its way gets fainter, and over a page the glass of the sidebar gets more solid instead. The app icon takes the colors of the theme themselves, not the calm ones of the large areas, because it is small.

| Role | For |
| --- | --- |
| `chrome` | The ground of the window |
| `surface` | Every sheet |
| `input` | What lies on a sheet and can be typed in, and what floats |
| `highlight` | Behind the one that is chosen: white in the light, a lighter grey in the dark, never a large blue area |
| `field`, `hover` | Quiet places to click, and the one below the pointer. Both are thin layers over what lies below: a little lighter in dark, a little darker in light, on the input, the page and a panel alike |
| `accent` | The main action and what is active, in small areas only |
| `ink`, `quiet` | Words, and words that step back |
| `symbol` | Symbols, always drawn with `Sign` or `Label(_:sign:)` |

## Tabs

Pinned tabs are tiles of one size at the top of the sidebar. Until the first one there is an empty tile with a dashed edge and a short hint beside it, which a cross closes for good. While a tab is held, the next free tile has the dashed edge in the accent color, but only where it fits beside the others, so no row moves for it.

A group is one card: its name with the arrow and its tabs on one soft field of its color, the tabs 12 further in (`groupInset`). New Tab is a row below the last tab.

| Tab | Look |
| --- | --- |
| Open | A card of its own (`highlight`) with a hairline around it |
| Below the pointer | A soft wash (`hover`), without an edge |
| Selected with others | The wash of the accent color, with a line in it (`Palette.selectedLine`) |

The washes alone are too close to each other in many themes, so each has its own edge. A test measures them in every theme.

The toolbar has two ends. At the start: the window, back, forward and reload. At the other: extensions, what was kept (an update, downloads, what plays) and AI. Buttons that come and go stand there, so nothing at the start ever moves.

## The new tab

Skills, Routines, Tasks and Gallery are small pictures with a word below, in one row, 92 wide each (`FeaturePictureView`, `StartFeatureLabel`). All are made the same way on 48 by 48 points: a soft shape in the accent color behind, a light card with a small shadow in front, quiet lines, and one thing in the full accent color. That one moves, once, in half a second, when the pointer or the keyboard comes. A theme with an icon set of its own shows the symbols of that set, which stand still.

A narrow window has pictures of 34 points, and the words go last.

The button at the end of the input says where Return goes (`ReturnFace`, `DestinationButton`): the name of the search engine or "Open" with a small Return sign, in a capsule as high as the round button, and the round arrow for AI. Its right edge stays, its left one is somewhere else in one step. A name longer than 14 letters is cut. The row that does the same has the soft background of a chosen row (`Theme.hover`) from the first letter. The list and Return both ask `ShellModel.markedIndex`, so the mark cannot say something else than Return does, and there is never a second one for the pointer.

The first rows below say the same in full, always in the order open, search, AI, so Tab moves the light and no row. Four that were found join below them, or as many as the window has room for.

The line about the default browser stands 12 above the lower edge, in quiet ink and without a ground. It is only there while Selancar is not the default (`DefaultBrowserOffer`).

## Setup

Words and choices lie on a sheet at the left. The picture of the window begins right beside it, runs off the right edge and fades into the ground over the last sixth of what is seen (`SetupView.picture`). It is the same picture on every step, and only its parts change. The main button has a small Return sign behind its word.

## Lists

A row of a list that floats is 40 high. Its icon stands 16 from the edge of the panel and its words 44, below the words in the input above. The row lights up in one shape with 6 around it. Beside the title stands what tells two of them apart, in the quiet ink. At the end stands one thing: the keys of a command (`KeyCaps`), a small sign, or one word. There are no lines between rows: a heading or 8 points of space say what belongs together.

What lies behind the command window gets half of the veil, so that it stays readable. With Increase Contrast it gets all of it.

## Cards

In Settings and in everything that is filled in, rows that belong together lie on one card: `card()`, a `field` 12 round, with words 14 from its edge. There are no lines between the rows. A heading of 13 points stands above, a note of 11 below, both on the same edge as the words.

On a card, what can be clicked or typed in is lighter than the card (`QuietField`). Two or three short choices stand side by side (`ChoiceBar`), more are a menu (`ChoiceMenu`), and on or off is a switch. No control is the one of macOS, so all of them follow a theme.

## Pages with parts

Settings has the list of its parts beside the page (`SideList`, 200 wide), and both stand in the middle together. In a narrow window the list becomes a menu. The Gallery is one of these parts, so it has no list of its own: its views and kinds stand in its head. A page begins with its title in 20 points, and its parts have headings of 15.

Something to look at before it is chosen is a `PictureCard`: the picture 12 round without a line around it, below it the name, a line and one button. In a list of many the button is only a word until the pointer is on it, so a page is not full of buttons. The main action is filled only on the page of one thing.

## Windows beside the browser

The library and routines are a `PanelSheet`: the list on the ground, and a sheet with a title (`PanelHead`) and what is chosen. Buttons that need a chosen row are only there with one. What is filled in over a window is a `SheetForm`: a title, cards with `SettingField` and the other rows of Settings, and the main button at the right end. Where nothing is yet stands an `EmptyState`: a quiet symbol, one sentence and one way to begin.

## Cards over the page

What asks for an answer over a page is a `PageCard`, 360 wide with 16 around: a sign of 36 points, a title in semibold, what it is about in the quiet ink, and the answers at the end. A site has its own icon there, Selancar a symbol on the accent color. The answers to a site are equally large and look the same, because Selancar does not say which one is right. Elsewhere the usual answer is the main button. On a white or black card the ground of a button is made of the ink (`isFloating`), so it can always be seen. Its height is counted (`PageCardSize`), because the page has to know where the card takes clicks.

A notice is one line with at most one button on a ground of its own. A page that did not open is an `EmptyState` with a regular symbol and plain words. Only a warning has the warning color.

## Chat

Before AI clicks or types for the first time on this Mac, five short lines stand on one `field` card above its question (`FirstActCard`). It has no shield and no accent color, because it asks nothing. After Stop one quiet line says how many steps were done, with **Go on** and **Show steps**.

What the person wrote is a bubble (18 round, 16 by 9 around the words). What AI writes has none: it is text on the sheet, 13 points with 5 between the lines. Headings are 20, 17, 15 and 14. Code, tables, charts and diagrams lie on `field`, 12 round, and have a quiet head at most.

What needs an answer stands out from everything else: an approval card floats above the sheet, with an edge and a shield in the accent color, on solid ground. Once answered it folds into one line that opens again with a click. A question of AI itself has no shield and lies on `field`, so nobody takes one for the other.

## Symbols

SF Symbols at 14 points, regular, in a quieter ink. The pointer brings the full ink and a soft field of 28 by 28 points. Symbols inside a row are 12 to 13.

## States

| State | Look |
| --- | --- |
| At rest | No background |
| Below the pointer | `hover`, and full ink |
| Pressed | A little smaller, at once |
| Chosen | `highlight`. The words stay as they are |
| Reached by keyboard | A ring in the accent color. A click never brings it |
| Off | A quarter of the ink |

A button that copies turns its symbol into a check for two seconds (`CopyButton`), or its words into "Copied" in the same width (`Copying` with `CopyWords`), and only when the clipboard took it.

## Movement

The names are in `Motion.swift`, see [motion-check.md](motion-check.md). Going to another tab, chat or profile is instant. What opens, closes or makes room uses a spring. A change of color takes 0.12 s or less.

A page never moves, stretches or fades when something opens or closes beside it (`PageFit`). It has its size at the click, and so has the toolbar on the same sheet. The panel or the sidebar slides in over what was there: until it has arrived, the old picture of the page stays (`OldSheetView`), so bare ground is never seen. Closing, it leaves over the finished page, and waits for that at most 0.1 s (`StageView.holdPanels`). A new tab and a full chat have nothing that must be laid out by a site, so they make room as one piece, in step with the panel. By keyboard all of it is there at once.

Between a page and the full chat one edge moves and all else stands still (`MotionToken.edge`, `ChatSurface.cross`). What changes in place there does it as one picture: views that belong together lie in a `StillView`, which never moves, and that dissolves.

## What never changes

Approval cards, warnings, "Not secure", the panel of a site, questions of sites and passwords stay in the system's font on solid ground (`keepingPeopleSafe`), and no theme reaches them.
