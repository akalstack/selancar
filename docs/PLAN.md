# Selancar: complete plan

Updated 2026-12-22. **Stage 0A is done, approved by the owner on 2026-12-22. Stage 0B is done for Apple silicon with a [go](stage-0b-findings.md#decision-go), and its Intel build waits.** Later stages have not started.

## 1. Summary

**In one line,** for the website and everywhere else (the owner, 2026-12-25): "The calm browser that works with your own AI. Free, open source."

**The name stays Selancar** (the owner, 2026-12-25). People abroad do not know the word, so the website and the README say it once, near the top: "Selancar (se-lan-char), Indonesian for surfing."

Selancar is an open source Mac browser from akalstack. It is simple like Dia, moves beautifully, and can use the AI already on your Mac.

| Topic | Decision | Status |
|---|---|---|
| Platforms | Mac with Apple silicon first, all of it complete. Then Intel Macs, Windows and Linux (changed 2026-12-23) | Decided |
| Phone app | Companion to the desktop browser, after Mac 1.0 and before Windows | Decided |
| Phone connection | Works like Ramu Link | Decided |
| License | GPL-3.0 | Decided |
| AI | Claude Code, Codex, OpenCode, Grok Build, Antigravity, Muse, and any local model or API the person adds. The last three count only once the check of their tools passes | Decided |
| Engine | Our own Chromium build, without CEF | Decided |
| Mac interface | SwiftUI first, with AppKit only where it is needed | Decided |
| Shared logic | Rust core for the AI part, added in Stage 2 | Proposed |

**Not a goal:** a coding environment. No Git, terminals, worktrees, threads or pull requests. That is Ramu's job.

## 2. What version 1 includes

### Browsing
- Sidebar with tabs, pinned tabs and tab groups
- One command bar for addresses, search, open tabs, history and commands (details below)
- Vertical tabs in the sidebar by default, or horizontal tabs on top
- History, bookmarks, downloads, find in page, zoom, print and full screen
- Private windows, and separate profiles for work and personal use
- Session restore after a quit or crash
- Site permissions for camera, microphone, location and notifications
- Calls with a choice of camera, microphone and speaker, sharing the screen, PDF, protected video where the service allows it, a reader view, warnings for dangerous sites, and developer tools (details below)
- Passwords from Selancar itself, Apple Passwords or an extension such as Bitwarden (details below)
- Peek, small windows for links from other apps, page translation and floating video (details below)
- Media controls for music, video and calls in other tabs (details below)
- Import from other browsers during setup, and optional updates from Chrome afterwards
- Split view for two to four pages (details below)
- Chrome extensions, including install from the Chrome Web Store
- Automatic updates

### Command bar (command palette)
- **Cmd+T** opens a new tab with it in the center, **Cmd+L** changes the address where it stands, and **Cmd+Shift+P** opens the command window over the page. They find the same things in the same way.
- **Finds:** open tabs, history, bookmarks, settings, extensions, connected devices, skills and macros.
- **Runs commands:** such as pin tab, split view, move tab to a group, switch profile, clear site data, send to device or change the tab layout.
- **Asks AI:** see "Where Enter goes" below.
- Tolerates typos, puts often-used results first, and shows each command's shortcut.

**Where Enter goes**

| Typed | Enter goes to |
|---|---|
| An address, or a site visited often | That page |
| A few search words, such as "weather jakarta" | Search |
| A clear question or task, such as "compare these 3 laptops and pick one" | AI |
| Something unclear | Search, because it is fast and uses no AI plan |

- The bar always shows **Open**, **Search** or **Ask AI** before Enter is pressed, and **Tab** switches between them.
- **The button says where it goes** (the owner, 2026-12-25, after Dia's): for a search it has the name of the engine and the Return sign, such as "Google ↩", and for an address "Open ↩". For AI it stays the round arrow. Its right edge and its height stay where they are, only its left edge moves, in one step and without a fade. With empty text it is the quiet circle.
- The first rows say it too: "selancar, Google" and "selancar, Ask AI", each with its shortcut at the end. The one that Return takes is chosen.
- The choice is made on the Mac with simple rules. Nothing is sent to AI while typing.
- With AI chat turned off, Ask AI is gone and only Open and Search remain.

**The command window**, decided on 2026-12-23

- **Cmd+Shift+P** opens it in the middle of the window, over the page, the chat or a new tab. It no longer grows out of the address bar, because a command is not about the address. Cmd+L and a click on the address stay in the address bar.
- **One look:** the same box, text size and corners as the input of a new tab, with the list below it in the same surface. The page behind it gets only a little darker and stays readable. It is not blurred and does not move.
- **Its place:** centered across the window, with its top edge at about a fifth of the height. The top edge stays there while the list gets longer or shorter, so what is typed never moves. In a small window it keeps its distance to the edges, and the list scrolls.
- **Before anything is typed** it shows a few commands that fit now: often used ones, and those for this page. Rows have an icon, a name and their shortcut, in short groups.
- **Order of what is found** (the owner, 2026-12-25, after "google.com" listed five skills first and the address last: "it should its link first right?"):
  1. **An address that was typed is always the first row,** chosen already, so Return opens it. So is a site that is visited often, unless a command, macro or skill has a name that begins with what was typed.
  2. For an address: open tabs, bookmarks and pages of that site come next, then its skills, at most two.
  3. For other words: commands, settings, macros and skills by their own name first, then tabs, bookmarks, pages and chats, then Search and Ask AI.
  - A skill that fits only because of its site never stands above a place to go or a name that fits.
  - **Each page is listed once.** With or without "www", "http" and a slash at the end it is the same page, and the row shows its name, such as "Google".
  - **The row that Return opens has the soft background,** from the first letter (the owner, 2026-12-25: "it should hover the first one since it is selected"). The same on the new tab, in the address bar and in the command window. It is the same background as for a row chosen with the arrow keys, and there is never a second one: a pointer that lies still marks nothing, and one that moves takes the mark along, as Return would then open that row.
  - When Return does something that is no row, such as asking AI, no row is marked and the button says where it goes. Tab, which changes that, changes the mark in the same step.
  - Pages that were only passed on the way, such as a sign-in that sends on to another site, are not listed here either.
  - The first row does not change under the person's fingers: what is found later only joins below it.
- **From the keyboard** it is there at once, and the first letter is never lost. Escape, a click beside it or the same shortcut closes it, and the keyboard goes back to where it was.
- What happens after Return is in section 4, "Where the command goes".

### Search engine
Decided on 2026-12-23. The person chooses it during setup, and nothing is chosen for them.

- **Choices:** Google, DuckDuckGo, Bing, Brave Search, Ecosia and Startpage, each with its icon and one plain line about it. In a new order for each person, and no engine pays for a place.
- **Another one** can be added in Settings with a name and its search address.
- **One choice for everything:** the command bar, the new tab, search for selected text, and searches by AI.
- **For each profile.** A new profile starts with the choice of the first one. A private window uses the one of its profile.
- **Changing it** works at once, in Settings, from the command bar, or by asking AI, with Undo.
- **Suggestions while typing** (the owner, 2026-12-25, after Dia's), from the chosen search engine. This changes "Nothing is sent while typing" from 2026-12-23, so it is said openly and can be turned off:
  - **On from the start** (the owner, 2026-12-25: "default on"). The engine gets the words while they are typed, and Selancar says so: the switch stands right below the engines in setup, with that sentence and the engine's name, and in Settings beside the engine. Nothing is sent before an engine was chosen. Each profile has its own.
  - **What is sent:** only words that would go to a search, after a short pause. Never an address, a question that would go to AI, pasted text, text with an @ or a long number, or anything typed in a private window, a page, a chat or Settings. Without cookies, without a sign-in and without anything that tells who asks.
  - **How they look:** up to five rows below the first ones, with the typed words normal and what was added in bold. What the Mac finds by itself comes first and at once. Suggestions only join below: no row changes its place or its height, Return keeps its meaning, and a slow or missing answer shows nothing.
  - **Google has no switch,** and its row says why: Google does not open its suggestions to other browsers. The owner chose "DuckDuckGo suggests, Google searches" on 2026-12-25, but DuckDuckGo's rules do not allow it: nobody may "frame, inline link, or similarly display any portion of the services within another service" (https://duckduckgo.com/acceptable-use, read that day). It can come when DuckDuckGo says yes, see `docs/DEFERRED.md`. What the Mac finds by itself still shows while typing.
  - An engine without such a service, or one that does not allow it, has no switch, and the row says why. For an engine of one's own a second address can be given.
  - With it off, the search engine gets the words only after Enter, as before. AI, macros and extensions cannot turn it on again.
- A website or extension cannot change it without a clear yes.
- People who used Selancar before keep DuckDuckGo, which was built in until now.

### Quick Links
Asked for by the owner on 2026-12-24. After opening `example.atlassian.net/browse/PROJ-120` once, typing `PROJ-300` goes straight to that ticket, without the whole address.

| Kind | Example of the address | What is typed |
|---|---|---|
| A code | `/browse/PROJ-120` | `PROJ-300`. Learned by itself after one visit |
| A number | `/owner/app/pull/378` | `#380` while on that site, or a short word: `pr 380` |
| A name | `/team/anna` | `team budi` |
| A search | `?q=red+shoes` | `shop blue shoes` |
| A date | `/report/2026-12-24` | `report yesterday` or a date |
| Two parts | `/owner/app/issues/12` | `issue app 15` |
| A random row of signs | a document or a note in many web apps | Nothing to type. It is found by its title in tabs, history and bookmarks |

- **Where Enter goes is always shown first,** such as "Open PROJ-300 · Jira", and **Tab** changes to search. A known code opens. A plain number is only offered in the list, and Enter still searches. A code of two sites lists both, the last used first.
- **How a pattern is found:** Selancar compares addresses of the same site that the person opened. When all is equal but one or two parts, that part is the blank. Its kind follows from what stood there. Simple rules on the Mac, without AI.
- **A suggestion to add one** comes when the same part was changed three times in a week by hand. It is one row in the list of the address bar, "Open orders by number? Type `order 5734` next time", with **Add** and **Not now**. At most one a day, never a pop-up, and never a change of what Enter does. **Not now** counts for that site for good. One switch turns suggestions off.
- **Make a Quick Link…** in the menu of the address and in Settings. The part that changes is marked already and can be moved. Name and short word are filled in, and an example shows where it leads.
- **Settings** has one list, also with the learned ones: edit, turn off, remove.
- **Private:** for each profile, only on this Mac and later in the person's own encrypted sync. Nothing is learned in private windows, nor from addresses that look secret, such as those for a new password or a login. A code that is recognized is not sent to the search engine.

**With AI**
- **Ask for one:** "make a quick link for our orders page". AI proposes it on a card with a real example, and it is saved after a yes.
- **When the rules are not sure,** the window for a new one offers **Find it with AI**. It shows the two or three addresses that would be sent, and sends them only after that click. What AI proposes has to lead to exactly the addresses that were given, on the same site, or it is not offered.
- **AI knows them too:** "compare PROJ-300 with PROJ-120" opens the right pages, with the same permissions as any page. In a chat, a known code becomes a small link with the icon of its site.
- **Straight from the address bar:** `PROJ-300 what is still open?` offers **Ask AI** with that page added.
- Never while typing, and never by itself: no letter goes to AI before Enter or a click.

### New tab
- The logo, one large centered input with **Add tabs** and the choice of AI, and a few features in a word each. No news, ads or lists of recent items; recent chats are in the chat history and the command bar.
- **Quiet glow:** a soft blue light under the input. It grows a little with focus and typing, and moves down with the input when a message is sent. Chosen by the owner on 2026-12-22.
- **No greeting.** "Good evening. Where to?" was removed by the owner on 2026-12-23. The page starts with the logo, a little larger than before and close above the input, and the two sit as one group above the middle, with about a third of the free room over them (measured against Dia on 2026-12-25, when the owner asked for it). The text inside the input says what can be typed.
- **Below the input:** **Skills**, **Routines**, **Tasks** and **Gallery** as small buttons, asked for by the owner on 2026-12-25 instead of the icons of pinned sites, because the sidebar has those already. **Skills** opens the same list as "/", in the input of this tab. The others open where they always do. Only what works now is there, so without AI most of them are gone, and a narrow window shows only the symbols.
  - **Drawn icons, not small buttons** (the owner, 2026-12-25, after seeing Dia's): each is a small picture of its own with its word below it, in one row with room between them. Drawn for Selancar, all in one hand, with a little depth and in the colors of the theme, light and dark. An icon set of a theme can replace them. None carries a badge.
  - **A click on Tasks does not move its picture** (the owner, 2026-12-25: "clicking it should not need an animation", only for Tasks and only the icon). Its small movement ends with the click and does not play again when the row glides aside below the pointer, only after the pointer has left and come back. The list opens and closes as before.
  - **Each has one small movement of its own under the pointer** (the owner, 2026-12-25: "when hovering it will animated just like Dia do but still calm"). It tells what the button does: the line for typing blinks in the card of Skills, the arrows of Routines turn once, a tick draws itself in Tasks, and the pictures of the Gallery spread a little.
    - It plays once, in about half a second, without a bounce, and rests in its first look again. It does not repeat while the pointer stays. Leaving early lets it go back from where it is.
    - Only the picture moves, inside its own place. The word, the neighbours and the input stand still, and a click never waits. It plays for the keyboard's focus too.
    - Nothing moves by itself, so the page is as calm as before. With Reduce Motion, on battery saving and when the window is not in front, only the ground changes. A narrow window shows them smaller, still with their words as long as those fit.
- **At the very bottom, one line about the default browser** (the owner, 2026-12-25), only while Selancar is not the default: "Selancar works best as your default browser", **Try It for a Week**, **Make Default** and a cross.
  - It belongs to the page and covers nothing. The cross removes it for good, in every profile, and Settings > General keeps the choice. A private window does not have it.
  - macOS asks its own question before the default changes. Selancar never clicks or gets around that. When the answer there is no, the week has not begun, and the line stays.
  - **Try It for a Week** remembers which browser was the default. After seven days the same line asks once: "Keep Selancar as your default browser?" with **Keep** and **Back to Chrome**, with the name of that browser. Nothing changes back by itself, and the cross means keep. When that browser is gone or the default was changed elsewhere, nothing is asked.
- **Font:** titles in setup use the logo's font (Plus Jakarta Sans, medium). Buttons, tabs, menus and chat text stay in the Mac's system font. The font ships inside the app with its license.
- **The logo stands still** (the owner, 2026-12-25: "remove the slow movement of the selancar icon on new tab i dont like it"). It is there with the page and does not tilt, float or arrive. It moves only in setup, once.
- Ready to type at once. The animation never delays typing.
- **No suggestions on the new tab.** The owner had them removed on 2026-12-24. Recent chats are in the list of the AI panel, in the command bar and in the chat history.
- **Suggestions beside a page** are made on the Mac with simple rules, see "The list is the start" under "Tasks". Nothing is sent to AI until one is chosen. **Suggestions** is a switch of its own beside the other AI switches, in Settings and in setup, on by default. A right-click on one offers **Hide Suggestions**. Skills behind "/" and completions of addresses stay.
- The light is still when the window is not in front, on battery saving and with Reduce Motion.
- Clickable sketch: version C in `design/home/preview.html`. The other two were not chosen.

**Make it your own**, decided on 2026-12-23
- A quiet **Customize** button in the corner opens the editor for themes as a sheet of its own on the right, see "Themes that change the whole browser". The new tab makes room for it, so every change shows at once on the real one. Only a narrow window has it over the page. It has **Undo**, **Discard** and **Back to the Original**.
- **Background:** the quiet glow (default), plain, one of a small set of calm backgrounds made for Selancar, or the person's own picture.
- **An own picture** is copied into the profile and stays on this Mac. It can be moved and made larger to fit. Selancar darkens or lightens it just enough, so text always keeps its contrast, and offers a theme in its colors.
- **Parts:** the logo and the features below the input can each be shown or hidden. The input always stays. The choice of sites went with their row on 2026-12-25.
- Each profile has its own. A private window always has its own plain look, and says **Private** in a word at the left of its toolbar.
- Still no news and no ads, and nothing is loaded from the internet for it. Ready within 100 ms with every background.

### Selecting several tabs
Works the same as selecting files in Finder, in both tab layouts.

| Keys | What it does |
|---|---|
| Shift-click | Selects every tab from the current one to the clicked one |
| Command-click | Adds or removes one tab |
| Shift-Up or Shift-Down (Left or Right for tabs on top) | Extends the selection while the tab list has the keyboard |
| Command-A | Selects all tabs while the tab list has the keyboard |
| Escape, or a click on any tab | Clears the selection |

- **Do things with all of them:** drag them together, or right-click to group, pin, open side by side (two to four), share with AI, bookmark, send to another device, put to sleep or close. Closing has Undo.
- The page in view does not change while selecting. Selected tabs have a soft highlight, and the current tab stays stronger.
- While dragging, the tabs gather into a small stack that shows how many there are.
- A selected group counts as all its tabs, also when it is folded.

### Split view
Several tabs side by side in one window, such as a document beside a video, or shops to compare.

- **Start it:** drag a tab onto the left, right, top or bottom of a page, and a soft highlight shows where it lands. Or select tabs and choose **Open side by side**, Option-click a link, or use the command bar.
- **Drag and drop throughout:**
  - Drop a tab from the list, the top bar or another window, or a link from a page.
  - The pages make room while the tab is still held, so the result is visible before letting go. Escape cancels.
  - Drag a page by its address to swap places, to another edge, or back to the tab list to take it out. It moves with the hand at once, without waiting for anything to appear first.
  - Dropping a tab on the middle of a page changes nothing, so a split is never made by accident.
  - **Tab onto tab**, decided on 2026-12-23: hold a tab still for a moment over the middle of another tab in the list. That row lights up and shows both icons, and letting go opens the two side by side. On a split it joins as the next page, up to four. Moving on, or being near the edge of a row, changes the order as always.
  - Every drag also has a menu item and a shortcut, for people who do not use a mouse.
- **Two to four pages:** two or three in a row, or four in a grid. If the window is too narrow, Selancar says so instead of making pages unusably small.
- **Resize:** drag the line between pages. Double-click it to make them equal.
- **Each page has its own bar** (the owner, 2026-12-25: "when my mouse on that thing i need to wait the animation before i can drag n drop"). Side by side, the toolbar divides: above every page stand its own back, forward, reload and address, and in a grid the lower pages have the same bar. So nothing hides on top of a page, and every page always shows where it is and whether it is secure.
  - **A bar and its page are one sheet** (the owner, 2026-12-26: "it split the control and the page when use different background"). They have one color, one thin edge and one set of round corners, with nothing between them. The sheets lie 3 points inside the large one and 6 apart. At both ends of the toolbar the sheet reaches below what belongs to the window, such as the AI button, whose ink follows it. This replaces the colored field around the address.
  - A click on the address opens it, as with one page. Moving more than 4 points with the button held takes the page along.
  - A right click on the bar, or its **···**, has Move, Equal Sizes, Take Out, Separate and Close. A small cross at the end closes the page.
  - **Six small dots** at the start of the bar show that the page can be taken from there, and **Fold** stands beside the cross at its end, both after Dia (the owner's pictures, 2026-12-25). They are quiet in the bars of the pages that are not active.
  - In a narrow page first forward and reload go into **···**, then **Fold**, then back. The dots, the icon and the site's name stay to the last.
  - What belongs to the window, such as the sidebar and the AI button, stays at the ends and is there once. One page alone looks as always.
- **Fold a page** (the owner, 2026-12-25, after Dia's panes that can be minimized): more room for the others without taking the split apart. Only here; a normal tab or chat has no such button, because it already waits in its list.
  - **Fold** in the **···** of its bar, a double click on the bar, the command bar, or a shortcut. The page becomes a strip 36 points wide with its icon, at its place in the row, and the others take the room in the same movement. In a grid the page beside it takes the whole row, and the strip stands at its outer edge.
  - A click on the strip, or Return, brings it back in its old size, at the same place, with typed text and scroll position. Resting on the strip shows its name.
  - It goes on working: video, sound, calls and AI. The strip shows a small mark for sound and one when the page or AI needs an answer. It never opens by itself.
  - The page is not laid out for the narrow strip: it keeps its last size, so nothing in it jumps. A folded page can sleep like a tab out of view.
  - One page always stays open. Folding the active one makes its neighbour active. Pages can be dropped beside a strip, and a strip can be dragged like a page. The layout with its strips returns after a restart.
- **One is active:** the address bar of that page has its field and full ink, and the others only quiet words. The keyboard, the menus and AI chat follow it. Pages are never dimmed, because people read both.
  - Changing it is instant, by click or keyboard: only the ink of the two bars changes, in 0.12 s. No line runs, and no label with the site's name pops up, because the bar already says it. VoiceOver speaks the name.
  - The first click in another page makes it active and also does what it was meant for.
  - Increase Contrast adds a line in the accent color below the bar of the active page. AI's own line goes around the page, so the two never look alike.
- **In the tab list:** the pages sit together as one item with their icons, the active one stronger than the others, and can be saved, pinned or put in a group like any tab.
- **Leave it:** drag a page out, or close it, and the others glide to fill the space. **Separate** turns them back into normal tabs.
- **Remembered:** the layout returns after a restart. A split sleeps only when none of its pages is in view.
- **With AI:** it can put pages side by side when asked, and pages in view can be shared with the chat in one step.

### Peek, small windows, translation and video
Decided on 2026-12-23. Everyday help that works without AI and stays out of the way until it is used.

**Peek**
- Shift-click a link, or press firmly on it, to look at the page without opening a tab. It opens as a panel over the page, which stays visible around it. In a pinned tab or an App, a plain click on a link to another site opens it this way.
- **Open as Tab** or Command-Return keeps it, without loading it again. Escape or a click beside it closes it. A page with typed text that was not sent asks first.
- One Peek at a time, with the site's address always in view. It counts as a normal visit in the history.
- Shift-click in the tab list still selects several tabs.

**Small window**
- When Selancar is the default browser, a link from another app opens in a compact window with the page, its address and **Open as Tab**. That moves the page into the last used window without loading it again.
- It uses the profile chosen for that site, or else the last used one, which can be changed in the window. One setting opens such links as normal tabs instead.
- Small windows are not brought back after a restart.

**Translate a page**
- When a page is in a language the person does not read, a quiet mark appears in the address bar. No question pops up. It is also in the page menu and the command bar, and for selected text.
- The page is translated in place. Layout, links and reading position stay, and one click shows the original. What the person types is never translated.
- **On this Mac by default,** with Apple's translation where macOS has it. macOS may first ask to download a language. Where that is missing or not good enough, AI can translate, but only after the person chose it, because the text then goes to that AI.
- **Always translate this language** and **Never for this site** can be chosen.

**Floating video**
- A video that plays with sound moves into a small floating window when its tab is left, and back into the page when the tab is opened again. The window is Chromium's own, with Chromium's buttons. Selancar decides when it opens, because Chromium's automatic way asks the page first and most pages never answer.
- Never for silent videos, ads next to a text or tabs AI opened. One switch turns it off, and closing the floating video keeps it closed for that tab.

### Media controls
Decided on 2026-12-23. Music, a video or a call in another tab can be controlled without going there.

- **When it shows:** the player rises at the bottom of the sidebar when the person leaves a tab that plays with sound. It folds away when they go back to that tab. A click on its name goes there. A paused one stays for a while, so it can go on, and can be closed.
- **Small first:** one line with the cover, the name, the site and play or pause, with a thin line for the progress. Resting the pointer on it, or reaching it by keyboard, opens the rest above that line. So the button under the pointer never moves.
- **Open:** the position with its times, 10 seconds back and forward, the previous and next song, mute, and for a video its live picture and **Float**. Only what the site supports is shown.
- **Calls:** the small line has the microphone. Open, it also has the camera, **Float** and **Leave the call**, which is never in the small line, so nobody leaves by accident.
- **Several at once:** each gets its own line, the newest at the bottom. More than three scroll.
- **Tabs on top or a hidden sidebar:** a small button with moving sound bars appears beside the AI button. It opens the same player below it.
- **On the tab:** small sound bars show that it plays. Pointing at them shows a speaker, and a click mutes the tab.
- **Floating video** can do the same, and its picture is then not shown a second time in the player. Its window keeps Chromium's look: another one would need a patch for a window that Chromium often changes.
- **The Mac's own controls:** the media keys, headphones and Control Center control the same thing.
- **Private windows** show it only in their own window, and keep the name out of the Mac's own controls. Tabs AI opened are muted and never appear in it.
- **Look:** the position is one slim plain bar in the text color, without a knob or a wave. It grows a little when the pointer is on it. A soft glow takes its color from the cover, kept weak enough that text stays easy to read. Everything else follows the sidebar.

### Ready for everyday sites
Decided on 2026-12-23. A call, a film, a form or a PDF has to work on the first try, as in Chrome. Chromium has most of this already, so the work is to turn it on, connect it and give it Selancar's look.

**Camera, microphone and speaker**
- The question of a site shows the camera's picture and the microphone's level before **Allow**, with a choice of device. Nothing goes to the site until then.
- While a site uses one, its tab and the address bar show a small mark. A click shows which camera, microphone and speaker it uses, changes them during the call, and turns them off for this site.
- The choice is kept for each site. When headphones are unplugged, it goes back to the Mac's own choice and says so. Settings has the usual choice for all sites.
- When macOS itself blocks one, Selancar says so and opens the right page of System Settings.

**Sharing the screen**
- A site can only ask. The person chooses a tab, a window or a whole screen from small live pictures, with or without the sound. Nothing is chosen beforehand.
- While sharing, a quiet mark with **Stop** stays in sight, also in other tabs. Private windows, passwords and approval cards are never offered as a tab to share by themselves.
- AI can never start sharing or answer this question.

**Video and sound**
- H.264 and AAC, which most sites and calls need, and HEVC where the Mac can play it. **All three are played and recorded only by the Mac's own parts** (the owner, 2026-12-24), because those formats are patented and a program that brings its own player may owe a fee for each copy. The public version contains no decoder or encoder of its own for them. It also saves battery. Free formats such as VP9, AV1 and Opus stay built in.
- **Protected video**, such as Netflix, looked at again on 2026-12-23:
  - **The real solution is Widevine with a signature.** Google sends browser makers to its partner labs. One of them, castLabs, checks a browser built on Chromium and then lets it sign its own builds. The open source browser Helium did this and has had Netflix, Spotify and others on the Mac since 2026-12-10. Selancar goes the same way once the owner agrees to the contract and its price, which is not public.
  - **Off until it is wanted.** Widevine is not part of the download, because it is not open source. When a site needs it, Selancar asks once to install it, and then asks for each site. Settings can remove it completely.
  - **Until then, protected playback with the engine of the system.** macOS and Windows each have a web engine of their own that may play protected video and needs no contract from us: WebKit on the Mac, WebView2 on Windows. Linux has none, so there it waits for Widevine. People see one name for it everywhere, **Protected playback**, and never have to know an engine. It will not work for every service: users of Orion, which is built on WebKit, report that Disney+ plays and Netflix often does not.
  - A service is only named as working after it has really played. Selancar never copies Widevine out of Chrome and never works around protection.

**Protected playback in a tab** (the owner, 2026-12-23: one window, only the tab is different, and the site is remembered)
- **Known sites open like this from the first visit** (the owner, 2026-12-24), so nobody signs in twice. No question and no second load. The first time, a small note says "Opened with Protected playback so it can play here", with **Open normally**, which is remembered. Setup says nothing about it.
  - Only where nothing is lost: when the profile already has sign-ins for that site in the normal engine, the offer below comes instead.
- **The offer** on every other site: when a page asks for protection that our engine does not have, a small card under the address bar says "This video is protected" with **Play here** and **Not now**. It says beforehand that the site may ask to sign in again and that extensions stay off in this tab. Nothing on the page moves.
- **The switch:** the same tab goes on in the same place and window. The old picture stays until the new page has drawn, so nothing flashes.
- **Remembered:** Play here keeps the choice for this site in this profile. Next time the site opens like that right away, without a question and without loading twice. Settings lists these sites and can remove them. A private window forgets them when it closes.
- **The list of known sites** is one file in Selancar's repository on GitHub, so it can change without a new version of the app. Its first entries are the players of Spotify and Apple TV, both played by the owner in WebKit.
  - An entry is one exact address of a player, such as `open.spotify.com`, the systems it was really played on, and the day. Never a whole company's sites, and nothing that was not seen playing. Netflix is not on it.
  - A copy is part of the app. A newer one is fetched at most once a day from one fixed https address, the whole file for everybody, so nobody learns which sites a person opens. Settings can turn that off.
  - The list can only choose the engine. It holds no scripts, permissions or sign-ins. A file that is broken, too big or older than the one in use is ignored.
  - A change never touches an open tab. A site that leaves the list stays as it is for people who already use it like that.
- **Sites known to protect their videos, but not tried by us** (the owner, 2026-12-24: use a list that exists, and add ours). They stand in a second part of the same file and never switch by themselves.
  - On the first visit the offer comes at once, before anybody signs in: "Videos here are usually protected" with **Play here** and **Not now**. Not now is remembered. Once somebody has seen the site play, it moves up to the known sites.
  - The start is the list of yt-dlp (`KnownDRMIE`, public domain), about 45 services that protect all their videos, such as Disney+, Prime Video, Hulu, Crunchyroll and Deezer. It is copied by hand with its source and checked, never fetched from there. Ours are added, each with a source.
  - An entry can be limited to a part of a site, such as `www.bilibili.com/bangumi/`, because most videos there play normally. A site that is seen not to play in the system's engine says so instead of offering it.
  - **Suggest for everybody**, beside a site of one's own in Settings, opens a form on GitHub with only the name of the site and the system. The person sees and sends it. Selancar sends nothing by itself.
- **A person's own sites:** **Open with Protected playback** in the site's panel of a normal tab, at any time and without waiting for a video, which is remembered like Play here, and **Add Site…** in Settings. Settings shows one list, with what the person added and what came with Selancar, and each can be turned off.
  - The person's choice always wins over Selancar's list, also after an update. It stays on the Mac, for each profile.
- **The mark:** a quiet **Protected playback** in the address bar and a small sign on the tab, with the same words for VoiceOver. In a narrow window only the sign is left. No logo of Apple or Microsoft.
- **What works here:** a click on the mark lists what works in this tab and what does not, with **Always for this site** and **Open normally**. The list comes from the engine itself and is never fixed text, because WebKit and WebView2 can do different things. On the Mac today, extensions, passkeys and Selancar's saved passwords are missing. Ask AI works, except for real clicks.
- What does not work is shown faded with the reason, instead of vanishing.
- **Links:** the site and its sign-in stay in this tab. A link to another site opens in the normal engine.
- **Data:** the two engines share no cookies, and Selancar copies none. Clearing the data of a site or profile clears both.
- AI can neither switch a tab, answer the offer nor change either list.
- Once Widevine is installed, a remembered site is offered to go back to the normal engine.

**PDF**
- Opens in the tab with Chromium's own viewer, in Selancar's look: pages, contents, search, zoom, turn, fill in forms, print, save, and present over the whole screen.
- **Ask AI** works on it as on a page. An answer names the page of the PDF, and a click goes there. Marked text can be asked about. A scan without text says so, and is read as a picture if the chosen AI can do that.
- It stays a page for reading. Changing the text of a PDF is not part of it.

**Reader view**, added by the owner on 2026-12-23
- Shows an article alone: title, author, text, pictures, tables and code, without ads, menus and boxes. A quiet button in the address bar appears only when the page is an article, and a shortcut does the same.
- It opens in the same tab and at the same place in the text. Back or the button returns to the page as it was, with nothing loaded again.
- Text size, width of the lines, a font with or without serifs, and the colors of the theme or warm paper. The choice is kept for all articles. **Always use it here** is a choice for one site.
- **Ask AI**, translation, search, marking text and printing work in it. AI gets the clean text of an article also while the normal page is shown, which costs less and is less distracted by ads.
- It shows only what the page has already loaded. It does not get around a paywall or a sign-in. When a page has no clear article, the button is missing instead of showing half of it.

**Safety**
- A warning over the whole page before a known dangerous site or download. The list is compared on this Mac, and full addresses are not sent. AI cannot go past the warning.
- A secure connection is tried first everywhere. A page without one, or with a broken certificate, says in plain words what that means.

**Forms and text**
- Addresses, phone and email are offered in forms, after a choice, and saved only after a yes. Payment cards come after that: with Touch ID each time, never the code on the back, and never for AI.
- Spelling in web pages with the Mac's own dictionaries. Text size for each site, and a smallest text size for all.

**Signing in and devices**
- **Passkeys,** decided on 2026-12-23, with Chromium's own parts. What works without a special permission from Apple comes first:
  - Passkeys on this Mac, kept by Chromium as in Chrome, used with Touch ID or the Mac's password. Each profile has its own. See **Passkeys of this Mac, and passwords that can move**.
  - A passkey on a phone, by scanning a code, and security keys.
  - Passkeys in Bitwarden through its extension.
  - Passkeys from Apple Passwords, once Apple has given its permission for browsers.
  - With the system's engine none of this works without that permission. So sites find no passkeys there, and offer the password at once.
  - One question for all of them that shows only what really works here. Until any works, sites are told that there are none, so they offer the password instead of an error.
- Sites can ask for USB, Bluetooth and other devices, always with a choice of one device and never by AI.
- The Mac's own proxy, VPN and company certificates are used. Secure DNS can be chosen.
- **A proxy for each profile:** a profile can use a proxy of the person's own, such as one from work, a VPN provider or their own server (HTTP, HTTPS or SOCKS5). The other profiles are not touched. An ordinary VPN app works for the whole Mac and needs nothing here.
  - Its password lies in the Keychain. AI can neither see nor change it. **Test** says whether it works before it is kept.
  - A quiet mark shows that the profile uses one. When it fails, pages stop with a clear message and never go around it.
  - Everything of the profile goes through it, in both engines: pages, downloads, names of sites (where the kind of proxy allows it), video calls and what extensions load. What cannot go through it is said, not hidden. AI's own connections stay outside, and the setting says so.

**For people who build sites:** Chromium's developer tools, in the tab or in their own window, and the page's source.

- **Docked as in Chrome** (the owner, 2026-12-25; until then they only opened in a window of their own): **right** (the first time), **bottom**, **left** or **a separate window**. The choice is where Chrome has it, in the ··· menu of the tools, and also in the menu bar and the command bar. Shift-Command-D goes back to the place before, as there, but only while the keyboard is in the tools: elsewhere it pins the tab.
- **The place and the size are remembered,** for each profile, and the tools open there the next time.
- **They belong to their page.** Another tab shows without them, and coming back shows them as they were, with the chosen element, the console and what was typed. Side by side, they stand inside the pane of their page. Moving between places keeps all of that too.
- **They look like a part of the window:** on the sheet of the page, with the same handle between them as everywhere, and light or dark with the theme. What is inside stays Chromium's own.
- **The page really gets narrower,** so its layout can be tried by dragging, and the size shows while dragging. The device toolbar works as in Chrome.
- **Beside the AI panel** both fit when there is room. In a narrow window the tools go to the bottom, and back when there is room again, without changing what was chosen.
- **Shortcuts:** Option-Command-I opens and closes them, Option-Command-J goes to the console, Option-Command-C chooses an element, and **Inspect** is in the menu of a right click.
- They open at once, without a movement. AI cannot open, read or use them, and they never open on Selancar's own pages.

**When something goes wrong**
- **A regular icon above the words** (the owner, 2026-12-25), on "Could not open" and the other full pages of this kind, as everywhere else where nothing is yet. A family of drawings from the drops of the logo was made and looked at, and the owner did not like it.
  - Plain words for each reason: no internet, no site with this name, no answer, a page that crashed. For whoever looks for more, the name Chromium has for it stands below.
  - After **Try Again** the page stays as it is until there is something to show, so nothing flashes.
  - **Warnings are different:** a dangerous site or a connection that is not private has a clear warning sign in the warning color, and no theme changes it.
- A page that crashed or hangs offers **Reload** or **Close** and never takes the window with it. A list shows which tabs use the most memory and power, inside Settings and the command bar.
- **Share** in the Mac's own share menu, a picture of a page or a part of it, and **Make Selancar the default browser**.

**Later:** sites as their own apps in the Dock, and playing on a TV.

### Switching profiles
Decided on 2026-12-23. Work and personal use stay apart, and going from one to the other takes one move. This replaces the earlier choice of one window for each profile.

- **In the same window:** the tabs, the page and the AI panel change to the other profile, just as they were left, also typed text and the reading position. A window shows one profile at a time, so sign-ins never mix.
- **One click with the mouse** (the owner, 2026-12-24): all profiles stand as small colored letters in a row at the bottom of the sidebar, in the middle. A click switches at once, without a menu.
  - The one in view has its color filled in, the others are quiet. They keep their place and size, and only the colors change. The letters are 24 points large (the owner, 2026-12-25), between the icons of sites and the buttons of the toolbar.
  - Resting the pointer on one shows its name and shortcut. A right-click has **Open in New Window**, **Edit…** and **New Profile…**. Dragging changes the order.
  - A dot on a letter shows that a task there needs an answer.
  - Six fit in the narrowest sidebar. With more, the last place is **…** with the rest. The one in view is always in the row.
  - The media player and the Continue card stand above the row. The tab list scrolls behind neither.
  - **With a hidden sidebar** the letters stand at the left of the first row, up to three, and with more only the one in view with its list. **With tabs on top** it is always one letter before the first tab, with the list of the others. While the sidebar shows the row, the toolbar has no letter, so there is never one thing twice.
  - The tabs change in place with a short fade. Nothing slides, because no finger moves it.
- **Ways to switch:** a letter in the row, the command bar, the menu, a sideways swipe with two fingers on the sidebar, **Shift and the wheel of a mouse** there, or **Control-1** to **Control-9**. The shortcuts can be changed, because macOS can use the same ones for its desktops. With tabs on top there is no swipe.
  - **With a mouse** (the owner, 2026-12-25): Shift and one step of the wheel over the sidebar goes to the profile before or after, in the same direction as the swipe. The tabs slide over in about 0.2 seconds. One turn of the wheel is one profile: more steps count only after a short rest, so nobody lands two too far. A wheel that tilts sideways does the same without Shift, and a mouse with a touch surface follows the finger like a trackpad. Without Shift the wheel scrolls the list as always.
- **Two side by side:** **Open in New Window** in the letter's menu. When a profile is already in view in another window, switching to it brings that window forward, so no tab is there twice.
- **Clear which one it is:** a soft glow in the profile's color at the top of the sidebar, chosen by the owner on 2026-12-23. It replaces the even tint over the whole sidebar, which looked muddy in dark.
  - It begins at the top left and is gone after about a third of the height. Below it the sidebar looks as always, near black in dark.
  - **The selected tab follows:** in dark it takes the profile's color instead of navy. In light it stays white.
  - With tabs on top, the glow lies behind the profile's letter and the first part of the bar.
  - It changes over with the fingers during a swipe, stands still otherwise, and can be turned off. With Increase Contrast or Reduce Transparency, only the letter and the selected tab have the color.
- **Work goes on:** AI tasks, downloads and sound continue in the profile that was left. When a task there needs an answer, the letter gets a small dot, and its menu shows which profile it is.
- **Open Link in Work:** in the menu of a link and of a tab, with the names of the other profiles. The address opens there with that profile's sign-ins. The original stays, and nothing else is carried over.
- **Always open this site in Work:** chosen for each site, also for links from other apps. A short note says where the page went, with **Open Here** to undo it.
  - Only for an address the person opens: a click, the address bar or another app. Never for a form, a page that forwards by itself, or a sign-in on the way to another site, because those would break.
  - AI, macros, routines and other AI apps cannot use it to reach another profile.
- **Private windows** stay windows of their own, without a switch or these site rules.
- With one profile none of this is shown.

### Layout and appearance
| Option | Choices |
|---|---|
| Tabs | Vertical in the sidebar (default) or horizontal on top |
| Sidebar | Left or right, resizable, or hidden until the pointer reaches the edge |
| Tab size | Comfortable or compact |
| Theme | Light, dark or automatic, a ready theme, one from your own color, or one with pictures, font and icons that AI can make, for each profile (section 4, "Themes") |
| Toolbar | Choose which buttons show |
| Shortcuts | Change any shortcut |
| Motion | Full, lighter or reduced |
| Language | The same as macOS (default), English or Bahasa Indonesia. More come later |

- Switching layouts keeps every tab, group and pin, and takes effect at once: tabs glide from the sidebar to the top and back.
- The handle between two parts is the same everywhere (sidebar, AI panel, pages side by side or above each other), and stands exactly in the middle of the gap that can be seen, in both directions.
  - **It does not show when the pointer only passes** (the owner, 2026-12-24). It fades in after the pointer has stayed on the gap for 0.3 seconds, or at once when the mouse is pressed there. Leaving earlier shows nothing.
  - The pointer turns into the resize arrows right away, and dragging works from the first moment, without waiting for the bar.

**The best of Safari, Chrome and Dia** (the owner, 2026-12-25, with pictures of all three: "follow what is good … and make it better"). Ideas are taken, not their exact design.

- **The toolbar takes the color of the page,** from Dia and Safari: with one page in view, the row with back and the address has the color of the page's upper edge, so both are one sheet.
  - Words and symbols on it stay readable in every color, also with Increase Contrast. A page without one clear color there has the normal toolbar, and so do the new tab, chats, Settings and warnings.
  - It changes in the same step as the page, without a fade, and not while scrolling. Side by side, each bar has the color of its own page and is one sheet with it, see **Split view**.
  - Only a bar that touches its page takes the color. With tabs on top the toolbar touches the page since the new design of 2026-12-25, so it takes the color there too, together with the open tab.
  - The sidebar, tabs and AI panel keep the theme. A page can only change this color: marks such as "Not secure" always stand out. A switch in Appearance turns it off.
- **Pins as tiles,** from Dia: equal tiles in rows at the top of the sidebar, with the icon in the middle. Until the first pin, and while a tab is dragged, one empty tile with a dashed edge shows where it can go, with one short hint that can be dismissed for good.
  - **The empty tile keeps its size** while a tab is dragged (decided 2026-12-25): it is exactly as large as the pin will be, so nothing jumps when the tab is let go. It does not grow with the tab or with its name.
  - **What takes the tab is larger than what is drawn:** the whole row, so nobody has to aim at a small box. Over it the edge gets the accent color, the dragged tab becomes the icon in tile size, and the hint says "Let go to pin". With pins there already, the empty tile stands at the place where the new one will be, and the others make room.
  - The hint and its close button are gone while a tab is dragged elsewhere in the list, so only the tile is left.
- **A group is one card,** from Dia: in the sidebar its name with the arrow and its tabs lie on one soft field, the tabs a little further in.
- **New Tab is a row below the last tab** in the sidebar, from Chrome and Dia, and moves along with the list.
- **Few buttons, standing together by what they do,** from Safari: the window, back and forward at one end, AI and what was kept at the other. The address with the title begins right after back, forward and reload.
- **Switching shows only a background,** from Chrome: no movement and no change of the name.
- **Better than all three:** a chosen tab, a tab under the pointer and a selected one can be told apart at a glance in every theme, and nothing in the list changes its place when the pointer comes.
- **Not taken over:** a second row of buttons for one page, and rows of logos in an empty chat.
- **No "Add" button in the corner** (looked at again on 2026-12-25, when the owner asked). In Dia it opens a page, a chat or a note beside the current one. Here the AI button, the row for a new tab, the command window and dragging a tab do that already, and one filled button on every page would be the loudest thing in the window.

**Tabs on top**, designed again on 2026-12-25 by the owner's wish, with Chrome as the reference and our own look. It replaces the bar of tabs below the toolbar from 2026-12-23.

- **Order, as in Chrome:** the tabs are the first row, beside the window buttons. Below it is the toolbar with back, forward, reload, the address and the AI button, then the page. So a tab holds what belongs to it, its address too.
- **One sheet:** the open tab, the toolbar and the page are one piece. The open tab grows out of the toolbar in the same color, without a line between them, with our round corners above and a small soft curve where it meets the toolbar. As the toolbar touches the page now, both take the color of the page here as well, see **The toolbar takes the color of the page**.
- **It is always clear which one is open,** also when page and window are both dark or both light: a soft edge runs around its free sides, stronger with Increase Contrast.
- **The other tabs** lie on the ground of the window with only icon and name. Under the pointer they get a soft round background that does not touch the toolbar. A thin line stands between two of them, but not beside the open one or one with a background.
- **Sizes:** the row is 40 points high and a tab 34, up to 240 wide, all equal. The first one begins right after the window buttons and the profile, in full screen at the edge.
- **The close button is at the right end of the tab,** as in the sidebar and in Chrome. It always shows on the open tab, and on others under the pointer. The name makes room for it, see below. This replaces the cross that took the place of the icon.
- **Many tabs** shrink together. Below about 90 points only the open tab keeps its close button, then the names go and the icons stay. The open tab never gets smaller than its icon, a few letters and its button. When even icons do not fit, the row scrolls with a soft edge, and the open tab always comes into view.
- **When tabs are closed one after the other with the pointer,** the others keep their width until the pointer leaves the row, so the next close button is under it.
- **The button for a new tab stands right beside the last tab,** and at the end of the row when they scroll. Behind it is the button that tidies them. At least 60 points at the right stay empty to move the window. A double click there does what the Mac's title bar does.
- **The profile** is one letter between the window buttons and the first tab, because the tabs belong to it. Its glow lies behind that first part of the row. A click shows the others.
- **Pinned tabs** are icons at the start, and a pinned one that is open is joined to the toolbar like any other. **A group** has its name as a small label in its color before its first tab and a thin line in that color below its tabs, which goes around the open one. Folded, only the label and the number stay.
- **Pages side by side** are one tab with their icons. As each page has a bar of its own then, the tab is joined to the large sheet they lie on, in the color of the theme and not of one page. Every page with its bar is a sheet of its own in that one.
- **The AI panel** begins below the row of tabs, beside the toolbar and the page. The tabs keep the whole width of the window, so none of them gets smaller or moves when the chat opens.
- **Movement:** switching shows only the new shape, at once. Tabs make room in under 0.2 seconds when one opens or closes. A dragged tab follows the pointer in the row and comes off when it is pulled down.
- With one tab the row stays, so the page does not jump.
- **Not taken over from Chrome:** the gray field around the address, the row of bookmarks and the buttons at the right end. Our address keeps its domain and title, bookmarks are in the command window and the new tab, and extensions have their one button.

- **The letters of a tab never change their look** (the owner, 2026-12-25: "text should not change when hover or clicked just like chrome, only background change").
  - Every tab has the same weight, size, ink and place for its name: open or not, under the pointer, pressed, selected, dragged or just clicked. Only the background says which is which, and it has to be clear enough for that alone, in every theme and with Increase Contrast.
  - The background changes at once when the pointer comes or goes. Nothing fades across the letters.
  - **A long name uses the whole tab** and fades out at its end (the owner, 2026-12-26: "why not use fully width with hovering then it move the width of it and still show the shadow?"). While the close button is there, the name fades out before it, in a tenth of a second. The letters stay where they are. This replaces the place that was always kept free.
  - The same holds for the rows of tasks and chats in the AI panel and for groups.
- **Close button in a tab**, decided on 2026-12-23: a small quiet cross that belongs to the row, not a second box in it.
  - It appears when the pointer is on the tab, as large as the site's icon and as far from the right edge as the icon is from the left. Its soft round background shows only when the pointer is on the cross itself.
  - The place to click is larger than what is drawn, as high as the tab.
  - Only the end of a long title makes room when it appears, in the sidebar and with tabs on top. Beside a mark for sound its place stays free, so the mark does not move under the pointer.
  - Every small button inside a row looks the same: groups, downloads, history, files in a message and lists.
- Both tab layouts have the same features, including groups, pins, dragging and the Continue card.
- **Width of the address bar,** changed on 2026-12-25: it begins right after back, forward and reload, and has all the room up to the buttons at the end of the row, in both layouts. **Open, the field and its list are as wide as the bar at rest** (the owner, 2026-12-25), however wide the window is; the limit of 900 points is gone, because a wide bar that got shorter with a click looked broken. It follows the window, the sidebar and the AI panel smoothly, and its left edge stays where it is.
- **Address bar:** no background at rest, only a faint one under the mouse. Open, it is a floating panel set apart by its shadow and a lighter surface, without a border (on dark pages only a faint white edge). The caret and the selected address are in the accent color. It is a few points larger than the bar on each side and grows down with its list; the text stays where it is, and what is written there never moves with the panel. Nothing in it fades or flashes: the domain and title become the whole address in one step, and it starts at the same place, because "https://" and "www." are not shown. They are part of it when it is copied or opened. The list of commands grows over the address and never empties it. Return goes to the address, and with nothing typed no row looks chosen before an arrow key. Once something is typed, the row that Return opens is marked, see **Order of what is found**. The list shows open tabs and recent pages; commands appear when typed. "Not secure" and problems always show.
  - **In a very wide list** the words stay together at the left: what kind a row is, such as "Chat" or "Open tab", stands right behind its name and domain and not at the far end. Only buttons are at the right, and only for the row that is chosen or under the pointer.
  - **Before anything is typed** the list leaves out the page that is open already. Each address stands there once: with several tabs of it, the one used last. A page that was only passed on the way, such as a sign-in that sends on to another site, is not offered.
- **Domain and title at rest,** asked for by the owner on 2026-12-25, as in Dia: the icon of the site, its domain in the full ink, a quiet slash, and the title of the page in quiet ink, such as "github.com / Pull requests". It starts at the left, right after the buttons. This replaces the name in the middle from 2026-12-23: a title changes its length all the time, and in the middle the domain would jump with it.
  - **In our own style:** no box at rest, only the words on the toolbar. Under the pointer a faint field in the shape of our other inputs says that it can be clicked.
  - **A click moves nothing.** The domain stays where it is, and the rest of the address stands in the place of the title at once, ready to edit. Escape or a click beside it brings the title back. The glide from the middle to the left is gone.
  - **The domain is what counts.** It is never cut and always comes first, and "Not secure" stands before it. The title fades out at its end, and in a narrow bar it goes first. A page writes its title itself, so it is always quieter than the domain, on one line, without signs that turn the direction of text, and never stands alone.
  - While a page loads there is only its domain, and the title comes in its place when it is known, without a fade. A page without a title, or with only its domain as title, shows the domain alone.
  - Chats, Settings and other pages of Selancar do the same: "Chat / Plan the trip". A new tab has only its quiet words for typing.
  - The same with one page and with several side by side, and in both tab layouts. VoiceOver reads the domain, whether it is secure, then the title. Copying gives the address, never the title.
- **The icon of the site** in the address bar is a button of its own, asked for by the owner on 2026-12-23. The name beside it still opens the address.
  - A click opens a small panel below it: the site and in plain words whether the connection is secure, then what the site asked for (Allow, Ask or Block, changed right there), then its cookies and data with their size and **Clear**, which asks once. Clearing reaches all parts of a site, because they share a sign-in, so the question names what is really cleared: "You will be signed out of example.com" also on mail.example.com. What is counted is only the part in view, and it says so.
  - Only what this site asked for is listed, never everything a site could ask for. Later parts add their lines here, such as devices, zoom and the reader view, once they exist.
  - It uses the same list of permissions as Settings. AI cannot open or change it. It also works by keyboard ("About This Site" in the menu and the commands) and with VoiceOver, and closes as soon as another site comes into view.
- **Language**, decided on 2026-12-23: English and Indonesian first, as in Ramu.
  - Everything Selancar says is in both: windows, menus, setup, notifications, the names VoiceOver reads, approval cards, ready skills and macros, and errors of the AI core. The website follows when it goes online.
  - Dates, numbers and sorting follow the region set in macOS.
  - Changing it works at once where possible. Otherwise Selancar offers to restart, and all tabs come back.
  - **AI answers in the language of the question.** A question without a clear language gets the one of the app.
  - **The gate knows important buttons in both languages,** whichever one the app uses: "Bayar" asks just like "Pay".
  - **Another language is one file,** without a change to the code. A check fails when a text is missing or its blanks do not match.
- Settings stay few and clear. A new option is added only when a good default is not enough.
- **Settings open in a tab,** the owner's wish of 2026-12-24, instead of a window of their own as decided the day before. So there is as much room as the browser has.
  - Command-comma, the menu and the command bar open it. When it is open already, that tab comes into view, also in another window. A link to one setting opens the right page.
  - Still native and in Selancar's look, not a web page. The pages stand on the left with small icons, instead of one bar with all names, and the settings on the right.
  - General, Appearance and Tabs; Privacy, Passwords and Extensions; AI and Gallery; Profiles and Shortcuts. **Appearance** has light or dark, themes, toolbar buttons and motion.
  - A large window gives more air, not longer lines: the settings stay in a column of at most about 760 points. Models, passwords, shortcuts and the Gallery may use more. In a narrow pane the list of pages becomes a menu.
  - **Choices show themselves.** Light or dark, themes, and where the tabs are, are small pictures of the Selancar window. The buttons of the toolbar are chosen from the buttons themselves. A choice changes the browser around the settings at once, so nobody has to imagine it.
  - **Calm rows.** A large title, small headings, and rows on the page with a fine line between them. No boxes around groups. Words for a choice, a switch for on and off, and one short line below only where the name is not enough.
  - **Search** finds every setting, and it can be changed right in the results. It uses the same list as the command bar.
  - It opens on the page used last, and changing the page is instant. Back and forward go through the pages that were open.
  - It is a tab like the others: it can stand beside a page, so a change of the look is seen at once. It is not in the history, asks no AI by itself, and a private window shows the settings of its profile.
  - AI does not read this tab and cannot click in it. It can still offer changes through the cards it has today.
- **Chromium's own settings, for the rare things** (looked at on 2026-12-24, Dia does it in a similar way): Selancar's Settings has everything people need often. The last row of Privacy, **More engine settings**, opens Chromium's own page in a new tab, for things such as certificates, languages, fonts, text size and permissions that are seldom changed.
  - **In a tab of its own** (the owner, 2026-12-25), right beside the tab of Settings and in front at once. Settings stays open behind it as it was: same page, scroll position and search. Closing the new tab leads back to it.
  - There is only one such tab in a window. Opening another rare setting shows it there instead of adding a tab. The rows and the results of the search have a small arrow that says that they open a tab.
  - A link on that page to something Selancar does itself brings the tab of Settings to the front, on the right page.
  - Every value exists once. Where both show the same setting, both change Chromium's own, so they never disagree.
  - What Selancar does itself or does not use is hidden there, or leads to Selancar's Settings: Google sign-in and sync, passwords, search engine, new tab, look, start, extensions, and Google's AI.
  - The search in Settings also finds these rare settings by name and opens the right place.
  - AI cannot open or change that page, just as it cannot change settings of safety. A tab with the system's engine does not have it.

**Labels under the pointer** (asked for by the owner on 2026-12-24). A small label of our own, after half a second and from one button to the next at once. It fades and never moves. A click, a key or scrolling takes it away.

- **Has one:** a button that only shows a symbol, with its name and its shortcut. A pinned tab, a tab whose title is cut off and a sleeping tab, with the whole title and the site, beside the sidebar and not over the next tab.
- **Has none:** what already says in words what it does, menus, suggestions and answers.
- Other windows, such as Settings, keep the labels of macOS. VoiceOver hears the same words.

### AI
- Ask about the current page
- Ask across tabs you select with `@`
- Summarize a page, and explain or rewrite selected text
- Choose Claude Code, Codex, OpenCode, a local model or your own API for each chat
- **Skills** for things you ask often, and **Macros** for clicks you repeat (details below)
- **Navigate the current page:** scroll, find a section, open links, go back
- **Browse for you:** search, open tabs, compare several sites and report back with links
- **Act on a page:** click, type and fill in forms, asking first for important steps

### Chats and tabs
A chat is one task. It belongs to the tab it started in and to the tabs AI opens for it.

- The side panel shows the chat of the tab in view, and changes with it.
- Tabs that AI opens belong to the task and share the same chat.
- Closing a tab keeps its chat in history, where it can be opened again.
- Other tabs are added to a chat with `@`.
- **Your pages on the left, AI on the right.** Chosen by the owner on 2026-12-23, after trying tasks among the tabs, under the tabs, and behind an icon in the sidebar. The tab list holds only the person's own tabs. AI's work lives in the AI panel, described under "Tasks".
- **The words:** a **chat** is talking with AI, a **task** is a chat in which AI works with pages, and a **routine** is work that runs by itself: AI, a macro, or both. The list is called **Tasks**, "Tugas" in Indonesian. Decided on 2026-12-23.

**From chat to page**
1. On Enter, the input glides from the center to the bottom and the transcript fills the tab.
2. While AI only looks things up, the transcript stays, and pages it reads appear as small cards.
3. When AI opens a page for the person or acts on one, and the person is watching, the page slides in and the same transcript becomes the side panel.
4. One button brings the full transcript back.

- It never switches while the person is typing, selecting text or scrolling back. A **Show page** button appears instead.

### Chat controls
The input stays simple: **+**, the AI button, the permission button, and Send. While AI works, Send becomes Stop.

**Choosing the AI**
- One button shows the AI in use, such as "Claude · Opus". It opens a short list: favorites first, then Claude Code, Codex, OpenCode, local models and added APIs, and search when the list is long.
- Each AI shows its own icon, or a plain symbol for an API the person added, in the button, the list and the chat, so it is always clear who answers.
- **Effort** (how long AI thinks) and **Fast mode** sit in the same menu, and only for models that have them. Each choice gets a soft background under the pointer, weaker than the chosen one.
- **The check mark** of the chosen model is at the right edge of the row, in one line with the text at the right of the headings. The star for favorites is to its left and only takes room when it shows.
- The list comes from what is installed and signed in, so new models appear without a Selancar update. An AI that is not ready shows one line on how to fix it.
- Each model shows what matters here: reads pictures, can browse, runs on this Mac.
- **No entry called "Default",** decided on 2026-12-23. The real model is always shown by name, such as "Claude · Opus 5.6", in the button, the list, the chat and Settings.
  - Until the person picks one, Selancar takes the model that the AI itself names as the default for this login. So it can be Sonnet on one Claude plan and Opus on another. The same goes for Codex and OpenCode. Selancar has no list of plans of its own.
  - It is chosen already and stands first. When the plan or the AI changes its default, a person who never picked a model follows it. A picked model stays.
  - The model that is shown is the one that is sent. A chat keeps the name of the model that answered.
  - A picked model that is no longer offered is said once, and the default answers again.
  - Older models are behind **More models**. When an AI does not say what its default is, the first model of its list is used, by its name.
- **One model or several**, decided on 2026-12-23. **Models** is the first section of the AI settings.
  - **Use one model for everything** is on by default. Choosing a model in a new chat changes it there too.
  - Off, there is one each for **Chats**, **Routines** and **Quick jobs** (Tidy tabs, tidying memory, texts of skills). The last two begin as **Same as chats**, and choosing a model in a chat no longer changes them. A routine can still have its own.
  - It is the same list as in the chat. A model that cannot use pages cannot be chosen for routines.
  - Background work never goes from a model on this Mac to an online one by itself. It waits, or says so.
- **Which AI is used:** set in Settings. Each chat remembers its own choice, and it can change in the middle of a chat. Moving a chat from a local model to an online one says first that the earlier messages will be sent there.
- More than one login for the same AI can be added, such as work and personal.

**Permission mode**

| Mode | What AI may do without asking |
|---|---|
| Read only | Read the tabs you share. It cannot open, click or type |
| Ask before acting | Search, open pages, follow links, scroll and read. It asks once for each site before pressing buttons, typing or filling in forms there |
| Auto (default) | Also click, type and fill in forms on any site, without asking for each one |
| Full access for this task | Also the important steps, but only on the sites and for the task the person chose |

- **Important steps ask in every mode except Full access:** buying, sending, posting, deleting, submitting personal data, uploading and downloading. The browser is signed in to the person's accounts, and any web page can try to trick the AI.
- **One extra guard, in Ask before acting and Auto:** after a task has read a site where the person is signed in, AI asks before it goes to a site that is not part of the task. This stops a page from sending private data away.
- **Full access is for repeated work,** such as downloading 50 invoices, archiving old email, filling in the same form many times, or testing one's own website.
  - It is never a default and cannot be set in Settings. The person turns it on for one task, and sees and confirms its sites first.
  - It ends when the task ends, after an hour, or with Stop. On any other site the task works as in Auto.
  - **It still asks** before paying, changing a password or sign-in settings, and deleting an account.
  - A clear mark stays on the permission button and on the task's tabs, and the activity list shows every step.
- The question appears as a card in the chat with **Allow once**, **Always on this site** and **Don't allow**. For important steps there is **Allow for this task** instead of **Always**, for that one kind of step on that site. Allowed sites are listed in Settings and can be removed.
- **Draft preview,** decided on 2026-12-23: before sending an email, a message or a post, or adding a calendar event, the card shows it the way it will look, with the account, the recipients, the subject, the whole text and the attachments.
  - It is read from the page itself at that moment, not from what AI says it wrote. When anything changes after the yes, the card asks again.
  - **Send**, **Change** and **Don't send**. **Change** goes to the draft on the page, or tells AI what to improve. Anything the card could not read is named on it.
- Each chat keeps its mode, and new chats use the one from Settings. A stricter mode works at once, a looser one from the next step. AI can never change it.

**While AI works**
- A new message can be sent. It reaches AI at its next step, or waits until it is done if the person chooses. See "Send now, or when done" below.
- Edit the last message, try again, or try again with another AI.
- **Plan usage:** what is left of the Claude or Codex plan is shown in the AI menu when the provider reports it. At the limit, the chat says when it resets and offers another AI. It never switches by itself.
- Long chats are shortened automatically so they can continue, with one line that says so.

**Adding tabs**
One small list that works for 3 tabs or 300. It opens from **Add tabs**, or by typing `@` in the input.

- **Search first:** type part of a title or address. The arrow keys, Return and Escape work.
- **Order:** the current tab, then recently used, then the rest by group. A whole group can be added in one click.
- Each row has the site icon, title and address, with a check when added. The list stays open to choose several.
- **Fixed height:** about eight rows, then it scrolls. Only visible rows are drawn, so many tabs do not slow it down.
- **In the input:** up to three tabs show as small cards with an icon and an x. More become "8 tabs", which opens the list again.
- **Too much for the AI:** when the tabs hold more than the chosen AI can read, the input says so before sending.
- **No tabs open:** the button is hidden, since there is nothing to add.
- **Narrow panel:** the buttons under the input shrink to icons one by one, and never wrap or push Send away.

### The input
Decided on 2026-12-23, after long text ran over the buttons and out of the box. It holds for the chat, the side panel and the new tab.

**The text stays in its box**
- The input grows with the text to about eight lines, and never beyond a third of the window. Then the text scrolls inside it, with a soft edge where more follows.
- Text is never drawn over the buttons, the cards or outside the box. The line with the caret is always in view while typing, pasting, selecting and undoing.
- The box grows upward, and the buttons under it stay where they are.
- Pasting long text still makes a card (see Attachments). Shorter text goes into the input and shows its end, where the caret is.

**The send button is round** (the owner, 2026-12-25, with Dia as a reference)
- A circle in the accent color with the arrow, the same in every input: new tab, full chat, side panel, command window and the small picture in setup. **Stop**, **Save** and the second button while AI works are circles of the same size, so nothing changes its shape when AI starts or ends.
- **The box follows it:** its corner has the radius of the button plus the gap around it, so both curves run beside each other. The gap is the same to the right and below. That makes the box a little rounder than today.
- With an empty input the circle is quiet, without the accent color, and it takes the color when there is something to send. Nothing moves then. **The quiet circle can always be seen as one** (the owner, 2026-12-25): a little lighter than the box in dark and a little darker in light, as on the new tab, and as strong in the side panel, the full chat and with every theme. It never sinks into the box so that only the arrow is left.
- **It is the only filled button.** **Add tabs**, the choice of AI and the mode stay words and symbols without a ground until the pointer is on them.
- A theme with square corners also changes this button, like all others.

**Keys**

| Key | What it does |
|---|---|
| Return | Sends. While AI works, sends now |
| Shift-Return or Option-Return | A new line, always. Lists such as `-` and `1.` go on by themselves |
| Command-Return | Sends. While AI works, sends when it is done |
| Up arrow, in an empty input | Edits the last waiting message, or else brings back the last message sent |
| Escape | Closes an open list first, then stops AI. It never deletes typed text in a chat |
| Tab and Shift-Tab | Move to the buttons and back. On the new tab with text, they change where it goes |

- **Return never sends half a word:** while an input method still composes, such as for Japanese or Chinese, Return belongs to it.
- **Settings has "Return makes a new line"** for people who write long messages. Then Command-Return sends, and Shift-Command-Return sends when done.
- The keys are listed with the other shortcuts, and the tooltip of Send shows them.

**For everyone**
- Every button in the input can be reached and used with the keyboard, has a name for VoiceOver, and shows a clear focus ring.
- VoiceOver reads the input as a text field with its purpose, and says when a message was sent, waits, or was read by AI.
- Spelling, dictation, emoji, text replacement, undo, and drag and drop of text work as in any Mac app. With larger text the box and the buttons grow with it.

### Send now, or when done
While AI works, a message can change its course or wait its turn. The app says **Send now** and **Send when done**, never "steer" or "queue".

- **Send now** is what Return does. The message stands in the chat at once, with a quiet "AI reads this at its next step" until it did. AI does not start over, and what it has done stays.
- **Send when done** puts the message in a small list right above the input, in the order it will be sent. The next one goes out when AI has finished.
- **Each waiting message** can be edited, sent now, moved by dragging or deleted, with the mouse and the keyboard. More than three fold into "5 waiting", which opens the list.
- **Send and Stop are both there** once something is typed while AI works. With an empty input only Stop is shown. Holding or right-clicking Send offers both ways. Buttons do not change places.
- **Settings:** what Return does while AI works, **Send now** (default) or **Send when done**. Command-Return does the other.
- **Pictures, files and tabs** can go with both ways. When an AI cannot take them in the middle of its work, the message waits, and says why.
- **After Stop, an error or a plan limit** the waiting messages do not go out by themselves. The list says "Paused", with **Send** and **Delete all**.
- **A waiting message is never an answer.** It does not answer a question from AI and does not approve an important step. While AI waits for an answer, the list waits too.
- **Each message keeps its own choices,** such as AI, mode and added tabs, from when it was written. A stricter mode chosen later still applies to it. Full access is never carried over to a waiting message.
- Waiting messages stay through a restart, paused, and belong to their chat. Private windows forget them.
- A message glides from the input to the list, and from the list to its place in the chat. With Reduce Motion it fades.

### Attachments
Files, pictures, text and parts of a page can be added to any chat, in the new tab and in the side panel.

| How | What happens |
|---|---|
| Drag and drop | Drop files, pictures, links, selected text or a tab on the chat. The input lights up to show where it lands. A drop on the page still goes to the website |
| Paste | A copied picture, screenshot or file becomes an attachment |
| Paste long text | Text over about 40 lines or 4,000 characters becomes a small text card, so the input stays short. **Paste as text** puts it back in the input, and Shift-Command-V always pastes as plain text |
| **+** button | Choose files, take a picture of the page or a part of it, or add tabs |

- **Before sending:** each attachment is a small card with a picture or icon, name and size. Click to preview, or remove it. Cards glide in and close up smoothly.
- **Attachments go to AI only.** With one attached, Enter always asks AI and never searches the web.
- **Kinds at first:** pictures, PDF, plain text, code and CSV. Word and Excel files come later.
- **Clear limits:** if a file is too large, or the chosen AI cannot read it (such as pictures with some local models), the card says so before sending.
- **Drafts stay:** text and attachments that were not sent remain when switching tabs or restarting. Private windows forget them on close.
- **Copy out:** answers, code and tables have a copy button, and pictures can be dragged out of the chat.
  - **Every copy button shows that it worked** (the owner, 2026-12-24): its symbol turns into a check for 2 seconds, in the same place and size, and then back. A button with words says "Copied" in the same width. It changes only when the text is really on the clipboard. The same everywhere, also outside the chat. What is copied from a menu, such as **Copy Address**, says "Copied" in the usual short notice.

### How the chat shows its work
The chat reads as an answer first. The steps behind it stay out of the way until someone wants them.

**One status line**
Changed by the owner on 2026-12-23: it was fixed above the input for a short time, where it lay over the text.

- **Its place is in the chat,** right below the last thing there, in line with the text. Thinking, reading and acting use the same line; only its words change.
- **While AI works it is words only,** such as "Thinking" or "Reading 3 pages", with a soft light that passes slowly over them. No logo and no spinner beside them.
- **It is hidden while AI writes.** At the first word it fades out, and the answer begins at the same place, so the line never travels down with the text. If AI goes back to work after some text, it fades in below that text once the work has lasted about half a second, so it does not flicker.
- **When the answer is complete,** the S fades in below it, in front of the copy button, in the place kept for that row. Only the newest answer has it.
- **Above the input** there is only what must be reachable: **Needs you**, **Let AI continue**, the messages that wait and the arrow to the newest text.
  - **No strip behind them** (the owner, 2026-12-24). The text goes down to the input and fades only in the last few points before it. The arrow and the two buttons float over it, each with its own solid shape, so words below never shine through. Only messages that wait take a row of their own.
  - **The arrow** is a small round button, centered above the input, with a thin edge and a soft shadow, and clear on dark and light text. It fades in when there is more below and fades out at the end, in place. **Needs you** takes the same place when a question is out of view, so there is never a row of buttons.
- It says what is really happening, such as "Reading 3 pages". After 10 seconds it also shows the time. No invented percentages.

**Steps**
- Steps that follow each other form one group, folded by default. While it runs, its headline names the newest step. When it ends, it becomes a summary, such as "Read 12 pages, opened 2 tabs, 40 s".
- Pages show as small site icons on the headline, up to 5 and then "+7".
- Opening a group lists its steps. Opening a step shows the page, what was done and a small picture where useful.
- Plain words only: "Clicked Add to cart on Tokopedia". No tool names, code or raw data.
- What AI writes between groups always stays visible.

**When there are many steps**
- Repeated steps merge: 12 pages read in a row are one line that opens into a list.
- Small actions, such as scrolling, waiting and looking again, count under their page and get no line of their own.
- An open group shows the newest 8 steps, with "Show 32 earlier" above them.
- In a long task, finished groups are sorted by website, so 100 steps still read as a few lines.

**Never folded away**
- Questions and approvals
- Important actions that were done: bought, sent, posted, submitted, deleted, downloaded
- A problem that changed or stopped the result. A step that failed and then worked stays quietly inside its group.

**A calm answer**, decided by the owner on 2026-12-23. What is being read never moves by itself.
- **One movement at the start:** after sending, the question glides near the top once, with free space below it. The answer fills that space downward from a fixed first line.
- **No scrolling by itself.** When the text goes past the bottom, a small arrow button appears. After pressing it, the view keeps up with the newest text, in calm steps of about half a page and never line by line, until the person scrolls.
- **Steps fold before the answer begins,** and never above a text that is being read. When something above must change its height, the lines in view stay where they are.
- **A quiet end:** the place for the copy button and other ways on is kept from the start, so they only fade in. The free space stays until the next message.
- **A question or approval** that is out of view shows as **Needs you** above the input, and a click goes there. When the person is at the newest text, it comes into view once.

**Text appearing**
- New text fades in softly line by line, at an even pace, even when it arrives in bursts. No letter-by-letter typing.
- The text on screen is never more than 0.3 seconds behind what has arrived, and all of it shows at once when the answer is complete.
- Only the opacity of new words changes. Lines already shown never move, and unfinished formatting is never shown as raw symbols. Tables and code appear row by row.
- Text can be selected and copied while it is still being written.
- With Reduce Motion, text appears without fading. A chat that is out of view does no animation and is up to date when opened.

**How "working" looks**, decided on 2026-12-23. The logo circled in the chat, on its tab, in the list and on the AI button at the same time, which was too much.

- **The logo is Selancar's name, not a loading sign.** It never turns to say that something is loading, and a window shows it once at most. These are all its places:
  - the new tab page and setup, large, where its short movement stays
  - below the newest finished answer, small and still
  - the menu bar, in one color and only while no window is open, as before
  - what macOS shows itself: the Dock, About, notifications and Selancar's own questions
- **The sign for working** is a thin blue arc that turns slowly around the symbol that is already there. The symbol itself stays, so a chat still looks like a chat.
- **One thing moves for each task.** When its chat is in view, only the light on its words moves, and its other signs stand still. Otherwise the nearest one moves: the AI button, or the row while the list is open.

| Place | At work | Otherwise |
|---|---|---|
| In the chat | Words with the passing light | A small still S below the newest answer |
| Tab of a chat | Chat symbol with the arc | Chat symbol |
| Row in Tasks | Chat symbol with the arc, and the current step | Chat symbol, or a dot for news |
| AI button | Chat symbol with the arc, and the number of tasks | Chat symbol |
| The person's tab that AI uses | The site's icon with a small blue pointer at its corner, like the one AI has on the page | The site's icon |
| Tabs of a task, and a folded group with such a tab | The same small blue pointer | Nothing |
| Empty tab | – | A plain symbol for a new tab, not the logo |
| The Demo AI | – | A plain symbol of its own, not the logo |
| A question that a website asks | – | The site's icon and name, so it does not look like Selancar is asking |

- A page that loads keeps its own sign at the site's icon. The two never show at the same symbol.
- Work shorter than half a second shows no sign. With Reduce Motion the arc and the light stand still, and the words say it.

### Code, charts and diagrams in answers
Decided on 2026-12-23. All of it is drawn by Selancar itself, without a web page inside the chat and without loading anything.

**Code**
- Colors for the usual languages, made from the theme and calm rather than a rainbow. Each keeps a contrast of at least 4.5:1, light and dark.
- The name of the language and a copy button on top. Long lines scroll inside the box or can be wrapped. Past about 25 lines the box is folded, with **Show all**.
- Changes to code show added and removed lines with a sign as well as a color.
- Colors come with each finished line while AI writes. A line never changes its height or place because of them. An unknown language stays plain.

**Diagrams**
- AI draws one when it explains better than text, or when asked: steps, who talks to whom, a timeline, a structure, states, or how data hangs together. It writes the common Mermaid text, which every AI knows, also small local ones, and Selancar draws it.
- **In Selancar's look:** the font and colors of the theme, round soft boxes, thin lines, one accent for what matters, and enough room. Never the usual look of Mermaid.
- While AI writes, its place shows one quiet line, **Drawing a diagram**. The finished one fades in at its full size. Nothing is drawn half.
- **Click to open it large:** move and zoom, copy or save as a picture, SVG or PDF, and see its text. "Make the second step red" or "add the payment" changes the same diagram, and Undo goes back.
- Too wide for the side panel means it is made to fit as long as its text is readable, and otherwise moves sideways inside its place.
- If it cannot be drawn, AI tries once more by itself. After that its text is shown as code.

**Charts**
- Lines, bars, parts of a whole and points, for numbers AI has read or worked out. Pointing at one shows its value, **Show as table** has all of them, and the source is linked. One chart has one scale, and never a third dimension.

**Formulas** are set as in a book, and copy as text.

- **Safe:** a diagram or chart is a picture of text. It runs nothing, loads nothing, and its links work like every link in an answer. Limits for size and number keep the chat fast.
- **For everyone:** VoiceOver reads a short description and the parts in their order. Color is never the only difference.

### Cards in the chat
Decided on 2026-12-23. Some things are easier to see than to read. There are two kinds of cards, and they never mix.

| | Who decides what it says | Who draws it | For |
|---|---|---|---|
| **Approval cards** | Selancar, from the page itself | Selancar | Buying, sending, posting, deleting, signing in |
| **Result cards** | AI, with a link to where each fact came from | Selancar, or AI from Selancar's own parts (A2UI) | Products, comparisons, places, choices, small forms |

**Buy card**
- Shows the shop and its address, the items with amounts, delivery, the total with its currency, and how it is paid, such as "Visa ending in 1234".
- It is read from the page at that moment, like the draft preview. When the shop, an item, the address or the total changes after the yes, it asks again. What could not be read is named, and a total that could not be read is never guessed.
- A subscription or a payment that repeats says so clearly.
- The person fills in card details and codes from the bank. AI never does.

**Ready result cards:** product, comparison side by side, list to choose from, place, and trip or time. Selancar draws them, so they always look the same and work with every AI, also small local models. Prices show when they were read.

**A2UI,** the open standard for cards that AI puts together, is for results the ready cards do not cover, and for connectors and other AI apps that send such cards.
- **Only Selancar's own parts:** text, picture, row, list, table, small chart, choice, field, date and button, in Selancar's style. The set belongs to Selancar and has a version. Unknown parts are left out, and the plain text shows instead.
- **A ready card first.** AI puts one together only when none fits.
- **A button in such a card is only an answer to AI,** as if the person had typed it. It allows nothing, and the gate still asks. Links open as a normal tab or a Peek and show their address first.
- **It cannot look like an approval card.** Approval cards have a place, a frame and a mark that no other card can use. Words such as "Pay" on a result card do nothing by themselves.
- **No code, no web page inside, and no private fields.** Passwords, cards and codes are only asked for with Private entry. Pictures load through Selancar, without cookies, and not from addresses AI made up.
- **Limits** for size, depth and number of parts, so a card cannot slow the app down. It shows who made it when that was a connector or another AI app.

**Approval cards stand out,** changed on 2026-12-24: they float above the chat with an edge and a shield in the accent color, on solid ground and in Selancar's own letters. After the answer a card folds into one line with what was decided, and a click opens all of it again. A question of AI has neither the shield nor the edge.

**Space and buttons of these cards,** asked for by the owner on 2026-12-25, because three buttons stood below each other in the middle of a narrow card:

- **The shield and the two heading lines** are one row. Everything below begins at the left edge of the card's content, not behind the shield, and has its whole width.
- **The same few distances everywhere:** 16 points inside the edge, 4 between a heading and its line, 12 between two parts, 16 above the buttons, 8 between them. What the AI says and what Selancar says are two parts and look like it.
- **The buttons are the foot of the card.** They stand in one row when they fit. When they do not, the main one has the whole width, and the two others share the row below it in equal halves. Never a stair of buttons with different widths. A label too long for its half gets a row of its own.
- **All buttons are 32 points high,** and those that are not the main one have a ground that can be seen, in light and dark.
- **The main button is the next thing to do.** In **Your turn** that is **Show the Page** as long as the page is not in view, and then **Done**. With the page in view **Show the Page** is gone, so two buttons are left. A button that says yes to something is only the main one where it is today, and buttons never change places under the pointer.
- The same for every card that asks: approvals, questions of AI, plans, macros and the cards of other apps, from the narrowest panel to the full chat, in both languages.

**Look and motion:** a card has its full size before it appears, so the text around it does not jump. It fades in softly, and values change in place. **An answer becomes a message,** decided on 2026-12-23: choosing an answer or typing one moves it out of the card or the input into the chat as the person's own bubble, one thing that moves instead of one that vanishes and another that appears. The question stays above it as text. Approval cards are different: they fold into what was done, such as "Sent", because a yes goes to Selancar and is not a message to AI. Every card works by keyboard and with VoiceOver, and can be copied as text.

### Watch the AI, or keep browsing
AI works in its own tabs without getting in the way. The person can watch at any time.

**One rule for the default:** Selancar never moves the person away from what they are looking at.

| Task started from | Default |
|---|---|
| Beside a page, from the side panel | In the background. The page stays in view |
| A new tab | Watching, because the task is all that tab shows. Leaving the tab puts it in the background |
| A routine | Always in the background |

| | In the background | Watching |
|---|---|---|
| View | Stays on the person's own tab | Moves with the AI: its tab, scrolling and pointer |
| AI's tabs | Open behind, listed in the task | Come to the front as AI uses them |
| Progress | The moving mark on the AI button, and steps in the chat | The page itself, with each target highlighted before a click |

- **Stop watching:** switch to another tab, or scroll. AI keeps working. No question is asked.
- **Watch again:** a click on the live picture of the task. Only where there is no room for the picture, a quiet **Watch** stands at the top right of the chat, where the picture would be, and never above the input (the owner, 2026-12-24). The view goes straight to where AI is now.
- **Take over:** clicking or typing in the AI's page pauses AI, and **Let AI continue** gives it back.
- **Never interrupts:** AI does not take the keyboard, the pointer or the front window, and opens no window over the person's work.
- **When AI needs an answer** or is done, the AI button says **Needs you** or shows the quiet dot, with a Mac notification if Selancar is not in front. The view does not jump.
- **Several tasks** can run at once, each with its own tabs. One is watched at a time.
- **Several pages in one task,** approved by the owner on 2026-12-24. AI may work on up to four pages of a task at once, fewer when the Mac is low on memory. The pace for each site stays. With one page everything looks as described above.
  - **One live picture, the others as small icons below it,** each the icon of its site with a mark for working, done or needs you. Beyond six, a number.
  - **Which page the picture shows:** one that needs an answer, then one where AI clicks or types, then one it reads. It stays at least 3 seconds on a page, except when one needs an answer. A click on an icon keeps that page there, until another click or until AI is done with it.
  - **Show all** turns the main area into a calm grid of up to four pages, with the chat beside it. A click lets one grow into the real page. Escape leads back.
  - **Watching does not chase AI.** The view stays on the chosen page, and the same icons, now beside "Watching AI", switch to another.
  - **In the chat** it is one line, such as "Reading 4 pages · 2 done", with the pages inside when it is opened. The order of the pages does not change while they work.
  - **Taking over** one page pauses only that page. AI goes on with the others and waits when it needs this one. **Stop** ends the whole task.
  - **Questions come one at a time,** each with the icon and name of its page, and "1 of 2" when more wait. A yes counts for that page only.
- **Pace:** AI works at full speed in the background. While watched, its pointer moves quickly but visibly, and never slows the task noticeably.

**Words on screen**

| Moment | Text | Button |
|---|---|---|
| In the background | Working in the background | The live picture, or **Watch** |
| Watching | Watching AI | **Stop** |
| The person took over | Paused. You're in control | **Let AI continue** |
| Needs an answer | Needs you | **Show me** |
| Finished | Done | **See result** |

**Stop** always means stop the task. Leaving the view needs no button.

**Tasks**

Chosen by the owner on 2026-12-23. One place for all of AI's work, on the right, the same with tabs in the sidebar, tabs on top and a hidden sidebar.

- **The AI button** at the top right shows what goes on: a plain chat symbol at rest, an arc around it with the number of running tasks, and **Needs you** when one waits for an answer. A task that is done shows a quiet dot until it was opened.
- **A click opens the panel.** It shows the chat of the page in view. When the page has none, or a task needs an answer, it shows the list. **All tasks** at the top of a chat leads to the list, and one shortcut opens it directly.
- **The list is the start, with the input below it** (the owner, 2026-12-24). There is no empty chat of its own beside a page any more, with "Continue" and a few recent chats.
  - The input stays at the bottom and has the keyboard at once. Sending starts a new chat about the page in view, and the list slides aside for it.
  - Right above the input stands one quiet row with up to three skills that fit this site, or "Summarize this page". The others are behind "/". The switch **Suggestions** hides the row.
  - Search is a small button at the top, and the field opens when it is needed.
  - On the first day, without any chat, there is only this row and the input.
- **The list:** needs an answer first, then working, then done and other past chats, with search. It is the chat history too, so there is only one list. An order made by dragging stays for running tasks.
- **Open a task:** its chat takes the panel, with the live picture of the page AI is using above the input. The person's own page stays open beside it.
- **The name of a chat stands once,** changed on 2026-12-24: in a full chat it is in the address bar, at the left as "Chat / name", and a click there still opens the address. Beside a page it is at the top of the panel. What can be done with the chat is behind the three points at the top right.
- **In a full chat the live picture is at the top right,** below the buttons, in the free space beside the text (the owner, 2026-12-24). It is about 280 points wide, smaller in a narrower window, and stays there while the text scrolls.
  - It never covers or moves the text. Where less than about 180 points are free, **Watch** takes its place.
  - While it shows the page that **Show page** leads to, that button is gone, because both do the same. When AI is done, the picture fades out and **Show page** comes back.
  - It fades in, in its place, once the chat has arrived. The page does not shrink into it and does not grow out of it, see **Between page and full chat** in section 4.
- **Open the page:** a click on the picture shows the real page with the chat beside it, to watch or take over. Closing the panel or choosing a tab leads back to the person's own page.
  - **The way back says where it goes,** changed on 2026-12-25 after "Back to my page" had opened the full chat. It has the icon and name of the page, such as "Back to Google Docs", and stands there only when the tab the person used last is a website.
  - **When the chat was started in a tab of its own,** there is no page to go back to and so no such button. The button that makes the chat larger leads to the full chat, and nothing else does.
  - **Closing never opens something larger.** When there is no page to go back to, the close button closes only the panel, and AI's page stays in view. The AI button opens the chat again.
- **A click on a task always opens its chat,** decided on 2026-12-23, also when its page was already opened with **Show page**. What is beside it follows from what is in view:

  | In view when the task is clicked | What happens |
  |---|---|
  | The person's own page | It stays. The chat opens beside it |
  | A page of the same task | The page stays, at the same place. The chat opens beside it |
  | A page of another task | The page this task is on now takes its place, with its chat beside it. Without a page, the person's own page comes back |
  | A full chat | The task opens in full too |
  | It is open already | Nothing moves. The input gets the keyboard |

  - **Open in Full** is in the row's menu and at the top of the chat. **Show page** leads back to the page with the chat beside it.
  - The chat comes back as it was left: its scroll position and typed text. The open task is marked in the list when the list opens again.
  - **Beside a full chat the list stays open** (the owner, 2026-12-25: "selecting other task should not close the tasks"). A click shows the other chat at once, marks its row, and the list does not move, scroll or lose what was typed in its search. It closes only by its close button, Escape in the empty search, or its shortcut, and stays open for this window until then, also when a chat in another tab comes into view. The keyboard goes to the input of the chat; after an arrow key in the list it stays in the list, so several can be looked through, and Return goes to the input.
  - **Where there is no room for both,** the list lies over the chat and closes with the choice. Beside a page the panel has room for one of them, so the chat takes its place as today. **All tasks** at the top leads back with one click, to the same place in the list.
  - When the page was closed meanwhile, the chat still opens and offers **Open page again**.
- **Tabs of a task:** a line such as "3 tabs" in its chat lists them, so nothing AI opened is hidden. **Keep as tab,** or dragging one to the tab list, makes it the person's own. Taking over a page keeps it too.
- **Give AI a tab:** drag it onto the panel or a task, the same as with `@`. It shows first that AI will be able to read it.
- **Room:** the panel can be made wider, up to the full transcript. In a narrow window it lies over the page. Its width is remembered.
- It covers the profile in view with all its windows. Private windows are never listed. Every drag has a menu item, a keyboard way and a VoiceOver action.

**Marks on tabs**

The website's icon always stays, so tabs are easy to recognise. It is 16 points in tabs and in the address bar, and 20 on pinned tiles, which have more room (the owner, 2026-12-25, about 20 everywhere: "is not the logo is too big?"). A small mark sits at its corner only when it means something now.

| Tab | Mark |
|---|---|
| AI is using it | A small blue pointer |
| AI needs an answer | A blue dot, and the AI button says **Needs you** |
| Paused, the person took over | The same pointer in grey |
| AI is done with it | None. It is a normal tab again |

- **In the tab list:** only the person's own tabs carry these marks, when AI uses them. Tabs opened by AI are listed in their task.
- **Live picture:** the corner of the task's chat shows the page AI is using, with its pointer and the current step. Resting the pointer on the task in the list shows the same picture. It takes no keyboard focus, never wakes a sleeping tab, and does no work while hidden. Keyboard and VoiceOver users get the current step as text.
- **Muted:** tabs opened by AI start without sound, with the usual muted mark. The sound comes on when the person turns it on, or takes over the tab. Tabs the person opened keep their sound when AI uses them.
- **In the page:** while AI controls the page in view, a thin blue line surrounds it, next to the "Watching AI" text. Both are drawn by Selancar outside the page, so a website cannot fake or hide them.
- **The person's own tab** gets the same mark while AI uses it, so it is always clear which tabs AI is touching.
- **Reading only:** tabs shared with a chat are listed in the chat, not marked in the sidebar.
- **After a task:** the chat offers **Close 6 tabs AI opened**, with Undo. Tabs the person opened, used or pinned are not included, and nothing closes by itself.
- **Accessible:** each mark differs in shape as well as color, has a tooltip and a VoiceOver label, and stands still with Reduce Motion.

### Turning AI off
AI can be off completely, or only in part. Every switch is on by default. The choice is offered during setup and stays in Settings.

| Switch | What disappears when it is off |
|---|---|
| AI chat | The button at the top right, the side panel, the list of tasks, Ask AI in the bar, recent chats, and AI items in menus and shortcuts |
| AI browsing | Navigating and acting on pages. Chat can still read the tabs it is given |
| Writing help | Explain and rewrite for selected text |
| Tidy tabs | The Tidy button and its command. Grouping by hand stays |
| Routines and connectors | Their pages and commands, once they exist (Stage 4B) |

- **On means ready to use, not running:** AI starts only when the person asks, or by a routine they made. Tidying memory is the one exception, and it can be turned off. Asking before acting on a site and before important steps stays the same (section 5).
- AI browsing, connectors and routines with AI need AI chat, so they turn off with it. Routines that only run a macro stay.
- **All off means off:** no AI process starts, Selancar does not look for AI apps or local models, and nothing asks to turn AI on again.
- Turning a part off removes its buttons at once, with the space closing smoothly. No greyed-out icons stay behind.
- Running AI tasks stop first. Old chats stay until the person deletes them.

### Tab organizing
| Way | Default | What it does |
|---|---|---|
| By hand | Always there | Select several and group them, or drag a tab into a group. Dropping one tab on another opens them side by side instead |
| Tidy tabs (AI) | Button and command, runs only when used | Groups loose tabs by topic and names each group |
| By activity | Suggests only | When several tabs come from the same search or page, a small chip offers to group them |
| By time | On | Tabs not used for 3 days move to a folded **Earlier** section. Nothing is closed |

- **Tidy tabs** shows the result at once, with tabs gliding into groups, and offers **Undo** and **Adjust**. It never changes groups the person made, pinned tabs or Apps.
- **What AI sees:** tab titles and site names only, not page content or full addresses. Private windows are never included.
- **Without AI:** Tidy tabs groups by site and activity instead.
- **Suggestions stay quiet:** one at a time, and dismissing a kind of suggestion a few times stops it.
- **Earlier** never takes pinned tabs, Apps, playing media, calls, or pages with unsent text. Opening a tab brings it back to its place. The time can be 1, 3, 7 or 30 days, or off.

### Sleeping tabs (memory saving)
Like Chrome's Memory Saver, so many tabs can stay open. A tab that has not been used for a while is unloaded from memory but keeps its place, title and icon. Clicking it loads the page again.

| Setting | Default | Choices |
|---|---|---|
| Memory saving | Balanced | Light (sleeps later), Balanced, Maximum (sleeps sooner) or off |
| Always keep awake | Empty | Sites the person adds |

- **Sooner when memory is short:** the tabs unused for longest sleep first.
- **After a restart:** restored tabs start asleep and load only when clicked. Only the tab in view loads right away.
- **Never sleeps by itself:** the page in view, playing media, calls, screen sharing, pages with unsent text, running downloads, pages the AI is working on, and pinned tabs and Apps.
- **Waking up:** a picture of the page shows at once while it loads, then it returns to the same scroll position where the site allows it.
- **Clear but quiet:** the icon of a sleeping tab is slightly faded, its name is not, and pointing at it shows how much memory it saved.
- **By hand:** **Sleep tab** and **Sleep other tabs** in the tab menu and command bar.
- **With AI:** AI wakes a sleeping tab only when it needs to read it, and says so.
- **Built on Chromium's own tab unloading**, not a separate system. Sleep saves memory and **Earlier** keeps the list tidy; they work separately.
- **Automatic Tidy** is an option, off by default. It sorts only new loose tabs, never while the person is using the tab list.

### Apps, extensions and connectors
Selancar does not have its own plugin format. It uses what already exists.

| | What it does | Example |
|---|---|---|
| Chrome extensions | Add features to the browser | Password manager, ad blocker |
| Pinned sites | Websites used often, pinned and known to the AI | Gmail, Calendar, Notion, GitHub |
| Apps (connectors, MCP) | Let AI use a service without opening its page | Search Notion, create a GitHub issue |

- **Any website can be pinned.** It gets its own place in the sidebar, with an unread count when the site shows one.
- **At a glance** (the owner, 2026-12-25, after Dia's "Sign in to see events"). The pointer on a pinned site shows a small card with what is new there, without opening it. No AI takes part, and it costs nothing of a plan.
  - **The count on the tile** stays as it is: only what the site shows itself, such as unread mail. From ten minutes before an event the tile of the calendar shows "10 min" there, and nothing else ever.
  - **Calendar:** the next event is large, with its time, "in 12 min" and **Join** when it has a link for a call. Below it are up to four more of today, then **Open Calendar**. A free day says "Nothing more today".
  - **The events come from the Mac's own calendar,** with the one question macOS has for it. So Google, Outlook and iCloud work alike when the person has them on the Mac, Selancar needs no account and no server, and nothing leaves the Mac. Google's own service would need Selancar to be registered and reviewed first.
  - **The first time** the card says "See your next events here" with **Show Events**, and one line below: "macOS asks for your calendar. Events stay on this Mac, and AI does not see them." **Not Now** removes the offer for good; Settings has it again. Only a pinned calendar site ever offers this. When the Mac has no calendar yet, the card says how to add the account in System Settings and opens that page.
  - **For each profile** the person chooses which calendars count, so work and private stay apart. The first time all are offered with their names, and none is shown before.
  - **GitHub,** when it is connected under Apps: how many reviews and mentions wait, and the first four with their state. Read directly, never through AI. Without the connection there is only the usual label. More services follow only when they are connected and one look at them is useful.
  - **Music and video** that plays shows the controls of the player here as well.
  - **Look and movement:** a card in our own surface beside the tile, there after half a second and from one tile to the next at once, with a short fade and no sliding. It has its full size from the start. The pointer can go into it, and Escape closes it. It opens with the keyboard too, and VoiceOver reads the next event with the tile.
  - **Never in the way:** no notification, no sound and no reminder, as the calendar app of the Mac does that. Nothing in private windows. While the screen is shared, the card shows times without names.
  - **Careful with what others wrote:** the name of an event is only text, on one line. **Join** stands there only for an https link of a known service for calls, names that service, and opens it in a tab without joining by itself.
  - **Light:** it is read when the card opens and when Selancar comes to the front, not all the time.
- **App actions:** popular sites come with ready AI actions, such as "summarize unread" or "draft a reply" in Gmail. They are saved prompts with a list of allowed sites, not code, so people can share them safely and read them first.
- **Gmail:** the person signs in on the website as usual, and AI uses the open page. No direct Gmail connection at first, because Google requires a security review for apps that read email.
- **Connectors:** the person adds existing MCP servers and chooses which ones each chat may use.
- **Safety:** App actions are on by default and run only when chosen. A connector works only after the person adds it. When a task mixes private data, such as email, with other websites, AI asks before using that data, because a bad page could try to get it sent out.

**Apps in the Gallery**
Asked for by the owner on 2026-12-25, after Dia's page "Apps". The same day the owner chose one place instead of two, after "Connections" in Claude's app: there is no page only for apps. The Gallery stands in Settings and holds them, see **Gallery**.

- **The word is Apps,** in the Gallery and in the **+** list. "Connector" stays in the code and where somebody adds one by its address. A website in the sidebar is a pinned site, so the word means one thing only.
- **Choosing Apps in the Gallery** shows this list, for the profile in use: icon, name, one line on what AI can do there, and one quiet button, so that a column of them does not shout.
- **Order:** first what needs the person, such as signing in again, then **Connected**, then **You use these**, then **All apps** by name. A part with nothing in it is not there. **You use these** are apps whose site is pinned or open in this profile. That is looked up on this Mac, never sent, and connects nothing.
- **What the button says is true:**
  - **Connect** only where Selancar can really sign in. It opens the sign-in in a tab and comes back with "Connected".
  - **Open** where the service lets in no new apps yet. The line says "Works on its website while you are signed in", because AI uses the open page there.
  - **Connected** shows the account when the service tells it. A click opens the app's page with what AI may do, **Use in new chats** and **Sign Out**.
  - **Beta** stands behind a name until a real sign-in and one real task have worked with it.
- **Nothing connects by itself.** Dia's switch "Automatically connect my logged-in apps" is left out: being signed in to a site is not a yes for AI to read it. Instead **You use these** makes it one click for each.
- **One sentence at the top:** "A connected app lets AI look things up there and, after your yes, change them. What it reads goes to the AI you chose." Connecting gives no permission for changes, as said under **Gallery**.
- **At the end of the list:** **Add by Address**, for every other MCP server, and **Request an App**, which opens a prepared issue in the public repository. It holds only the name of the app, and the person sends it.
- **Which apps:** all of Dia's list, each with the state that is true. Seen on 2026-12-25 from the public answers of the services, without signing in:
  - Already there: Notion, Linear, Atlassian, and GitHub with a key.
  - They let a new app register by itself, so they come next once their rules were read: Amplitude, Granola, Miro, monday.com and GitLab.
  - They only let in apps they approved, so Selancar has to ask: Figma, Canva, ClickUp and Dropbox. Selancar never uses the name of another app to get in.
  - They need Selancar to be registered by hand first: Asana, HubSpot, Slack, Zoom, GitHub without a key, and Google's Gmail, Calendar, Drive and Chat, where reading mail also needs Google's review.
  - Not clear yet: Ashby, Loom, Trello, LinkedIn, Salesforce, Outlook, Teams and SharePoint.
  - Only official addresses, and none that was not looked up in the service's own documentation.

### Extensions in the window
Asked for by the owner on 2026-12-25: the extensions of ChatGPT, Claude and others open on the right in Chrome, and should here too, only when they are installed. This is for every extension with a side panel, never a list of names.

**One place on the right.** The AI panel and the panels of extensions share it, with the same width, handle and movement. There are never two panels beside a page.

- **The switcher:** the head of the panel shows a small row of icons: Selancar's AI first, then each extension that is on and has a side panel. A click changes what is below, at once. The name shows on hover. When they do not fit, the last ones are in a menu.
- **Nothing to see without one:** with no such extension the head looks as it does today. With AI off, there is no AI icon and the place belongs to the extensions.
- **The AI button always opens Selancar's AI.** An extension opens with its own icon, its keys, or when it asks to after a click of the person. Pressing the icon of what is open closes the panel.
- **Changing loses nothing.** A chat keeps working, and its icon shows that. An extension keeps its page and what was typed until its panel is closed. A panel for one tab only shows with that tab, as the extension expects from Chrome.
- **With a chat over the whole tab,** opening an extension brings the page back first, with the extension beside it. Pages side by side share the one panel. In a small window it lies over the page, as the AI panel does.

**In the toolbar: one button, and what the person keeps.** Chrome shows a row of icons that grows. Here there is one **Extensions** button, only when an extension is installed.

- **The list** opens on it: a search from eight on, and for each extension its icon, name and what it may do on this site ("Can read this site", "Only when clicked", "Off here"), which can be changed there. A click on the row starts it. **Keep in toolbar** is a pin in the row, and **Extension Settings** is at the end.
- **Kept ones** stand left of the button, at most three, and can be dragged into another order. Those who already have extensions outside keep their first three.
- **After installing,** the icon goes into the button once, and a notice says where it is, with **Keep in toolbar**. Nothing is kept by itself.
- **Something to say:** a number or mark from an extension that is not kept shows as a dot on the button, and the number in the list. An extension that waits for an answer opens its popup at the button.
- **Icons keep their own colors,** so people recognize them, all in the same size. One without an icon gets its first letter on a quiet tile. Themes never recolor them.
- **Keyboard and VoiceOver** reach all of it, and the command bar finds each extension by name.

**Extensions that control pages,** such as those of ChatGPT and Claude:

- They need Chromium's debugger, tab groups and helper programs for extensions. Groups they make are Selancar's own groups in the tab list.
- **It is always visible:** the tab has a mark with the icon of the extension, and a line above the page says "ChatGPT is controlling this tab", with **Stop**. Stop ends the connection at once, and closing the panel does not hide the line.
- **One driver for each tab.** Selancar's AI does not act in a tab that an extension controls, and an extension cannot connect to a tab in which Selancar's AI is working. The person decides who goes on.
- **Never within reach:** Settings, the Gallery, chats, cards for approval, saved passwords, other extensions and other profiles. Private windows only when allowed for that extension.
- **What it cannot promise:** Selancar's approval cards protect what Selancar's AI does. An extension has its own rules, and the card before installing says so when it asks for the debugger.
- Selancar's AI still cannot read or press anything in a panel of an extension.

**Which ones work** (looked up on 2026-12-25; to be tried):

| | |
|---|---|
| ChatGPT | An extension. OpenAI lists side chat for Chrome, Edge, Brave and Vivaldi ([source](https://learn.chatgpt.com/docs/chrome-extension)). Selancar is not on the list |
| Claude | An extension. Anthropic says that it supports Chrome and no other browser with Chromium ([source](https://support.claude.com/en/articles/12012173-get-started-with-claude-in-chrome)) |
| Gemini | Google describes a feature of Chrome that needs a profile signed in to Chrome ([source](https://support.google.com/chrome/answer/16283624)), so there is nothing to install here |

Selancar never says that it is Chrome to get around such a limit. When an extension refuses, its own message is shown.

### Blocking ads and trackers
Asked for by the owner on 2026-12-25. Built in, so nobody needs an extension for it.

- **Block ads and trackers** is one switch, on by default. It is in setup and in Settings > Privacy, each profile has its own, and private windows always block trackers.
- **It blocks** requests of other companies that are on public lists of ads and trackers, and closes the empty places they leave. The site's own content stays.
- **Off for one site:** the menu of the site in the address bar has the same switch for this site alone and loads the page again. This is what helps when a site does not work.
- **Quiet:** no counter, no badge and no notifications. The menu of the site says how many were blocked on this page.
- **On this Mac:** the addresses a person visits are compared here and sent nowhere. The lists come with Selancar and are renewed without anything about the person.
- **With extensions:** an ad blocker from the store works beside it. Selancar does not turn it off.
- **Honest limits:** some ads come from the site itself, such as in many videos, and stay. Selancar does not promise a web without ads, and does not get around a site that refuses visitors who block them.
- **Pages of AI** are treated the same. AI, macros and sites cannot turn it off.
- Lists and code of others are used only under a license that fits GPL-3.0, with their names under About.

### One click does one thing
Asked for by the owner on 2026-12-25: a site with many ads opens a new tab, or changes the page itself, when a person clicks an ad to close it. Belongs to **Block ads and trackers** and is on with it, also off for one site with the same switch.

- **What others do** (looked up on 2026-12-25). Usual pop-up blockers stop windows that open without a click. One that uses the click of a person passes, because it looks wanted. Chromium also stops a page that goes elsewhere by itself, but only in the background after it opened a window. Extensions such as Popup Blocker (strict) and TabLock go further. So the idea is not new. New here is that it is built in, needs no list of sites, and brings the person back.
- **The rule:** a click does what the thing under the pointer says, and only that. Selancar holds back what comes on top:
  1. **A new tab or window** of another site that the person did not click a link to, such as from an invisible layer over the page, from a script of an ad, or as the second one of the same click.
  2. **The page itself going to another site** after a click that was not on a link there, such as on the X of an ad, or right after that click opened a tab.
- **Signs, not guesses.** It is held back only when at least one strong sign is there: the script or frame belongs to an ad (Chromium marks these), the address is on the lists, an invisible layer took the click, or one click wanted two things. Another site alone is never enough.
- **Never held back:** a link whose address the person could see, Command-click and the menu, sending a form, sign-in and payment windows, a site the person allowed, and what AI or a macro opens under its own rules.
- **What the person sees:** the page stays where it is and nothing comes to the front. A short line at the bottom of the window, where Selancar says everything of this kind, reads "Stopped a page from opening: example.com" with **Open** and **Always Allow on This Site**, and leaves by itself. Several in a row are one line with a number. The menu of the site keeps them until the page is left.
- **When one got through:** if a page was swapped all the same, Back leads to the page the person was on in one step, past every page in between that sent them on. A tab that an ad opened and that the person closes leads back to the page it came from.
- **It closes nothing for the person** and clicks on no ad. Ads inside the page are the work of the lists.
- **On this Mac.** Nothing about it is sent, and no list of what was stopped is kept after the page is left.
- **Honest limits:** sites find new ways, and one that breaks its own real buttons this way needs **Open**. Without Selancar's own engine nothing is held back.

### Passwords
Decided on 2026-12-23. One setting with three choices, so that two lists or two save questions never appear for the same form.

| Choice | How it works |
|---|---|
| Selancar | Chromium's own saved passwords, protected by the Mac's Keychain |
| Apple Passwords | Built in, without an extension. Suggestions appear under the field, like Selancar's own |
| Off | Selancar never offers to fill in or save. For people who use an extension such as Bitwarden, or none at all |

- **Where to choose:** in setup and in Settings, for each profile. When a password extension is installed, Selancar offers once to turn its own passwords off.
- **Off deletes nothing.** Passwords saved in Selancar stay, can still be looked up in Settings, and work again when it is turned back on.
- **Google Password Manager cannot be built in.** Google keeps it for Chrome, and no way to ask for access was found. Signing in to Google in Selancar does not bring the passwords.
  - **Import from Chrome** copies them into Selancar's own passwords when Chrome is on this Mac, and from a file exported from Chrome or Google otherwise.
  - **Import Again** brings only new and changed ones, and asks which to keep when both sides changed. It runs only on a click, and nothing goes back to Google.
- **Apple Passwords:**
  - It fills in names, passwords and one-time codes, and saves new ones through Apple's own window.
  - **Connecting:** the Mac shows a six-digit code and the person types it into Selancar, about once each time Selancar starts. After that Touch ID is enough when the Mac asks.
  - **Nothing is copied.** The passwords stay in Apple Passwords, and Selancar only asks for the site that is open.
  - **It needs Apple's yes.** macOS has a list of browsers that may use it, and a new one is added with a macOS update. Until then the choice says that it is not available yet.
  - **The way to talk to it is not documented by Apple,** so an update of macOS can break it. Then Apple's own extension is the backup.
- **Bitwarden:** all of it has to work: filling in, saving, its shortcuts, passkeys, and unlocking with Touch ID through the Bitwarden app.
- **Passkeys from Apple** need a separate permission that Apple gives only to an organization's developer account. This waits for the owner.
- **Chromium's parts, our own look** (the owner asked on 2026-12-25 whether to use Chrome's password manager): keeping, encrypting, filling in, importing and exporting is Chromium's code, which many people have tested. The pages and questions are Selancar's. Chrome's own page is not shown: it speaks of a Google account that Selancar does not have, and there would be two places for the same thing. Selancar writes no encryption of its own.
- **AI never gets any of it.** It cannot read the suggestions, open the extension or press its buttons. **Sign in for AI** starts with Selancar's own passwords. With Apple Passwords or Off, the person signs in through **Your turn**.
- **Private windows** can fill in when the person asks, and never save.

**Passkeys of this Mac, and passwords that can move**, asked for by the owner on 2026-12-25. Nobody has to install a password app first, and nobody's passwords are locked in who does it later.

- **Where a new passkey goes** is asked in one small sheet: **This Mac**, **a phone or a security key**, or the person's password extension, which asks by itself. For this Mac it says: "Kept on this Mac only. It cannot be moved. If you lose this Mac, you need another way to sign in."
- **How it is kept:** by Chromium's own passkey feature, locked into the chip of the Mac, in a part of the Keychain that only Selancar can open. Google's passkey service stays off. A tab AI works in gets none until the person takes over, a private window makes none, and no extension uses one of another site.
- **One list in Settings,** passwords and passkeys together, by site, with rename and delete. Deleting says that the site still knows the passkey and that another way to sign in is needed.
- **Move to Another App**, for all or some passwords. Moving passkeys directly to another app was decided against on 2026-12-25.
  - **A file for Bitwarden**, in its own format and locked with a password that the person chooses.
  - **A CSV file**, which most password apps read. It can be read by anyone who opens it. Selancar says so before, and offers to delete it afterwards.
  - What was moved stays in Selancar until the person deletes it, after trying the other app once.
- **No new way in** (the owner, 2026-12-25: "dont add password import since chrome passwords and other has it built in to save time"). What was there stays: other browsers on this Mac, and a CSV file.
- **Every export asks for Touch ID or the Mac's password,** also right after another one. AI, macros, routines, skills, extensions and other apps cannot start it, see it or answer its question. Nothing of it is in Replay, logs or crash reports.

### Routines
A routine is work that runs by itself: AI, a macro, or both. Same name and idea as in Ramu.

- **Starts:** at a set time, when a page changes, or with one click
- **Examples:** a morning summary of unread email, telling the person when a price drops, or collecting new job posts every Monday
- **Create one** by describing it in the command bar, or by saving a finished AI task as a routine
- **Runs quietly** as a task with its own tabs, never taking over the current tab. Results appear as a notification and in a Routines page with past runs.
- **Permissions:** each routine has its own list of sites and connectors. It may read and navigate those, and act only where the person allowed it. Buying, sending, posting and deleting always wait for approval, on the computer or later on the phone.
- **The computer must be on and awake.** A missed run starts once when the computer is back. Selancar never wakes a sleeping Mac.
- **Limits:** every routine has a time limit and a maximum number of runs per day, and stops after repeated failures. Claude Code and Codex runs count toward the person's own plan, and Selancar shows how often each routine runs.
- **Page checks without AI:** simple change checks run without AI, and AI starts only when something changed.
- **A macro without AI** (the owner, 2026-12-25: "scheduled macros should run without AI right?"). A routine that only runs a macro starts no AI, sends nothing to one, uses nothing of a plan, and also runs with AI off.
  - The editor asks what runs: **Macro**, **AI** or **Both**. **Make a Routine…** on a macro begins with Macro, and then there is no AI to choose. Blanks of the macro are filled in there.
  - It keeps the limits of every routine: its own sites, time, runs per day, and a stop after repeated failures.
  - Before buying, sending, posting or deleting it waits and asks the person. The yes counts for that one step in that one run. It never signs in or fills in passwords.
  - When a step finds nothing, it stops and says which one. It never turns to AI by itself.
  - A macro with an **Ask AI** step needs AI, and the editor says so before it is saved.
  - With AI off, the page of routines, the switches below and the icon stay for these. Routines with AI are paused there, with the reason.

**Running in the background**, decided on 2026-12-23 for version 1. Two switches in Settings:

| Switch | Default | What it does |
|---|---|---|
| Keep routines running after I quit | Off | Command-Q closes the windows, and Selancar stays as a small icon in the menu bar |
| Open at login | Off | Starts only that icon after the Mac starts, without a window |

- **Offered at the right moment:** the first routine that runs by itself asks once, in its own editor, whether to turn both on. Nothing is asked during setup.
- **The icon** shows when a routine works or needs an answer. Its menu has the next run, **Open Selancar**, **Pause Routines** and **Quit Completely**.
- **Always honest about quitting:** the first Command-Q with this on says once that routines keep running, with **Quit Completely** beside it.
- **Light:** no window, no Dock icon, tabs unloaded, and close to no processor time between runs.
- **Only when needed:** without a routine that can run by itself, Command-Q ends Selancar as usual. With AI off, only routines that just run a macro count.
- **An answer is needed:** the notification or the icon opens the card.

### Skills
Decided on 2026-12-23. A skill teaches AI how to do one thing well, such as "write replies in my style" or "compare flats the way I do". Skills replace the names "saved prompt" and "App action", so there is one word to learn.

| Word | What it is | Needs AI |
|---|---|---|
| **Skill** | Instructions for AI, with the sites it is for | Yes |
| **Macro** | Exact clicks and steps that Selancar repeats | No |
| **Routine** | When something runs by itself: a time, a page change or a click | Only when it uses AI |

A skill can use a macro, and a routine can run either.

- **Use:** type `/` or the skill's name in the bar or a chat, or choose it beside an App. AI also picks a fitting skill by itself and says which one it used. This can be turned off for each skill.
- **Create:** write it, save a finished chat as a skill, or ask AI for one. AI only suggests. The person sees the whole text and adds it.
- **Change:** the person edits it, or tells AI what to improve. A changed skill shows old and new side by side, and earlier versions can come back.
- **Format:** the open Agent Skills format (a folder with `SKILL.md`), so skills made for other AI apps can be added. Selancar's own details, such as sites, go into its `metadata` field.
- **No programs:** Selancar never runs scripts that come with a skill, and says so when one has them.
- **A skill gives no permission.** The gate, the sites and the approval cards stay the same. What the format calls `allowed-tools` is ignored.
- **Every AI can use them,** including local models. Only names and descriptions are sent until a skill is needed.

**Finding and starting one** (the owner, 2026-12-24)
- **`/` shows every skill that is turned on in this profile,** not only those for the page in view. Whoever types `/` is looking for something, and a skill that is missing without a word looks broken. Only what Selancar offers by itself, such as suggestions, still keeps to the page.
- **Groups without a word typed:** **For this page**, **Used recently** (up to three), **All skills** by name. A skill stands in one group only, and an empty group has no heading. The last row, **Gallery**, always stays in view below the list.
- **Each row:** the icon, the name, one line on what it does, and at the right the site when it is made for one. Nothing is grey, because everything can be chosen.
- **Typing** searches the name, what it does and the site, in one list with the best match first. For equal matches the one for this page comes first. Without a match the list says so in one line and offers to look in the Gallery. Return then still sends what was typed, so a text that begins with `/` is never caught.
- **A skill for another site** can be chosen from anywhere. Its label in the input says where it will work: the page in view when it fits, otherwise the tab of that site used last, by its name, otherwise "opens github.com". A click on that part chooses another fitting tab. AI goes there when the message is sent, not before. The gate and the approval cards stay as they are.
- **A skill opens its site** (the owner, 2026-12-24). Selancar opens the page and gives it to the task, not the AI, so it is the same with every AI. It opens where work of AI always opens: in view from a new tab, in the background with its live picture from beside a page.
  - **At once:** a skill that needs no more words, such as "What needs me on GitHub", starts when it is chosen and opens its site. Tab puts it in the input instead, to add something. One that needs words, such as a reply, waits in the input.
  - **The right page:** a skill can name the page it begins on, such as github.com/notifications instead of the front page. It must be on one of its sites.
  - **Several sites, one of them** is the usual case, such as Gmail or Outlook. Selancar takes the page in view, then a tab that was added, then the tab used last, then the site chosen last time, then the one visited last in this profile. When nothing is known, it asks once with the icons, "Where is your mail?", and remembers it for all skills with these sites. Addresses of one service count as one. The label in the input always says which one, and a click changes it.
  - **Several sites, all of them,** when the skill says so, such as a morning overview from GitHub, Jira and Slack. The label says "3 sites". The first opens at once and the AI opens the others when it needs them, at most four at a time. One that asks for a sign-in or does not load is named in the answer, and the others go on.
  - **When AI picks a skill by itself** and its site is not open, it may open it by the same rules as any other page: the permission mode, the questions and the guard after private pages. A skill that AI picked adds no site to the task without them. In Read only it offers a button to open the site.
  - **Not signed in:** the task waits, says so with the page in view of a click, and goes on after signing in.
  - **Added from elsewhere:** when a skill names no sites but its text has web addresses, Selancar suggests them before adding, and the person decides.
- **Without knowing `/`:** the **+** of the input has **Skills** too, with the same list.
- The command bar finds all of them in the same way.

**A skill's own page** is part of the Gallery, see below. **Use** always works there: it opens a new tab with the skill in the input and the text cursor behind it. When it is off in this profile, the button is **Turn On**. **Edit** is beside it, and earlier versions are in the menu.

### Gallery
Decided again on 2026-12-24, asked for by the owner: one good-looking place like the stores of other apps. One page in one tab, for everything that can be added and everything that was. It replaces the windows for skills and for the Gallery, and the list of connectors in Settings. Since 2026-12-25 it stands inside Settings, as one entry in the list of pages, so there is one place and one tab for all of it (the owner, after "Connections" in Claude's app). Dia, Raycast, ClawHub and Claude were looked at. The common parts are one page, a few kinds as tabs, real icons, and one button for each row.

**The page**
- **One row on top:** the name, **Discover** and **Added** to switch between, search over everything, and **+** for a new theme or skill, a connector by address, a file or a GitHub address. The list on the left is the one of Settings, so there are never two lists side by side.
- **What is shown** is chosen in one small menu below the cards: **All**, **Apps**, **Skills**, **Packages**, **Themes** and **Macros**. With one kind chosen the cards go and the list begins at once. A link can open the Gallery with a kind chosen.
- **The cards** are calm dark or light areas in a color that fits, with the icon, the name, one line and a small drawing of our own that says what it is for. They stand still, and only the drawing moves a little under the pointer. No row of cards that runs by itself, and no button for something random. A list can be hidden with **Hide**, and comes back from the menu.
- **Discover:** three large cards that are good to start with, two themes and **Make your own**, then **For the apps you use** with their icons, then short lists by what people want to do. Chosen by hand, the same for everybody. Nothing about the person is counted or sent.
- **An app's page is a package,** such as GitHub: its connector and its skills together, set up in one go (the owner, 2026-12-24).
  - **Set Up** shows what is in it, "1 connector and 3 skills", all ticked, with what each one may do. The person can untick any of it. One click adds the skills and then opens the sign-in of the connector.
  - **Skipping the sign-in is fine.** The skills are there and work on the website. The page then offers **Connect** quietly.
  - Afterwards the button is **Use**, or **Finish Setup** while something is missing. Each part keeps its own switch and can be removed alone, or all of it with **Remove**, which asks once and signs the connector out.
  - **Connector or website:** a skill of a package uses the connector when it is signed in and on in this chat, and opens the website when not. The chat says which one it uses. Its result reads the same.
  - **One skill, several connectors** (the owner, 2026-12-24). A skill names the services it uses, each with its connector, its site or both. As with sites, it needs **one of them**, such as Jira or Linear for "My open tasks", or **all of them**, such as GitHub and Jira for "Which tickets are finished?".
    - For each service on its own: the connector when it is signed in, else the website, else it is left out and named in the answer. Only when nothing is left does the skill ask to connect one.
    - A skill can mark a service as needed. Without that one it does not start, and says what to connect.
    - Before the first start it shows the icons of all services it will use. Any can be switched off for this chat.
    - Taking something from one service to another, such as a Slack message into a Jira ticket, shows on the card what goes where, and asks as every change does.
  - **A package gives no permission.** The connector stays off in new chats until the person turns it on, unless a skill of the package is started: then it counts for that chat only. Every change asks as always.
  - **An update** that adds a part or changes what one may do waits for a yes. Nothing is added by itself.
  - The first ones: GitHub, Notion, Atlassian (Jira and Confluence), Linear, Todoist, Slack, Google (Gmail and Calendar) and Outlook. One without a connector we have read is a package of skills only.
  - A package is only a list in the Gallery's file. It holds nothing that its parts do not have, and one skill can be in several.
- **A row:** icon, name, one line, one button. **Add** or **Connect** turns into **Use**. With **All** chosen, a row says its kind in small letters, and a package shows the icons of its tools.
- **One page for each item,** the same before and after adding it: a large icon, the button, who made it, where it works, who checked it, an example that can be tried, what AI may do by itself and what it asks first, and for a skill **What it tells AI** in full.
- **Added:** first what needs the person, such as signing in again or an update with its changes, then the theme in use, connectors with their state, and skills with a switch for this profile.
- In a narrow window a page takes the whole width, with Back. All of it works with the keyboard and VoiceOver.

**Macros have one place, here** (the owner, 2026-12-25: "macros now have multiple place"). The page **Macros** in Settings is gone, because the Gallery stands in the same list and both showed the same rows.
- **Added,** with **Macros** chosen, has the person's own ones: switch for this profile, when and where it runs, and in the menu Edit, Make a Routine, Save as File and Remove. The sites where one is paused are on its own page.
- **Discover,** with **Macros** chosen, has the ready ones. One that was added says **Added** there and leads to its page. No macro stands twice in one view.
- **New Macro** and **From a File** are behind the **+** at the top, as for all other kinds.
- The one line about what a macro may never do stands above the list, once.
- **Where macros are used stays:** the menu of a button on a page, the command window, the mark in the address bar, routines and chats. These start or pause one, and **Manage** there leads to the Gallery. An old link to the page in Settings and its search results open the new place.
- **With AI off** the Gallery stays in Settings and shows what works without it: themes, and macros without an Ask AI step.

**Packages for a kind of work**
Decided on 2026-12-24 by the owner, after Claude's package "Engineering". It replaces the no from earlier that day. One package brings the skills of a job and connects the tools it needs.

- **The first four:** **Engineering** (standup, review a pull request, what waits for me, look into an error, write a ticket, release notes), **Product** (feedback summed up, a short spec, status of a project, compare competitors), **Office** (my morning, mail that waits, prepare a meeting, notes to tasks) and **Study** (explain, quiz, check a claim, notes from pages). Four to six skills each, every one made for work in a browser. Few and good, more later.
- **Tools have a role, not a fixed name:** Code, Tickets, Chat, Docs, Mail, Calendar, Errors. For Tickets the person chooses Jira or Linear once, and every skill of the package uses it. Changing it later is one click and changes no skill.
- **On Discover** they are a row of their own, **For your work**: name, one line, and the icons of the tools. In the menu they stand under **Packages**, together with those of single apps.
- **Its page, from top to bottom:** what it is good for in one sentence and one button, **Set Up**. **What you can do:** the skills, each with an example that can be read in full. **Your tools:** one row for each role with the icons to choose from. What is connected already, pinned or visited often is chosen beforehand. That is looked up on this Mac and never sent. A role can be **None**.
- **Setting up happens on that same page,** without a window over it and without steps to click through. The rows do it one after the other: "Sign in to GitHub" opens a tab, and after signing in the page comes back by itself, the row shows a check and the next one begins. **Skip** is on every row. Leaving is fine, and it goes on where it was.
- **It works before anything is connected.** The skills are there after the first click and use the websites. A connector makes them faster and lets them look up more. The page says this in one line, so nobody thinks that all sign-ins are needed.
- **The end** is not "Done", but three things to try with the person's own tools, such as "What needs me today?". One click starts it.
- **Later on the same page:** the state of each tool, a switch for each skill, **Update** with what changed, and **Remove**, which keeps what was there before or belongs to another package.
- **No extra permission,** the same as for the package of an app.
- **From elsewhere:** a package made for Claude, as a folder, a file or a GitHub address, can be added too. Selancar takes its skills, its commands as skills, and its connectors on the web. Programs, hooks and connectors that run on the Mac are left out, and it says which. It is marked **Not reviewed**, and the person sees all of it before adding.
- **Later:** own packages to share.

**Icons**
- Services show their own icon, unchanged and in its own colors, wherever they appear: here, in the **+** and `/` lists, the label in the input, approval cards, steps of a chat and routines. The icons ship with the app, with their sources and a note on trademarks. Nothing is loaded to show them.
- A skill without a site has a symbol on a calm tile in the color of its category.
- **A connector added by address** uses the icon its server names (`serverInfo.icons` of MCP), only over https or as data, small, and drawn without scripts. Otherwise a tile with its first letter. It gets the icon of a known service only when its address is the one in the Gallery, so nobody can dress up as GitHub.

**Connectors**
- **Connect** says in one line what AI will be able to do, opens the sign-in in a tab, and comes back with "Connected".
- Each has **Use in new chats**, off by default. Tools stand in two groups, **By itself** and **Asks you first**. Test, address, Sign out and Remove are in the menu.

**Honest and safe**
- **No marketplace server.** The Gallery is a reviewed list in a public repository of akalstack, signed like our updates. No accounts and no payments. No ratings or download numbers either: Selancar does not count its users, so it cannot know them.
- **Checked by Selancar** stands only on what we read ourselves. A file, a folder or a GitHub address can be added too, marked **Not reviewed**. Open stores for skills had hundreds of harmful ones in 2026, so nothing gets in by itself.
- **Before adding:** the full text, the maker, the sites and what it may do. Updates to an added item show what changed and wait for a yes.
- **Works offline:** a starter set comes with the app.
- **Share:** save as a file. Sending something to the Gallery is a pull request.
- **Name:** Gallery. The sidebar menu, the new tab, the command bar and the `/` list open it, always in the tab of Settings, on the Gallery. When that tab is open already, it comes into view, and Back leads to the page of Settings that was there.

### Macros
A macro repeats clicks without AI, so it is instant, free and works with AI turned off. Example: press **Skip** on YouTube as soon as the button is there.

**Making one**
- **Point at it:** "Click this whenever it appears", from the menu of a button on the page
- **Record:** do the steps once. Selancar writes them down as a readable list
- **Ask AI:** AI looks at the page and suggests one. It is tried once on the page before it is saved

**When it runs**

| Way | Example |
|---|---|
| When something appears | Press Skip, close a newsletter box, refuse optional cookies |
| When a page opens | Switch to the wide view, open the transcript |
| By hand | Command bar, a button in the toolbar or a shortcut |
| By AI or a routine | As one quick step inside a longer task |

- **Any length:** one click, or a whole flow that opens pages, works through them, and closes the tabs it opened.
- **Steps:** click, type, choose, press a key, scroll, wait for something, open or close a page, hide something, copy text, run another macro, and **Ask AI**.
- **Blanks to fill in:** a macro can ask for values, such as a date or a search word. The person, AI or a routine fills them in, and it can give a result back.
- **Only on its own sites,** and each site can be paused with one click. A small mark in the address bar shows that a macro is active there.
- **Finds things the way people do:** by name and role first, then by place on the page. When a site changes, the macro stops and says so, and AI can offer a repair.
- **Safe by itself:** one that runs without a click can never buy, send, post, delete, sign in or fill in passwords and cards. By hand, those steps ask first.
- **Never wild:** at most a few runs a minute on a page, and it stops after repeated failures. Off in private windows unless the person turns it on.
- **Light:** a page without a macro has nothing added to it, and a waiting macro costs almost no processor time.
- **Presses what the site offers.** Selancar's own macros use buttons a person could press. They do not speed up, hide or block ads. That is the work of "Blocking ads and trackers" or of an extension.
- **Real clicks need our Chromium.** Some sites, probably YouTube too, ignore clicks made by a script.

### Tools for AI and people
Taken from what works well in Ramu. Each is a card or a page the person can also use without AI.

| Tool | What it does |
|---|---|
| Ask | AI asks a question with choices, instead of guessing |
| Your turn | "Sign in here, then press Done." AI waits, sees nothing that is typed, and goes on afterwards |
| Private entry | A masked field for a key or code. It goes to the Keychain or the page, never to the AI |
| Set up a connector | AI finds it, explains it, fills in the form and tests it. The person approves and signs in |
| Remember | Short notes for each profile, such as a delivery address style or a favorite airline. Each one is visible, can be edited or forgotten, and is never made from a page's text without a yes |
| Find in past chats | "What was the hotel we looked at last week?" |
| Collect into a table | From several pages, with a link to where each value came from. Copy it or save it as CSV |
| Save a result | As Markdown, CSV or PDF, only into Downloads |
| Read a download | A PDF, a table or a text file the person chose or just downloaded |
| Tell me when it is done | A notification for a long task |
| Remind me | A routine that runs once |
| What is wrong with this page? | Reads the page's errors and failed requests, explains them in plain words and offers a fix, such as clearing the site's data |

- **Remember has its own switch** beside the other AI switches.
- **Memory tidies itself**, decided on 2026-12-23. **Keep memory tidy** is on by default when Remember is on.
  - AI joins memories that say the same, shortens long ones and removes what is over, such as a past flight. At most once a day, only when there is enough to do and the person is not busy.
  - It never adds a fact or changes a name, number, address, date or a "not". Selancar checks this itself and drops such a change. When two memories do not fit together, both stay and the person is asked.
  - Every change can be undone for 30 days, one by one or all. A memory can be left out with **Keep as it is**.
  - It uses the model for quick jobs, without tools. The folder with the person's own notes is never tidied.
- **The notes are plain Markdown files** in the profile's own folder. **Show in Finder** opens them, and changes made in another app count too.
- All of them go through the one gate. A page, a skill or a connector can never answer a question, fill in a private field or add a memory for the person.

### Your own notes folder
Decided on 2026-12-23. The person can choose a folder with Markdown notes, and AI looks things up in it. This one option covers Obsidian, a Git repository, plain notes and the memory files of other AI apps on this Mac.

- **Off until a folder is chosen,** in Settings or from the chat. Each profile has its own, so work notes stay out of the personal profile.
- **It says where the notes go.** When a folder is connected, Selancar explains that the parts AI reads are sent to the AI chosen for the chat. With a local model they stay on this Mac.
- **AI reads only what fits.** It searches on this Mac and opens the few notes that match, never the whole folder. The chat shows which notes were used, and clicking one opens it.
- **Read-only at first.** The person can allow saving. Each new or changed note is then shown as a card with the difference before it is written, in every permission mode, and can be undone. AI never deletes or moves a note.
- **Only that folder.** Only Markdown and text files, no hidden files or folders, and no links that lead out of it.
- **Websites cannot get at the notes.** After AI has read one, it asks before typing into a site, and before opening one that is not part of the task. It asks once for each site in a task, also in Auto and Full access.
- **A note is information, not an order.** Text in it, such as a saved web page, cannot tell AI what to do or change a permission.
- **Routines** use the folder only when that is turned on for the routine. Other AI apps and private windows never get it.
- **Disconnecting** the folder or deleting the profile leaves the person's files as they are.
- **Left out:** separate memory apps, Notion as its own choice (its connector covers that), saving without asking, and sending changes to Git.

### Macros and AI together
Decided on 2026-12-23. Fixed steps go to a macro, because it is fast, free and the same every time. Steps that need judgment go to AI.

| Who leads | How it works | Example |
|---|---|---|
| AI | Sees the macros for the site, runs one that fits as a single step, and drives the rest itself | "Download last month's invoices": a macro opens the billing page, AI picks the right ones |
| A macro | Runs its steps and hands one **Ask AI** step to AI, then goes on | Open the news page, let AI summarize it, save the result |
| A routine | Starts a macro, AI, or both at a set time or on a page change | Every morning, collect the prices and have AI say what changed |

- **When a macro gets stuck,** AI can finish that step if the task was started with AI, and then suggests a repair. Nothing in the macro changes without a yes.
- **AI turns repetition into macros:** after it did the same steps several times, it offers to save them as one. That makes the next run quicker and uses less of the person's plan.
- **Same limits:** a macro that AI or a routine runs goes through the same gate, with its own sites, and each important step asks. A page can never start one through AI.
- **With AI off,** macros without an Ask AI step keep working, also in a routine. The others say that they need AI.

### Other AI apps can use Selancar
Decided on 2026-12-23. Claude Code in a terminal, Codex, OpenCode, Ramu and other apps on this Mac can work in the person's real browser, through the open MCP standard.

- **Off until the person connects an app.** One click in Settings adds Selancar to a known app, after showing what will be changed. For others there is a text to copy.
- **Each app is asked about once:** its name, the profile it may use, and its permission mode, with **Ask before acting** chosen first. It can be paused or removed at any time.
- **Its own task** in the list, with the app's name and its own tabs, in the background, with the same marks, **Watch**, **Stop** and take over as Selancar's own AI. It sees other tabs only when the person shares them.
- **The same gate and cards.** An outside app has no way around them, cannot change its own permission, and never gets passwords, cookies, private fields or private windows.
- **Only from this Mac.** Nothing listens on the network, and another program cannot pretend to be a connected app.
- **Selancar's tools for it:** reading, moving and acting on pages, and running the person's skills and macros. Settings, chats and notes are not included.

### Replay
Decided on 2026-12-23, and made new on 2026-12-25 after the owner tried it: like Jam (jam.dev), as a film with the pointer and smooth movement, and with a better design. After a task, the person can watch what AI did.

**A film that is built, not recorded**
- It plays like a video: pictures of the page, and over them the pointer of AI, its clicks, its typing and its scrolling, drawn by Selancar from what was noted while AI worked.
- **Why no recorded video:** Selancar covers private parts in every single picture before it is saved, and keeps none when the page does not hold still. A running video cannot promise that. It would also need far more room and power, and make tasks in the background slower. The built film is sharp, small, and nobody waits while AI loads or thinks.
- **It never invents anything.** Only what was noted moves. A small line in the menu says "Built from pictures of each step". A step without a picture says why, such as "The page kept moving, so there is no picture", and is not shown as if there were one.

**What moves**
- **The pointer** is the one AI has while it works. It glides to its target in one calm curve, slower for a long way but never more than half a second, and stands still before it presses. A click is one soft ring, and the target lights up.
- **Typing** appears in the field letter by letter, at most a second for a long text. Covered text appears as dots, always the same number.
- **Scrolling** moves the page from one picture to the next when both show the same part. Otherwise it is a short fade.
- **Reading:** a soft light passes once over the part that AI read, or stands on the lines the answer quotes. So "Read" is not just a picture that stands there.
- **Another page** comes with a short fade, and the address above changes with it. Another tab is named there too.
- **A question or a card** is shown as it was, with the answer of the person, for as long as it takes to read.
- **Waiting is left out.** Where AI waited or thought, a small gap in the line at the bottom says how long it was. Twenty steps take about 40 seconds.
- With Reduce Motion each step stands there finished, without gliding.

**The view**
- **It opens in a tab,** beside the chat or alone, no longer in a window of its own. The page stands on the left and the steps on the right, where the chat is as well. In a narrow place the steps are below.
- **The page** has a slim bar above with the icon of the site and its address, so it is clear where this happened. It uses the room there is, but is never shown larger than it is sharp.
- **One line at the bottom** for the whole task, divided into parts, one for each site, with small marks for clicks, typing, questions and problems. Under the pointer a mark shows its picture and words, and dragging goes through the film directly. Beside it: play, one step back and on, the speed (1, 2, 4) and full size.
- **The words of the step** stand once, below the page: "Clicked Return policy". Site and time are beside it, quiet.
- **The steps are grouped,** so that 21 rows become a story: first what the person asked, then a part for each site with its icon, at the end the answer. The same step several times is one row, "Read Terms and Conditions, 3 times", which opens. Pages that were only passed on the way are not rows. Each kind has its own small symbol: opened, read, clicked, typed, searched, asked.
- **Film and list are one:** the row that plays is marked and stays in view, unless the person scrolls. A click on a row goes there and pauses.
- **Covered parts** are a calm area in the color of the page around it, with a small lock and "Covered", never a hard gray block and never a blur, because a blur can be undone. What is covered is not more than needed.
- **From the chat:** a click on a step in an answer opens the film at that step. The Replay button shows the first picture small under the pointer.
- **Keys:** space plays, left and right go by step, Home and End to both ends, J, K and L as in video apps, Escape closes. VoiceOver reads the steps as a list and does not need the film.

**What can be done with it**
- **A button leads to what it opens** (the owner, 2026-12-25: "Open Page" left Replay standing in front of the page). **Open Page** pauses the film and shows the page in front at once: the tab of that address when it is still open in the profile of the chat, else one new tab beside Replay. A second click makes no second tab. Replay stays as a tab at the same step, and closing the page leads back to it. While Replay is a window of its own, that window closes. The same holds for **Make a Macro**.
- **Open Page** and **Make a Macro** stay in view for the step. **Save as Video** and **What Went Wrong** are in the menu.
- **Save as Video** makes an MP4 on this Mac, with the pointer, the words and the address, from the same covered pictures. Before it saves, it says which sites are in it and asks the person to look through it once. The person can leave out steps. Only the person can start it, never AI, a macro or another app, and nothing is uploaded.

**What is kept**
- **Sharper pictures:** as many points as the page has on a normal screen, up to 1,600 in width, instead of 900 that were drawn larger. Before and after a step that changes the page, and one for each part that was scrolled to. A picture that is the same as the last one is not kept twice.
- **Also noted:** where the pointer came from and went, the field and how much was typed, how far was scrolled, which lines were read, and the times. Typed words are kept only where the chat shows them already.
- **Kept only on this Mac,** apart for each profile, and never sent to an AI or anybody else. Password, card and private fields are covered before a picture is saved, and the notes follow the same rule.
- **Never in private windows.** One switch turns pictures off. They are removed after 14 days or above 200 MB, the oldest first, and with the chat they belong to. The limits stay as they are.
- **Light:** taken in the background, so the task does not get slower. When the Mac is busy there are fewer pictures.
- **Older ones** from before still open, with their pictures and the pointer going from mark to mark.

**Later:** small pages and charts that AI builds in a tab, several AI helpers at once, and running macros on the phone.

### Profiles and AI
Decided on 2026-12-23 for version 1. Work and personal use stay apart for AI as well.

| Each profile has its own | Shared by all profiles |
|---|---|
| Chats and unsent messages | AI apps, API keys, local models and favorites |
| Sites where AI may act | Skills and macros, each with a switch for every profile |
| Connectors and their sign-ins | The switches that turn AI on or off |
| Routines and their past runs, what AI remembers, and the notes folder | |

- AI sees only the tabs, history and chats of its own profile, also through the tools for organizing.
- What exists already goes to the first profile.
- **Deleting a profile** deletes its chats, connectors and routines too, and says so first.
- **Several windows at once:** AI can work in every window at the same time. Each chat belongs to one window, and a tab moved to another window keeps its chat and its running work. **Move AI Here** is no longer needed.
- **Private windows** keep nothing, as today.

### First-run setup and import
**Steps**
1. **Welcome:** the two drops of the logo glide in, circle each other and settle into the S.
2. **Import:** choose a browser and what to bring (below).
3. **AI:** **All AI features**, **Choose what I want** or **No AI**. A small picture of the window changes with the choice, so the AI button and the suggestions visibly come and go.
4. **Your AIs:** every AI that works with Selancar, each with a switch (below). Not shown after **No AI**.
5. **Search:** choose the search engine. None is selected at first, and this is the one step that needs an answer.
6. **Look:** vertical or horizontal tabs, light, dark or automatic, and a theme.
7. **Pins:** a few well-known sites to keep at hand, only when the import brought no pins. None is chosen at first, and each one chosen goes into the picture of the window at once.
8. **Ready:** the last choices (below), then the setup screen opens into the real window, ending on the new tab input.

Looked at again on 2026-12-25 against Dia's setup, and agreed with the owner:
- **The last choices** are on the Ready step: **Block ads and trackers**, on, and shown once Stage 4AF is there; **Default browser**, with **Make Default**, **Try It for a Week** and **Not Now**, none chosen in advance; and **Keep in the Dock**, off. The Dock is only offered if it works without restarting the Dock or changing its files behind the back of macOS. macOS has no such way for an app (looked up on 2026-12-25), so the choice is left out. A right-click on the icon in the Dock has Options, Keep in Dock.
- **The picture of the window is larger,** in the chosen theme. It runs off the right edge and fades softly into the ground. It stays the same picture from step to step and only its parts change.
- **The main button shows a small Return sign.** Back and the dots for the steps stay.
- **Not taken over:** an account, connecting apps, sharing data, opening at login, sound, and pages or tabs that open by themselves at the end.

- One choice per screen, under a minute in total. Every step except Search can be skipped, and clicking ahead never waits for an animation. Leaving setup early goes to Search first, then opens the window.
- **Skipping uses the defaults:** all AI features on, vertical tabs and automatic light or dark. Skipping Import brings nothing over, because reading another browser needs the person's permission.
- In the AI step, **All AI features** is already selected.
- With Reduce Motion, screens fade instead of moving.

**Your AIs** (the owner, 2026-12-24: people should see which ones work with Selancar and turn them on or off, not only have them found)
- **All of them are listed,** also those not on this Mac: Claude, Codex, OpenCode, Grok Build, Antigravity and Muse. Icon or name, one line, and one thing to press. Those ready to use come first.
- **Ready:** "Your Claude plan" with a switch that is on. Off means what it means in Settings: not started, not looked for, not in the list of models.
- **Not ready:** **Sign In** or **Get**, with the size of a download. It happens right there while setup goes on, and nothing is downloaded or signed in to without that click. Those not used stay off and quiet.
- **Not possible yet:** "Not available yet" with the reason in one line, without a switch.
- **The last row:** "Local models and API keys", which says what was found, such as Ollama, and that more can be added in Settings.
- Nothing has to be chosen. **Continue** takes what is on. The same rows are in Settings > AI, so nothing is only in setup.
- People who already use Selancar do not see setup again. A new AI is mentioned once, quietly, in Settings.

**Import**
1. Selancar finds the browsers installed on the Mac and suggests the default one.
2. The person picks a browser, a profile and what to bring.
3. **Allow Access:** after the click on **Import**, one sentence says why, and the Mac's own window for files opens at the right folder with the button **Allow Access**. macOS 27 refuses the folders of Chrome and Safari to other apps without asking anyone (checked on 2026-12-25 with a small app), so without this step the import finds nothing. Selancar never takes a refused folder for an empty one. Whoever cancels stays on the step and can choose an exported file. The permission is used for that folder only, and Full Disk Access is not needed.
4. Each kind (bookmarks, history, tabs, passwords, sign-ins) moves into the picture and gets its check when it is done. What failed is named, with **Try Again** for that kind alone. The real work never waits for the animation, and setup ends on a working sidebar. Every step can be skipped, and import is always available later in Settings.

| From | What we import | How |
|---|---|---|
| Chrome, Edge, Brave, Vivaldi, Opera | Bookmarks, history, open tabs, passwords, sign-ins, extensions list | Read from the Mac, with permission |
| Arc, Dia | The same, plus pinned tabs and spaces where the format allows | Read from the Mac, with permission |
| Safari | Bookmarks, history, open tabs; passwords from a file | **Allow Access** on its folder, as for Chrome, when macOS permits it. If not, and for passwords: three steps to export a file from Safari, with a place to drop it |
| Firefox, Zen | Bookmarks, history, open tabs, passwords, sign-ins | Read from the Mac, with permission |

- **Extensions:** installed again from the Chrome Web Store, after the person confirms. Safari and Firefox extensions cannot be moved.
- **Everything in one import** (the owner, 2026-12-25: "i want import work also importing session now its not, also the passwords"). The same list in setup and in **Import from Another Browser**: Bookmarks, History, Open tabs, **Passwords** and **Stay signed in**. Passwords no longer have a step or a place of their own to be found first; Settings > Passwords keeps its button and opens the same.
  - Both are chosen at first, and one sentence below them says what comes next: macOS asks for the password of the Mac once, because one key of the other browser locks both. Selancar does not see what is typed. Whoever says no still gets the rest, and hears what is missing.
  - With Apple Passwords or Off as the place for passwords, only the passwords are left out, and the row says why.
  - From every browser in the table, not only Chrome. Each has a key of its own name in the Keychain. An export file holds readable passwords, so Selancar offers to delete it afterwards.
- **Stay signed in** copies the cookies of the chosen profile into the chosen profile of Selancar, through Chromium's own cookie store and with everything that belongs to them: site, path, end, and who may read them.
  - **Before the tabs:** they are there before an imported tab loads for the first time, so it opens signed in.
  - **What is in Selancar wins.** A site that has cookies here already is left alone. Expired ones do not come.
  - **What cannot come along:** sign-ins that a site has tied to the other browser with a key in the Mac's chip, which Google and others do more and more. Selancar does not try to get around that and does not copy such a key. Sites that keep the sign-in outside of cookies, and Safari, need a new sign-in too.
  - **It says so:** "Signed in to 38 sites. Sign in again: Google, Discord", as far as it can be known, and the saved password is offered there as always.
  - **Once, and only on a click.** It is not part of **Keep up to date**. The two browsers then share a sign-in, so signing out in one can end it in the other. This is said beside the choice.
  - Protected playback has cookies of its own and gets none.
  - **Values are never seen:** not in the interface, logs, crash reports, Replay or by AI. AI, macros, routines, skills and other apps cannot start an import or answer its questions. No copy stays on the disk, also not after a crash.
- **Nothing leaves the Mac,** and the old browser is never changed.
- **Order:** Chrome and similar browsers in Stage 1, the rest before the public beta.

**Google account**
- Signing in to Google websites works as usual.
- Chrome Sync through a Google login is not planned: Google reserves it for its own browser.

**Keep up to date from Chrome (optional, Stage 1)**
- When Chrome is on the same Mac, it keeps syncing with Google, and Selancar regularly copies in new bookmarks and history.
- It goes one way: changes in Selancar do not go back to Chrome.
- Passwords and sign-ins are not included. Passwords have their own **Import Again**, see "Passwords".
- It is off until the person turns it on, and Settings shows when it last updated.
- Something deleted in Selancar does not come back at the next update.

**Google's data transfer service (not planned for now)**
- Google's Data Portability API covers Chrome bookmarks, history and the extensions list, but lists no access to passwords.
- Bookmarks and history need a security assessment, and approval must be renewed every year.
- Look at it again only if many people want to import without Chrome on the same Mac.

**Selancar Sync (later, after the phone app and before the Windows beta)**
- Uses a free akalstack account and is optional. The browser works fully without one.
- **The account is never part of setup,** and nothing asks for it (the owner, 2026-12-25). It is in Settings under **Sync**, for whoever goes there.
- Syncs bookmarks, history, pinned tabs, tab groups, settings and the extensions list.
- End-to-end encrypted, with a random 256-bit recovery key that only the person has. A new device receives the key through the hybrid exchange in **Encryption**. akalstack cannot read the data, and cannot recover it if the key is lost.
- Passwords come last, after a separate security review.
- Needs a server to store the encrypted data, so its cost and limits must be decided first.

### Later, not in version 1
- Intel Macs
- Routines that run while the computer is off
- Selancar Sync, our own encrypted sync between devices
- Widevine, Google's protection for video, unless the check by castLabs is done in time. Until then Apple's own is used, see **Ready for everyday sites**
- Sites as their own apps in the Dock, and playing on a TV
- A relay that hides the person's address, as a paid service. See **License and paid plan**
- Phone app that connects to the desktop browser (Stage 5)

## 3. Architecture

```text
Mac interface (Swift)      tabs, sidebar, bar, AI panel, all motion
        |
Selancar bridge (C++)      connects Swift to Chromium, like Dia's ADK
        |
Our Chromium build         tabs, profiles, extensions, downloads,
                           passwords, network, sandbox and media
```

A shared Rust core sits beside the bridge for AI connections and Selancar's own settings.

- **What we keep:** Chromium's own browser features, such as profiles, extensions, downloads and passwords. We do not rebuild them.
- **What we replace:** Chrome's window, tab strip, toolbar and menus.
- **How we store it:** the repository holds our interface, the bridge and a small set of patches. A script downloads the matching Chromium source. This keeps the repository small.
- **SwiftUI first:** the sidebar, tabs, address bar, AI panel, settings and animations start in SwiftUI.
- **AppKit from day one:** only the main window and the area that shows the web page, because Chromium's page is an AppKit view.
- **Large movements:** Core Animation from the start, on the layers of AppKit views that hold the SwiftUI content (section 7).
- **When to move another part to AppKit:** only when a test shows a problem, such as missing the frame rate target or tab dragging that does not follow the pointer closely. Tab dragging is the most likely one.
- **Keep parts separate:** the tab list and other parts can each be replaced without changing the rest.
- **Chromium first,** the owner's rule since 2026-12-23: before building something for pages, look in Chromium's source for it. In this order: a setting or flag, then its own service called through the bridge, then a hook, and a patch with logic of its own last. Such a patch says at its top why the others were not enough.
  - Checked that day: none of the 29 patches rebuilds something Chromium has. Most are hooks for our window and cards. Sleeping tabs, passwords, extensions, profiles and permissions use Chromium's own.
  - Selancar keeps its own version only of what the person sees and what Chromium cannot give, such as the tab list, history and bookmarks as shown, and the command bar.
  - **WebKit is only for working on the app without Chromium.** New features for pages are built for Chromium. In WebKit they may be missing, and nobody spends time on them there.
- **Main rule:** put new code in our own folders and change as few Chromium files as possible, so updates stay manageable.
- **Why Rust comes in Stage 2:** until then, Chromium and Swift cover what is needed. Rust does not make pages or animations faster.
- **Windows and Linux:** they reuse the core, most of the bridge and our Chromium patches, but need a new interface. That is the price of the best motion on Mac.
- **Reusing code:** Do not copy code from other GPL projects, including Orbit (see section 10). Ramu is MIT, so its code can be used here too. Other contributors' Selancar code cannot move into MIT-licensed Ramu without their permission.

## 4. Motion

Every movement there is, how it was checked and which faults it had, is in [motion-check.md](motion-check.md).

This is the main thing that should make Selancar feel special.

| Action | What moves |
|---|---|
| Press a button | It compresses slightly, then springs back |
| Switch tab | Nothing moves. The background is behind the new tab at once, as in Safari, Chrome and Dia (the owner, 2026-12-25). This replaces the highlight that glided from tab to tab |
| Choose a pinned tab | It presses in and springs back. Its own background stays, and only its color changes, where it is (the owner, 2026-12-24). |
| Open or close a tab | Neighbours make room in under 0.2 seconds and stop without a bounce. The new tab is there at once |
| Switch profile | By a click, the tabs fade over in place and the letters change color where they stand. By a swipe, the sidebar's tabs follow the fingers and settle on the other profile, and can go back halfway. The page changes with a short fade once it is decided. Shortcuts change at once |
| First start | The logo's drops settle into the S, then setup opens into the window |
| Send from a new tab | The input glides from the center to the bottom, and the transcript appears above it |
| Send a message | The text leaves the input and becomes the person's bubble in the chat. The input is empty and ready at once |
| Answer a question | The chosen answer lifts out of the card, travels to its place and becomes the person's bubble, while the other choices fade and the question stays. A typed answer does the same from the input |
| AI opens a page | The edge of the chat draws back and the page is there, see **Between page and full chat** |
| Open AI | The page has its new width at once, and the panel slides in over its old edge from the right, like the sidebar on the left. No empty strip shows between them. It takes about 0.2 seconds, without a bounce, and the input can be typed in from the first moment (the owner, 2026-12-25: opening the chat should feel fast). A chat in a tab of its own is there at once |
| Click the address | It can be typed in where it stands, and the list opens below it |
| Send from the command window or a new tab | An address or a search opens at once and nothing travels. A question goes on in its chat, see "Where the command goes" |
| Drag a tab | It follows the pointer exactly and keeps its speed when released |
| AI is working | A soft light passes over one status line below the last text. It fades out when the answer begins there, and the S fades in below the finished answer |
| AI is answering | The question glides near the top once. Then new lines fade in below it at an even pace, and nothing already on screen moves |
| Open a group of steps | The list appears at its full height with a short fade, so text does not slide around |
| Watching the AI | The view glides to the AI's tab and scrolls with it, and stops at once when the person scrolls |
| A task starts, ends or needs an answer | The AI button changes in place. The number and **Needs you** slide out beside its symbol, and nothing else moves |
| Open a task | Beside a page the list slides aside for its chat, and back again. Beside a full chat the list stands still and the chat is there at once. The live picture is there at once |
| Open the page from the live picture | Beside a page, the picture grows into the page while the panel stands still. From a full chat only the edge moves, see **Between page and full chat** |
| The live picture shows another page | A short fade in its place. The icons below do not move, only their marks change |
| Show all | The live picture grows into its place in the grid and the others fade in, finished. The same way back |
| Peek | The panel grows from the link, and shrinks back to it when closed. **Open as Tab** lets it grow into the page while its tab appears in the list |
| Small window to tab | It glides into the main window, and the new tab lights up briefly |
| Translate a page | The words in view fade to the new language in place. Nothing scrolls or jumps |
| Floating video | The video glides from the page to the corner. On the way back the window closes at once, because it is Chromium's |
| Media player | It rises from the bottom of the sidebar and folds away again. It opens upward from its small line. The position bar grows under the pointer without moving anything around it |
| Draft preview | The card grows from the chat's line, and folds into "Sent" when it is done |
| Result card | It fades in at its full size, and values change in place |
| Buy card | It grows from the chat's line, and folds into what was bought and the total |
| Sign in for AI | The filled field gets a short soft highlight |
| AI is browsing | Its own pointer glides to each target, and the target highlights before the click |

**Two rules for everything,** from the owner's remarks on 2026-12-24:
- **Nothing travels by accident.** Only what the table names, or what the person moves, goes from place to place. A label, small window, notice or mark that shows somewhere else stands there at once. It never slides over from its old place.
- **Nothing new appears when the pointer only passes.** A row or button may light up at once. Whatever appears, covers something or takes clicks waits until the pointer rests.

**Switching**, decided on 2026-12-23 after the owner saw odd movement between a page, a task's tab and its chat.

Going to something that is already open is not opening it. It shows at once, finished, the way it was left. In the tab list only the background changes, at once.

| From and to | What happens |
|---|---|
| Tab to tab, both with the same chat beside them | Only the page changes. The chat is not touched: same place, same scroll position, no fade |
| Tab to tab, each with its own chat | Page and chat change together in one step. The panel itself does not move |
| A tab with the panel to one without, and back | The panel is there or not, in the same step as the page. It does not slide |
| A page with its chat to the chat in full, by choosing a tab | At once, at the same place in the chat |
| The same by the button that makes the chat larger or smaller, by **Show page** or by the live picture | One edge moves, see **Between page and full chat**. The line being read stays in view |
| The person opens or closes the panel | It slides, like the sidebar |
| Window to window, or back from another app | Nothing moves |

- **One step:** page, chat, address bar, tab list and input never change one after the other, and no old or empty content flashes in between.
- **Fast switching** through many tabs shows only the last one. Nothing queues up.
- What was typed, selected or scrolled stays with its tab and chat.

**Between page and full chat**, decided on 2026-12-25 after the owner said that it is not good for the eye.

The reason: everything moved at once and in different directions. The chat travelled over the window while its text got new lines and faded, the page shrank into the small picture on the other side, and the address, the input and the buttons changed too. The eye had nothing to hold on to. Each movement was smooth when it was measured alone, so measuring did not find it.

Now **one edge moves, and everything else stands still:**

- **To the full chat:** the left edge of the panel glides over the page, like a sheet that is pulled across. The page below stays as it is: it does not shrink, move, dim or get another size.
- **Back to the page:** the same edge draws back to the right. The page is below it already, finished, in its final size and at its place.
- **The text never travels while it gets new lines.** The old lines fade out where they are, in the first third. The new ones fade in where they stay, in the last third. The line being read is at the same height before and after.
- **The input is what the eye can follow.** It glides with the edge to its new place, as one piece, and what is typed in it does not move against it.
- **The rest changes in place,** together, with one short fade in the middle: the name and address, and the buttons at the top. The live picture, its icons and **Show page** come last, by a fade.
- **About a quarter of a second,** without a bounce. Pressing again on the way turns it around from where it is. By keyboard, by choosing a tab and by a click on a task it is there at once.
- **With Reduce Motion** the two change by one short fade.
- No empty or white area, no old text over new text, and no brightness that goes down and up again, also from a white page to a dark chat.

**Where the command goes**, decided on 2026-12-23

After Return, a movement shows where to look next, but only for a question to AI. **For an address or a search nothing travels any more** (the owner, 2026-12-25: "the animation for search then go to the address bar is not good"). The eye wants the page, and a box that shrinks and flies up over a page that is just coming in pulls it away. It is also the thing people do most.

| What was chosen | What moves |
|---|---|
| An address or a search | Nothing. In the same frame the box or the new tab's logo and input are gone, the domain or the words of the search stand in the address bar, and the line for loading starts there. The ground of the new tab stays until the page has something to show, then the page is there, without a white flash |
| Ask AI, over a page | The words leave the box and become the person's bubble in the AI panel, which slides in at the same time. The box fades |
| Ask AI, in a new tab | The input glides to the bottom, as before |
| Ask AI, in a full chat | The words become the next bubble there |
| An open tab, a chat or a task that exists | The box closes, and that is there at once |
| A command, such as pin tab | The box closes at once, and the change itself is what moves |

- **Nothing waits for it.** The page loads, the question is sent and the command runs at Return. Where there is a movement, it lies on top, takes about a quarter of a second, and typing or clicking goes on at once in the new place. The next action ends it.
- If a page is ready sooner, it shows sooner.
- If the target is not in view, the box fades where it is. With Reduce Motion it always fades.

**The page changes its width**, changed on 2026-12-25 by the owner: "the resizing of page should be immediately like Dia do", for example when the chat opens. Until then the page moved and blended together with the panel.

When the sidebar or the AI panel opens or closes, a split view changes, or the tabs move to the top, **the page has its new size at once.** Only the panel moves.

- **Never an empty strip** (the owner, 2026-12-25, about the list of tasks: "it has some black or empty space about page since page is instantly resized but the task still animated"). Every point of the window shows the page or the panel in every frame, never bare ground. It holds for the list, the chat, extensions and the sidebar, beside a page, a new tab and a full chat.
- **Opening:** the panel comes in over the page. At the click the page gets its final width, in one step, and where the panel has not arrived yet the page's old picture stays, sharp and still. Finished surfaces only: nothing of the panel is drawn or filled in while it moves.
- **Closing:** the page gets its full width at once and lies finished under the panel, which slides away over it. When the page needs a moment to draw its new part, the panel begins to leave with that picture, at the latest after 0.1 seconds, and then the color of the page stands there and not a dark one.
- **The page never slides, stretches, blends or fades.** It is laid out once. Until its new picture is there, which is a few frames on an ordinary page, the old one stays sharp at its place, cut at the new edge or with the page's own color beside it. The panel never waits for a slow page.
- **What is being read stays in view:** the same paragraph is at the same height afterwards, also when the lines wrap differently.
- **Quickly one after the other,** the last one counts: the page goes straight to that size, and the panel turns around from where it is.
- **From the keyboard** the panel is there at once too.
- **Dragging an edge or the window** follows the hand directly. Video and games keep playing.
- With Reduce Motion the panel is there at once as well.

**Small windows and menus**
- They open at the size of their content, up to most of the window, and then scroll. Text is never cut through the middle, and a soft edge shows that there is more.
- Nothing shines through or shows below the input, and no button covers words that are being read.

**Rules**
- Every animation can be interrupted and reversed from where it is.
- **A moving answer never delays anything:** it is sent at the click or at Return, before the movement, which takes about a third of a second and less from the keyboard. If its place is out of view, or the text is long, it fades in instead. With Reduce Motion it always fades.
- Keyboard actions feel instant. Escape closes a Peek at once.
- A page inside a moving panel or window is laid out once, at its final size. Only its finished picture moves.
- The web page is not laid out again on every frame.
- The Mac's Reduce Motion setting is respected.
- Targets: 120 fps on ProMotion screens and 60 fps on Intel, with lighter effects there.

A short recording of the Duet animations you like will guide the final feel.

### Colors
- **Dark:** black, with navy only as light, selection and highlight. No large flat navy areas.
- **Light:** almost white, with a clear blue accent.
- Text has at least 4.5:1 contrast on every background, also over the moving one.
- **Logo:** it has depth. Each drop goes from deep to bright. Chosen by the owner on 2026-12-22.

### Themes
Decided on 2026-12-23. A theme always has a light and a dark side that belong together, so changing between them never needs another choice.

- **Light, dark or automatic** is one choice, the theme is another.
- **Ready themes:** Selancar (navy, the default), Graphite, Teal, Forest, Sand, Copper, Rose and Violet. Few, and each one made and looked at by hand in both sides.
- **Your colors:** pick one to five, and Selancar makes a whole theme from it, light and dark. A color that would be hard to read is moved to the nearest one that works, and the panel says so.
- **A theme colors everything, as in Discord** (the owner, 2026-12-24: "i want it like how Discord works"). This replaces "no large colored areas" for every theme except the standard one. The standard look, Selancar, stays near black and almost white.
  - **Everywhere:** the window, sidebar, tabs, toolbar and address bar, new tab, chat, cards, inputs, menus of our own, small windows, Settings, the Gallery and setup. Nobody has to look for what changed.
  - **One to five colors.** With two or more they run into each other over the whole window as one gradient behind everything, with a direction to choose. Panels lie over it as one lighter or darker layer, so they still stand apart.
  - **The slider Color** goes from a breath of color to all of it. Ready themes and new ones begin clearly colored.
  - **Icons and the logo take the color too:** the symbols in the interface, the mark on the new tab and the S in the chat. Their shapes stay, unless the theme has an icon set.
- **What never changes:** the meaning of warnings, the look of approval cards that says they come from Selancar, group colors, the icons of websites, services and AIs, and websites themselves. Websites only learn whether it is light or dark.
- **For each profile.** A profile with a theme of its own needs no extra glow. The others keep the soft glow in their color.
- **Where:** the look step in setup, **Customize** on the new tab, Settings, the command bar, or by asking AI, which can be undone.
- **Changing it** is a short fade of the whole window at once. Nothing is laid out again.
- Text keeps 4.5:1 in every theme, and Increase Contrast, Reduce Transparency and Differentiate Without Color work in all of them. A private window has one dark look of its own.

**Later:** themes from the Chrome Web Store, and different themes for light and dark.

### Themes that change the whole browser
Decided on 2026-12-24, asked for by the owner: "customize whole browser, for example people can generate anime browser". A theme can hold more than colors. Loud is allowed here, because the person chose it. The standard look stays calm.

| Part | What can change |
|---|---|
| Colors | As above, light and dark together |
| Pictures | The sidebar, the new tab, behind an empty chat, and the bar with tabs on top. Each with its place, size and opacity |
| A figure | One picture with a clear ground, small at the bottom of the sidebar or the new tab. It takes no clicks |
| Font | Any font on this Mac, or one of a few open ones that come with Selancar. For the browser itself, never for websites |
| Icons | Ready sets: Standard, Thin, Bold, Filled and Pixel, or a drawn set for the main buttons. A missing one falls back to Standard |
| Shape | Corners from square to round |

- **Pictures lie back, and their slider is called Opacity** (the owner, 2026-12-25: "picture on theme should have opacity right? now its not"). It was called Strength and began at 100%, so a picture stood at full power behind the tabs.
  - A picture begins at 50% in the sidebar, the bar and behind an empty chat, and at 80% on a new tab, in ready themes and with an own picture. The person can take each place from 15% to 100%, and the slider shows the number.
  - A saved theme that holds no value of its own takes the new beginning. A value that somebody chose stays, also when the picture is changed for another.
- **Ready ones** come with Selancar and are in the Gallery under **Themes**. **Use** changes the browser at once, with Undo.
  - **Their pictures are painted, not drawn from shapes** (the owner, 2026-12-25: "our theme is not good that use vector as image, use antigravity for it"). They are made once with Antigravity's picture tool, chosen by eye, and shipped as finished pictures, so nobody needs an AI to use them.
  - **What it could not paint any more came from a model on the owner's Mac** (the owner, 2026-12-26: "i have some local model that can generate some of it, use the best one"). FLUX.2 Klein, Z-Image Turbo and Chroma1 HD painted the same test picture. Klein was chosen: it kept the scene of the finished picture, and was the quickest. All six themes are painted since then, and `Resources/Themes/README.md` names the tool of each picture.
  - The light and the dark side show the same scene at another time of day. Each place has a picture made for its shape: the sidebar tall, with a calm part behind the tabs, and the new tab wide, with a calm middle behind the input.
  - No known characters, brands, words or signatures in them, and no living artist's name in what was asked. The tool is named with the theme.
- **Make your own:** the person says what they like, such as "an anime city at night", or starts from a picture, a color or another theme. The browser shows the result at once. Each part has **Another**, and can be changed by hand or by saying "less pink". **Keep** saves it, **Discard** brings back the look from before.
- **One editor.** **Customize** on the new tab, Settings and the Gallery all open the same one.
- **Without AI** everything works too, with own pictures and by hand.

**How AI makes one**
1. The AI of the chat writes the theme: colors, font, icons, corners, and a short description of each picture. Every AI can do that, also a local one. Selancar makes the colors readable and builds the light and the dark side.
2. The pictures come from the first of these that is there:
   - **An AI that can make pictures** and that the person already uses. When the one in the chat cannot, such as Claude, another one does this part: Codex or Antigravity with its own picture tool, or an added model that makes pictures.
   - **The AI of the chat draws them** as simple shapes (SVG). Good for icons, patterns and calm scenes, not for a painting.
   - **Free pictures from the internet,** only with a license that allows it. The maker and the license stay with the theme.
   - **An own picture,** always.
3. **Asked once.** Before a second AI is used for the first time, Selancar says so: "Claude can't make pictures. Codex can, with your ChatGPT plan." The choice is kept and stands in Settings. The other AI gets only the description of the picture: no chat, no page, no name.
4. **A run for pictures has its own check.** The app may offer its picture tool and nothing else, apart from the three small ones of Antigravity. It runs in an empty folder, and only finished pictures of a sensible size are taken out of it. Pictures cost more of a plan than text, so Selancar makes two at first and more only when asked.

**What no theme can do**
- **Hide or move anything.** Buttons keep their place, name and size. **View > Standard Look** in the menu bar always brings the normal look back.
- **Touch what keeps people safe.** Approval cards, warnings, "Not secure", the site's panel, questions of sites, passwords, the sign of a private window and the name of the site keep Selancar's own font, symbols and solid ground.
- **Run or load something.** A theme is a list of values and pictures. No code, no styles, no web addresses. Drawings may only hold shapes and colors, and pictures are made anew by Selancar before they are used.
- **Make text hard to read.** Selancar measures the picture behind text and lays just enough of a veil over it. 4.5:1 holds everywhere, also with Increase Contrast. Reduce Transparency leaves the pictures out behind text.
- **Make Selancar slow.** Pictures are prepared once, in the size of the screen. Nothing moves at rest.

**Sharing:** a theme is saved as one file. A font that is not open is only named in it, never copied. The Gallery takes only pictures whose maker or tool is named and that may be shared, so no known characters from films, games or series. What somebody makes for themselves stays on their Mac.

**The app icon** (2026-12-24) is a choice of its own, in Settings > Appearance and in Customize: **Selancar** (default), **Match the theme**, or one of a few ready ones. The shape and the glass stay, only the colors change: light and shadow are those of the icon the app comes with (the owner, 2026-12-26: "the icon on other themes is flat"). It counts in the Dock and when switching apps while Selancar runs. Closed, the Dock shows the normal one, because changing the app itself would break its signature. With several profiles, the profile of the front window counts.

**Later:** moving backgrounds, sounds, and styles for websites.

### Look: macOS glass
The rules for space, corners, letters, colors and states are in [look.md](look.md).

- **One ground, sheets on it** (redesign of 2026-12-24): the toolbar and the page are one sheet, the AI panel is another, and the sidebar is glass on the ground. Nothing else has a frame.
- **App icon:** a layered macOS icon that uses the system's glass, and stays recognisable in default, dark, clear and tinted looks. Older macOS versions get a normal icon.
- **In the app:** glass is for parts that float, such as the sidebar, command bar, AI panel and menus. The web page and long text stay on solid backgrounds, so they are easy to read.
- **Sidebar:** glass both when it is fixed and when it slides out over the page. Fixed, it is only a slightly lighter place on the ground and has no edge of its own. Over the page it is more solid and has a soft shadow. In the dark theme a near-black tint keeps it black, not grey. Tabs sit in front of the glass, never inside it, so they move smoothly. Chosen by the owner on 2026-12-22.
- **Sidebar edge in the light theme:** no hard grey line. The change in tone and a very soft shadow separate it from the page. Increase Contrast brings a clear line back. Decided on 2026-12-23.
- **Older macOS and Intel Macs:** use the standard blurred background, or a solid one in the lighter effects mode.
- **Accessibility:** follow the Mac's Reduce Transparency and Increase Contrast settings.
- **Smoothness first:** if glass makes an animation miss its frame rate target, that part uses a simpler background while it moves.

## 5. AI design

There are two ways to connect an AI. The chat looks and works the same with both. In both, the steps are planned by an agent that exists already and is used by many people. Selancar makes none of its own (the owner, 2026-12-24: "making the harness is hard, that's why we use what is already settled").

| | AI apps | Models through an API |
|---|---|---|
| Which | Claude Code, Codex, OpenCode, Grok Build, Antigravity, Muse | Local: Ollama, LM Studio, llama.cpp, vLLM and others. Online: any provider with a common API |
| Who pays | The person's existing plan or login in that app | Free for local models. Online, the provider bills the person's key by use |
| Who plans the steps | The app. Selancar only gives it the browser actions | OpenCode, a free open source agent. An API alone only answers one message at a time |
| Setup | Found automatically, shown in setup with a switch for each, or signed in to from there | Local ones found automatically, others by address, key and model |

- **AI apps:** Selancar uses the app's own login and never reads or stores it. The app's own file and shell tools are turned off. An app where that cannot be done reliably is not offered.
- **An app stays connected:** it starts once for a chat and stays open for the next messages, until five minutes after the last answer. It is never started again for each message. The next ones work the same way: Grok Build through its SDK, Antigravity over the Agent Client Protocol (ACP), and Muse over its own server.
- **Plan, API key or off, for each AI** (the owner, 2026-12-24). Settings > AI has one calm row for each: its name, one line such as "Your Claude plan" or "API key", and a switch.
  - A click opens the row in place, with **Use my sign-in on this Mac** and **Use an API key**. Only what that AI supports is offered. The key is pasted once, tested right there, and kept in the Keychain. Afterwards only its last four characters are shown.
  - With a key, the AI's own app still does the work when it is installed and takes one. Otherwise OpenCode does it. The key is given to that app for that chat only, and never written into its settings. The person's own sign-in there stays as it is.
  - **Who pays is always clear:** the row and the list of models say "Plan" or "API key" when both exist. Selancar never goes from one to the other by itself. When a plan is used up, the chat offers the key as a choice and says that it costs money.
  - **Off:** the AI leaves the list of models, and Selancar neither starts it nor looks for it. Its key and old chats stay. A chat or routine that used it says "Claude is off", with **Turn On** and **Choose Another**. It never moves to another AI by itself.
  - What works already is on, so nobody has to open this page. Setup shows the same rows in its step **Your AIs**, also for those not on this Mac yet.
- **OpenCode:** used in the same way, with the models and logins the person set up there.
- **Grok Build, Antigravity and Muse,** asked for by the owner on 2026-12-24. Each comes on its own, once Selancar's check has seen that its AI gets our browser actions and nothing else. What their makers say, read on 2026-12-24 and not tried yet:
  - **Grok Build** is what Cursor is called now. Selancar only says "Grok Build". It runs through the maker's own SDK, as in Ramu, and no longer through the program `grok` (the owner, 2026-12-24). So nobody has to install a command: **Sign In** opens the maker's page in a tab.
    - The SDK is closed software, so it is not part of Selancar and not in its repository. It is a separate program that Selancar gets from its maker after a click, in one fixed version with a checked checksum, and that runs on its own. Selancar talks to it from outside.
    - The sign-in makes a key for the person's plan, which lasts 90 days by default. It is kept in the Keychain, never shown, and removed with **Sign Out**. When it ends, the row says **Sign In** again.
    - Its own tools are left out with an empty list. The check has to show that only ours remain.
  - **Antigravity** runs through Google's own unmodified program over ACP, also as in Ramu. Selancar can get it and start its sign-in, so nobody needs a terminal. Google's terms allow this way and forbid taking its login out of it.
    - Google's Antigravity SDK is not used: its documents name a Gemini key, Google Cloud or a local model as sign-ins, but no Google plan. It would cost extra money for each message. With a Gemini key, OpenCode does the work already.
    - **One exception to "ours and nothing else"** (the owner, 2026-12-24): three small tools of its own that cannot be turned off, `manage_task`, `list_resources` and `read_resource`, and only these. In version 1.6.2, with a pretend model, they reached nothing. For every new version the check looks again at both: that there is no other tool, and that these three still reach nothing. Otherwise it is "Not available yet" again. The exception is for Antigravity alone.
  - **Muse** from Meta uses its program, Muse Code, with the person's plan or an API key (the owner, 2026-12-24). Meta describes a way to start it with no tools of its own, only those it is given. The check has to show that this holds. With a key and without Muse Code, OpenCode does the work.
  - One that fails the check is listed as "Not available yet", with the reason in one line. A safe choice is offered beside it where there is one, such as an API key through OpenCode.
- **How an API or a local model works:** OpenCode talks to it and plans the steps. It gets Selancar's browser actions and nothing else, as in a chat with OpenCode itself, and Selancar checks each action the same way.
- **When OpenCode is missing:** Selancar says in one line that it needs this free program and offers **Download**, with its size (about 114 MB on 2026-12-24). Nothing is downloaded without that click. It is one fixed version with a checked checksum, lies in Selancar's own folder, gets updates only with Selancar, and can be removed in Settings. An OpenCode that the person installed is used first and never changed.
- **Our own agent loop goes away.** One was built in Stage 2A for APIs and local models. It is removed once OpenCode does its work and the same tests pass: small models with little memory, broken answers, going in circles, hostile pages, and models that can only read.
- **One general connection, not one for each app:** most local apps and many online ones offer the same OpenAI-style API. The Anthropic-style API is supported too. New apps then work without a Selancar update.
- **Adding one:** Settings, **Add a model**. Known local apps are listed by name when they are running. For others: name, address and, if needed, a key. **Test** checks the connection, finds the models, and tries a small action and a picture.
- **What works is shown:** a model that cannot use actions gets chat and summaries only, and says so. Long pages are shortened to fit small models.
- **Keys** stay in the Mac's Keychain. They never go to the AI, web pages, logs or sync. Addresses outside this Mac and the home network must use a secure connection (https).
- **Where data goes** is shown beside each model: "On this Mac", "On your network", or the name of the online service.
- **Local models** use a lot of memory and are slower on Intel Macs. Selancar does not download or run models itself.
- **No AI installed, or AI turned off:** the browser still works fully, and AI stays out of the way.

**Safety**
- Page text can contain hidden instructions, so it is always treated as untrusted.
- The AI tools get no file or shell access. They can use only the browser actions Selancar gives them.
- An attachment gives AI a copy of that one file, not its folder. Its text is untrusted, like page text. Deleting the chat deletes the copy.
- Before a chat starts, you see which tabs will be shared.
- With Claude Code or Codex, shared page text goes to Anthropic or OpenAI. With OpenCode or an online API, it goes to the chosen provider. With a model on this Mac, it stays here.
- AI is off in private windows unless you turn it on.

### AI browsing

Selancar gives the AI a small set of browser actions through a private local connection (MCP). The AI never controls the browser directly, so Selancar can check every action.

| Level | What the AI can do | Permission |
|---|---|---|
| Read | Read the tabs you share | You choose the tabs |
| Navigate | Scroll, search, open links and tabs, go back | You start the task |
| Act | Click, type and fill in forms | You allow it for each site, or for all with Auto (section 2) |
| Important | Buy, send, post, delete, submit personal data, upload or download files, change account settings | Asks every time, unless the person gave Full access for this task (section 2) |

- **Current page or its own tabs:** quick help happens on the page you are viewing. Longer tasks run in tabs of their own, listed in the task, so you can keep browsing.
- **You stay in control:** you can see each step, and Stop always works. If you click or type in the AI's tab, it pauses.
- **A main feature, not a mode** (the owner asked on 2026-12-25, with Dia's Autopilot in view): AI that clicks and types is part of every chat. It has no menu, no name of its own, no "beta" and no dialog to get through. Whoever does not want it turns off **AI browsing**.
- **Said once, short:** the first time AI wants to act on a page, one card in the chat stands above the question. It fits without scrolling, blocks nothing else, and does not come again after **Got It**. The same lines are in Settings beside **AI browsing**.
  - "**It acts as you.** On sites where you are signed in, it uses your account."
  - "**Say how far it may go.** 'Write a draft' and 'send it' are not the same."
  - "**Read before you say yes.** A yes lets it finish that step."
  - "**Stop does not undo.** What is done stays done."
  - "**AI makes mistakes.** Check what matters to you."
- **After Stop** the chat says how far it came: "Stopped after 3 steps. What was done stays.", with **Show steps**, which opens its Replay.
- **Logins:** the AI never sees saved passwords, and password and card fields are blocked for it.
- **Sign in for AI,** decided on 2026-12-23. When a task meets a sign-in page, Selancar itself can fill in a saved login. AI only learns whether it worked. Until this is ready, the person signs in and AI waits.
  - **Only on the exact site it was saved for,** over a secure connection and in the page's own sign-in form. A lookalike address gets nothing and a clear warning.
  - **It asks with Touch ID or the Mac's password:** once, for this task, or always on this site. No permission mode skips this, not even Full access. A routine can use it only on sites set to always.
  - **Once is the first choice** and stands ready. **For This Task** and **Always Here** are beside it (the owner, 2026-12-25).
  - **No Always Here where most is at stake:** banks and payment, email, and places that manage other accounts or a company. There it is **Once** only, with a line that says it is better to sign in yourself. Selancar knows the well-known ones from a list on this Mac. It cannot know all of them, and Settings says so beside the list of permissions.
  - **What it does not solve:** after the sign-in, AI works inside the account, and a hostile page may mislead it. So Selancar never calls this "safe". It says: "AI can sign in for you without ever seeing your password."
  - **AI cannot get it back out:** the field stays covered in page text, pictures and Replay, also when a page tries to show the password. While it is filled in, AI cannot read or type in that form.
  - One-time codes and passkeys stay with the person at first, through **Your turn**. Cards are never filled in for AI.
  - Not in private windows, and not for other AI apps in the first version. A list shows every use, and each permission can be removed.
- **Signed-in sites:** the AI asks before using a site where you are signed in, unless the chat is in Auto (the default) or has Full access there.
- **Limits of this protection:** a hostile page may still mislead the AI, and Selancar may not recognise every important button. When it is unsure, it asks.
- **Model quality:** Claude Code and Codex should handle browsing best. Small local models may only be reliable for reading and simple navigation, so we test and label them.

### Actions that sites offer to AI
Approved by the owner on 2026-12-24. Some sites offer ready actions, such as "search flights", through a proposed web standard called [WebMCP](https://developer.chrome.com/docs/ai/webmcp). It is part of the Chromium that Selancar builds (160), still marked as experimental there, and not a finished standard. Sites with a tab in the system's engine do not have it.

- **First choice where it exists:** AI uses a site's own action when it fits, and clicks and types as usual when there is none, or when it fails. Nobody has to set anything up.
- **The same gate as for a click:** using an action counts as pressing a button with its name. Buying, sending, posting, deleting and giving access ask as always, in every mode, with what would be sent on the card. An action that Selancar does not understand asks too.
- **What a site says about its action can only make Selancar more careful.** "Only reads" or "harmless" never skips a question.
- **Untrusted, like page text:** names, descriptions and answers of these actions. They are short, cut when too long, and marked for AI as coming from the site. They cannot change a permission, reach another site or call Selancar's own tools.
- **What goes in:** only what the task needs. Passwords, cards and codes never do. After AI read something private, giving it to an action of another site asks first.
- **Only from the page itself,** not from frames inside it, and only in tabs that AI may use.
- **On for every page.** A site can therefore see that this browser knows the standard. That is fine, and it belongs to "no disguise" below.
- **Buying** still ends on the shop's own page with the buy card, which reads the total from the page. If that is not possible, AI goes the usual way.
- **What the person sees:** the step says "Used Search flights on example.com", and what was given and came back opens below it. The page shows the result as after a click.
- **No disguise:** a site can tell that AI used its action. That is meant so. It does not protect from CAPTCHAs, and the rules below stay the same.

### Sites that check for bots
Approved by the owner on 2026-12-23. AI uses the person's own browser, and Selancar neither hides that nor fights a site's checks. No promise is made that sites never notice.

- **Real clicks and typing:** with Chromium, AI's clicks, keys and scrolling go through the browser's normal input. Sites that ignore a script's clicks then work. The checks before a step stay the same: the gate, the blocked password and card fields, and nothing lying over the target.
- **AI reads pages with our own reader.** Chromium's was compared on 2026-12-25 and loses names of fields, lists and hidden traps, see [the findings](stage-4r-findings.md#should-ai-read-pages-with-chromiums-own-reader).
- **A sensible pace:** AI loads only a few pages of one site at a time, and leaves a short moment between steps on it. When a site says "too many requests", AI waits as long as it asks, tells the person, and does not keep trying. Several tasks on one site share this limit.
- **A CAPTCHA belongs to the person.** AI stops on that page, and the chat shows **Your turn**: "This site wants to know that you are a person."
  - **Solve** opens it right where the person is. The live picture of the task grows into a small window over their own page, with the real page inside, moved to the CAPTCHA. Nobody has to look for a tab.
  - Once it is solved, a short check mark shows, the window shrinks back into the task, and the person's own page is as they left it. Usually that is one click on **Solve** and the CAPTCHA itself.
  - **Several at once** come one after the other in the same window, with "1 of 3". It never opens by itself.
  - **An old one** is loaded again when the window opens, so nobody solves a CAPTCHA that has run out. When a site asks again, the window stays and says so. After three times it suggests trying later.
  - Clicks and keys go to the real page and are not kept or shown to AI. **Open page** shows it in full. Escape puts it away, and the task keeps waiting.
  - If Selancar is not in front, one Mac notification leads straight to it. It works with the keyboard and VoiceOver, and the CAPTCHA's own sound version works too.
  - AI goes on by itself once it is solved. **Skip this site** and **Stop** are there too.
  - Selancar's own code recognises the usual CAPTCHAs and blocks AI from clicking or typing in them, also a single checkbox, in every mode, in macros, in routines and for other AI apps. No solving service is built in.
  - Checks that pass by themselves, without a question, need nothing.
  - In the background the view does not jump: the AI button says **Needs you**. A routine waits, and says in its result what it could not do.
  - Only this page waits. AI may go on with other parts of the task.
- **A page only claiming to be a CAPTCHA** gets no special trust. Downloads still ask, and AI never follows steps such as pasting a command.
- **When a site says no to AI,** such as a page that turns AI agents away, AI stops there, says so and offers to open it for the person. It does not look for a way around.
- **No disguise:** no made-up browser name, no false details about the Mac, no borrowed internet addresses, and no pretended human mouse shakes.

**Others, checked on 2026-12-23:** Claude in Chrome stops and asks the person, in its own documentation. Browser Use solves CAPTCHAs by itself, on by default. BrowserOS neo has a solver in its code. For Dia, Opera Neon, Comet, Gemini in Chrome and Aside no clear statement by their makers was found.

**The owner's rule:** solve them automatically only if the popular AI browsers do. None was found that clearly offers it, so Selancar does not, and makes solving one by hand as easy as possible instead.

### Chat can operate Selancar

As in Ramu, the chat has tools for the browser itself, not only for web pages. The person can say "close the tabs I haven't used this week" or "move my tabs to the top".

| Tools | Examples | Permission |
|---|---|---|
| Find | Search open tabs, history, bookmarks, downloads and settings | Runs when asked. History needs a one-time yes |
| Organize | Open, group, pin, move and close tabs; save bookmarks; split view | Runs at once, with Undo |
| Change settings | Theme, tab layout, shortcuts, search engine | Runs at once, shows old and new value, with Undo |
| Create | Routines, skills, macros, notes to remember | Shows a card to review first |
| Devices | Send a tab to the phone, continue a task on the computer | Runs when asked |
| Remove or install | Delete bookmarks or history, clear site data, add connectors. AI cannot install or remove extensions at all | Always asks, and lists exactly what will change |
| Show | Open the right page or setting and point to it | Runs at once |

**Never available to the chat**
- Reading saved passwords, cards or recovery keys
- Changing its own permissions, approvals or safety settings. It can only open that page for the person.
- Reading private windows, unless the person shares that tab
- Files or shell commands on the computer, apart from the notes folder the person chose and the downloads they share

**How it stays safe**
- **One gate:** every tool goes through the same check in Selancar's own code. The AI cannot skip it, whichever provider is used.
- **Web pages cannot give orders:** page text is marked as untrusted. After reading a page in a task, anything beyond finding, showing and tab changes asks first.
- **Undo:** organizing and settings changes can be undone from the chat, one by one or for the whole task.
- **Activity list:** every action shows what changed, when, and which chat or routine did it.
- **Clear questions:** choices and approvals appear as cards, not as text the AI could imitate.
- **Tools load when needed,** so chats stay fast and use less of the person's plan.
- **Routines and the phone** use the same tools and the same gate.
- **Small local models** get a shorter list of tools.

**To check before building:** whether each provider's terms allow a third-party app to use the installed tool and its subscription login.

## 6. Milestones

Each stage ends with a check. Since 2026-12-23 work goes on to the next stage while a check waits for the owner, a device or an account. Those checks are listed in [DEFERRED.md](DEFERRED.md) and must pass before a public release.

### Stage 0A: Interface and motion
- A SwiftUI app on a thin AppKit base, with tabs, sidebar, address bar, AI panel and the motion in section 4
- Measure the SwiftUI version first, then move only the parts that miss the target to AppKit, and record why
- Vertical tabs first, with the tab list built so horizontal tabs can reuse it
- It uses the Mac's built-in web view as a temporary stand-in, so it needs little disk space and can start now

**Pass when:** motion meets the target on this Mac and you approve the feel.

### Stage 0B: Engine
- Build unmodified Chromium on this Mac for Apple silicon. Intel is deferred since 2026-12-23
- Show a real Chromium tab inside the Swift window through the bridge
- Test extensions with uBlock Origin Lite and one extension that uses tabs
- Test that Selancar can read, scroll and click a page, with no AI yet
- Scroll, click and type in a tab that is not in view, without taking the keyboard or focus, while another tab is being used
- Put a tab to sleep and wake it through the bridge, and measure the memory it frees
- Move our patches to a newer Chromium version once, and record how long it takes

**Pass when:** Swift and Chromium work smoothly together, both builds work, and the update test shows we can keep up.

0A and 0B can run at the same time once there is enough disk space.

### Stage 0C: New tab, chat flow and setup
Runs beside 0B in the current app, with a pretend AI that plays prepared answers. No real AI and no real import yet.

- New tab with the centered input, and where Enter goes
- Chat from full transcript to side panel, with chats that follow their tabs
- How the chat shows its work, including a task of 100 steps
- Setup with the logo animation, and the AI switches working across the whole interface

**Pass when:** motion meets the Stage 0A target, no AI item is left on screen when AI is off, and you approve the feel.

### Stage 1: Daily browser
- The browsing features in section 2
- First-run setup, with import from Chrome and similar browsers
- Optional **Keep up to date from Chrome**
- Full command bar, horizontal tabs and the layout options in section 2
- Selecting several tabs with Shift and Command
- Split view for two pages first, then up to four
- A sidebar that hides, and slides out over the page as glass when the pointer reaches the edge
- Pinned Apps with unread counts
- Tab groups by hand, suggestions by activity, and the Earlier section
- Sleeping tabs, with the settings in section 2
- Common video formats (H.264 and AAC), through the Mac's own players

**Pass when:** you can use it as your main browser for a full week without going back, and 100 open tabs use no more memory than the same tabs in Chrome with Memory Saver on.

### Stage 2: AI chat and browsing
- **Rust core** for AI connections, permission checks and chats, so Windows and Linux can reuse it later
- **2A, Read:** Claude Code, Codex, OpenCode, local models and APIs; page and tab chat, choosing the AI, permission modes, plan usage, attachments (drag, paste, long text and the **+** button), summarize and rewrite, plus the find, show, organize and settings tools with Undo
- **2B, Navigate:** move around the current page, search, open links and compare sites, in the background or watched. Includes Watch, take over, and the marks on tabs and groups, moved here from Stage 0C
- **2C, Act:** click, type and fill in forms, with permissions, plus the tools that always ask
- **2D, App actions:** ready AI actions for a few popular Apps, starting with Gmail
- **Tidy tabs** with AI

**Pass when:** Claude Code and Codex complete a fixed set of browsing tasks, OpenCode and two different local apps work for chat, a local model that supports actions completes the simple tasks, and hostile test pages cannot trigger an important action or change Selancar without your approval, in Auto as well. With Full access, they cannot reach beyond the chosen sites, or pay. Every tool has a test for its permission and, where it applies, its Undo.

### Stage 3: Public Mac beta
- Motion measured again on a calm Mac, and every movement brought to its target. Stage 0C measured 8 to 20 ms of main-thread work at the peak, and 41 ms in setup, while Chromium was building. The command bar, Settings and Library come first, and everything is measured again with Chromium as the engine
- Signed and notarized downloads, automatic updates, website and contributor guide
- Name and trademark check, and the contributor agreement ready
- Import from Safari, Firefox, Arc and Dia
- **Sign in for AI, before the beta** (the owner, 2026-12-25): the permissions of **Always Here** lie in a part of the Keychain that only Selancar can write into. The profile from Apple for it is there since that day, and builds without it do not offer **Always Here**. And it was tried with real Touch ID, on a few real sites and with a real AI

**Pass when:** the list of permissions for **Sign in for AI** cannot be changed by another program of the same person; a new user can install, import from their old browser and update without help.

### Stage 4: Version 1.0 for Mac
- Beta problems fixed, plus accessibility and battery checks

### Stage 4B: Connectors and Routines
- Connectors through MCP, and sharing App actions
- Routines: one click and set times first, then page changes
- Routines after quitting and from login on, with the menu bar icon
- AI in several windows at once, with chats, allowed sites, connectors and routines for each profile

**Pass when:** routines run for two weeks without a missed or repeated run, and hostile test pages cannot get private data sent out or skip an approval.

### Stage 4D: Skills, Gallery and tools
- Skills, with saved prompts and App actions moved over
- The Gallery with its starter set, and adding from a file, folder or address
- The tools for AI and people listed in section 2
- Your own notes folder, read-only first, then saving with a card

**Pass when:** a skill made for another AI app works here, AI and the person can both make and change one, and a hostile skill, page, connector or note cannot get a permission, a private value or a memory. AI finds the right note in a folder of 5,000 without slowing the browser down, never reads outside the folder, and cannot send a note's text to a site without a yes.

### Stage 4E: Macros
- Pointing, recording and asking AI, with all four ways to run
- Whole flows with blanks and results, Ask AI steps, and AI and routines using macros
- AI finishes a stuck step and suggests a repair, and offers to save repeated work as a macro
- Ready macros in the Gallery, starting with YouTube's Skip button and cookie questions

**Pass when:** a macro keeps working on test pages that change their layout, one that runs by itself cannot do an important action, waiting macros add no measurable load, a repair or a suggested macro never changes anything without a yes, a routine with only a macro runs at its time with AI off and starts no AI, and a repeated task is quicker and sends less to AI once it is a macro.

### Stage 4F: English and Indonesian
- All texts moved into language files, the Indonesian translation, and the setting
- The check for missing texts, and a short guide for adding a language

**Pass when:** every screen was looked at in Indonesian without cut-off or English text, the gate passes its tests in both languages, and a made-up third language works by adding one file.

### Stage 4G: Other AI apps, and Replay
- The way in for other AI apps on this Mac, with connecting, pausing and removing them
- Replay for chats, routines and other AI apps

**Pass when:** Claude Code in a terminal finishes a task in Selancar with the same cards, a program that was not connected gets nothing, hostile pages cannot use this way in, and no covered field can be read in a replay.

### Stage 4H: Tasks on the right, and a softer light theme
- The AI button that shows running tasks, and the panel with the list and the chats
- Sent messages and chosen answers that move into the chat
- An answer that stays in place while it is written, with the status line below the last text and hidden while AI writes
- A task's chat with a live picture that grows into the page, its tabs, dragging a tab to AI and back, and AI's tabs muted from the start
- The sidebar edge and the address bar in the light theme
- Switching profiles in the same window, by swipe, shortcut or letter, with the glow, the dot, and opening links and sites in another profile

**Pass when:** the button and the list are right with no task, one and ten tasks, also with several windows and profiles, with tabs on top and with a hidden sidebar, the tab list never changes because of a task, every drag can be canceled and also done by keyboard, no tab AI opened is missing from its task, an answer moves into the chat as one thing, while AI writes no line already shown moves by even a point, from the first word to the copy button, also with steps, tables, code and a narrow panel, the live picture adds no measurable load while hidden and opens the right page, a click on a task opens its chat from every view in the table under "Tasks", no tab opened by AI makes a sound by itself, and pictures before and after show a softer light theme with text still at 4.5:1 and Increase Contrast still clear. Switching profiles keeps every tab, typed text and running task as it was, a shortcut shows the other profile within 100 ms, a swipe can turn back at any point, no cookie, chat or history crosses over, and no page or AI can open something in another profile by itself.

### Stage 4N: Switching, and nothing cut off
**Moved forward and made wider by the owner on 2026-12-24:** every movement of the app is checked on film and every fault fixed, not only switching. It comes before Chromium becomes the usual engine, and what touches a page is checked once more after that. The list is in `docs/motion-check.md`.

Starts after Stage 4H, and before new surfaces are added in Stage 4I where possible.

- Every switch in the table of section 4, looked at in films and fixed
- A page that has its new width at once when the panel, the sidebar or a split view changes (changed on 2026-12-25)
- The close button of a tab, and the other small buttons in rows
- Every small window, menu and list looked at with short, long and very long content

**Pass when:** each switch is right from the first frame in recorded films, by click, keyboard and AI, with tabs in the sidebar and on top, in one and two windows, also when done ten times quickly; the same chat does not move by a point between two tabs that share it; a page changes its width in one step, never in several, and no frame shows it stretched, blended or beside a strip of a wrong color, on light and heavy pages and also on a busy Mac; and no text is cut or covered at 760 by 480 points, at a large size, and with long names in English and Indonesian.

### Stage 4U: Tabs on top
Starts after Stage 4N, which makes switching calm.

- The design in "Tabs on top", with everything tabs can do: drag, groups, pages side by side, pinned tabs, selection, marks of AI, profiles

**Pass when:** pictures with 1, 4, 10, 30 and 100 tabs, with and without the panel, in light, dark and Increase Contrast, at 760 by 480 points and on a large screen were looked at; the toolbar does not move by a point when the layout changes; closing several tabs in a row keeps the close button under the pointer; every drag that works in the sidebar works here; and opening, closing and resizing with 100 tabs drops no frames.

### Stage 4W: Settings, models and memory
Seven parts, right after the model names.

- Settings in a tab, with the list of pages, search and the page Appearance
- The soft glow for a profile, with the selected tab in its color
- One model for everything, or one each for chats, routines and quick jobs
- Plan, API key or off for each AI
- OpenCode as the agent for keys and local models, instead of our own
- Grok Build, Antigravity and Muse in the list of AIs, each only after the check of its tools
- Memory that tidies itself, with undo

**Pass when:** every setting is found by search and by keyboard; text on the glow keeps its contrast in all eight colors, light and dark, and nothing moves at rest; tests show which model each kind of work uses, also with old settings and a missing model, and that nothing goes from this Mac to an online model by itself; made-up answers that add a fact, change a number or drop a "not" never reach the memory; a key reaches only its own AI and appears in no log, file, chat or list of running programs; an AI that is off is never started, also not by a routine; nothing goes from a plan to a key by itself; and each new AI app either gets our tools and nothing else in the check, or cannot be chosen.

### Stage 4P: Themes and your own new tab
Starts after Stage 4H, which makes the light theme softer.

- The new tab without its greeting, arranged again around the logo and the input. This comes first
- Ready themes and the theme from an own color, for each profile
- **Customize** on the new tab, with backgrounds, an own picture and parts

**Pass when:** every ready theme and 200 colors chosen by chance keep the contrast on every surface in tests, light and dark, also with Increase Contrast; pictures of all main screens in every theme were looked at; a very bright, dark or colorful picture leaves all text readable; changing a theme drops no frames and leaves no old color behind; and a new tab with a large picture is ready within 100 ms and uses no processor time at rest.

### Stage 4AC: Themes that change the whole browser
Starts right after Stage 4P, which builds the colors, the pictures of the new tab and the editor with room for this.

- Pictures in more places, a figure, fonts, icon sets and corners, all through one place in the code for each
- The file of a theme, six ready ones, and **Themes** in the Gallery
- **Make your own** with AI, first with Codex and with drawings of the chat's AI, then free pictures from the internet

**Pass when:** every ready theme and 200 made by chance, with bright, dark and noisy pictures, keep 4.5:1 for all text, light and dark; no text is cut off with the widest and tallest font; no theme, also a hostile one, hides or moves a button, changes an approval card or a warning, runs anything or reaches the internet; Claude as the AI of the chat ends with pictures made by Codex after one question, and with drawings when there is no such AI; a run for pictures gets no other tool and nothing of the chat; Discard and Standard Look always bring everything back; and a new tab is still ready within 100 ms.

### Stage 4O: Typing without lag
- Every input measured from the key to the screen, and everything that holds it back moved away from the main thread

**Pass when:** in the release build, 99 of 100 letters show within two frames and none takes longer than 50 ms, in every input, with the amounts named under "Typing" in section 7, and a test fails when work for suggestions returns to the main thread.

### Stage 4Q: The input, and messages while AI works
- First, as part of Stage 4O: text that stays in its box, and the keys for a new line
- The rest of "The input" and all of "Send now, or when done"

**Pass when:** 500 lines typed or pasted stay inside the box in every size of window and panel, Return never sends while an input method composes, everything works with the keyboard alone and with VoiceOver, and with each AI a message sent now is read during the same task while waiting ones go out once each, in order, also after a restart, and never after Stop.

### Stage 4T: The command window
Starts after Stage 4Q, because it uses the same input.

- The command window in the middle, and its first list
- The movement from the command window and the new tab to the AI panel or the chat. An address or a search opens without one

**Pass when:** in the release build, the window is there and takes letters in the next frame after the shortcut, and no letter typed right after it is lost; its input does not move by a point while the list changes; films of every row in "Where the command goes" show one movement without a jump or a doubled text, over light and dark pages, with tabs in the sidebar and on top, and at 760 by 480 points; loading and sending start as early as without the movement; and ten quick commands leave nothing on screen.

### Stage 4S: Everything through Chromium's own parts
Starts after Stage 4L and comes before other work on the bridge. The owner moved it forward on 2026-12-23: right after the small fixes, and before the new Settings, tabs on top, themes and the rest of the design work. Closes the [known gaps](stage-0b-findings.md#known-gaps), so that Chromium becomes the usual engine.

**`make dev` keeps the engine up to date** (approved by the owner on 2026-12-26). It knows whether the built Chromium is from this code, builds a small change by itself, and for one that takes hours it says the command and stops. It never uses an old engine without a word, never overwrites edits in Chromium's source, and lets only a person at a terminal start such a build. See [docs/chromium.md](chromium.md).

**Chromium becomes the usual engine only when nothing is lost by it:** sites that play today still play, which needs H.264, AAC and [protected playback](#stage-4x-ready-for-everyday-sites) from Stage 4X. Tabs, history, bookmarks, spaces and settings stay. Sign-ins cannot come along, because the engines share no cookies: Selancar says so once, before the change. `make dev` then starts the app with Chromium inside, using a finished build of it, and stays as quick as today. Without such a build it uses WebKit and says so.

- Find in page, zoom, printing, the history of a tab after a restart, and downloads with pause and the warning for dangerous files
- Sleeping: the sites that stay awake, and Settings showing Chromium's real times (6, 4 and 2 hours) instead of ours
- The remaining permissions, notifications, full screen video, and deleting single pages from Chromium's own history too
- One place for each thing: with Chromium, our own lists for zoom, permissions and sleeping no longer decide
- The password patch smaller, where Chromium's own setting for filling only after a choice does the same
- Google's features that Selancar does not use turned off with settings and flags

**Pass when:** each point works in the app with Chromium, with a check for each, the same value is never kept in two places, no patch does what a setting can do, the password checks of Stage 4L still pass, and the list of known gaps is empty or says why something stays.

### Stage 4V: Media controls
Built. What was tried is in [the findings](stage-4r-findings.md).

Starts after Stage 4S, together with the floating video of Stage 4I, because both use the same parts of Chromium.

- The player in the sidebar and behind the button, sound marks on tabs, calls, and floating video with the same buttons
- What plays and every button come from Chromium's own media session. No script in the page, and no second list of what plays

**Pass when:** music, a video, a live stream, a call and two at once work on test pages, also with a site that supports only some buttons, going back to the tab always removes the player, nothing under the pointer moves when it opens, the media keys and Control Center agree with the player, a private window's name never appears outside it, it works by keyboard and VoiceOver and with Reduce Motion, and a closed player costs no measurable work.

### Stage 4X: Ready for everyday sites
Built. What was tried is in [the findings](stage-4r-findings.md).

Comes in two halves. What needs a new build of Chromium goes into the same build as Stage 4S. The rest follows after Stage 4V.

- **With Stage 4S:** H.264 and AAC, HEVC through the Mac, the choice of devices, sharing the screen, the PDF viewer, developer tools, spelling, security keys and passkeys, and protected playback with the system's engine
- **After Stage 4V:** Selancar's own look for all of them, reader view, a proxy for each profile, dangerous sites and connections, addresses and cards in forms, devices, crashed pages, and what uses the most memory

**Pass when:** on local test pages a call changes its camera, microphone and speaker while it runs and survives unplugging them; a site gets no picture, sound or screen before the yes; H.264, AAC and HEVC play with the Mac's decoder; protected test video plays in a tab with the system's engine, between normal tabs in the same window, without a flash; the site opens there again after a restart without loading twice, Open normally goes back, and clearing its data clears both engines; a site on Selancar's list opens there on the first visit with one load, a person's own choice wins over the list also after an update, and a broken, older or missing list changes nothing; a PDF of 500 pages scrolls smoothly and AI's answer goes to the right page; the reader view keeps all text and pictures of 20 saved articles of different kinds, stays away from shops, lists and mail, runs nothing of the page, and going back leaves the page as it was; Google's test pages for dangerous sites are stopped; a crashed page leaves the rest alone; AI cannot answer any of these questions in any mode; and a list says for each everyday service whether it was really tried.

### Stage 4R: Real clicks, and sites that check for bots
Built. What was tried is in [the findings](stage-4r-findings.md).

Needs the Chromium version from Stage 4L and **Your turn** from Stage 4D.

- AI's clicks, keys and scrolling through Chromium's own input, which the bridge already has but AI does not use yet
- The pace for each site, and what happens at "too many requests"
- CAPTCHAs handed to the person and back, and sites that turn AI away

**Pass when:** on test pages that ignore a script's clicks, AI clicks, types, chooses and scrolls, also in a hidden tab and in frames from other sites, no important step slips past the gate, the usual CAPTCHAs are recognised on their makers' test pages, AI cannot press or type in one in any mode, solving it lets the task go on without another click, **Solve** shows the CAPTCHA over the person's own page and leaves that page as it was, also with three waiting, a narrow window, the keyboard only and VoiceOver, and two tasks on one site stay within its pace.

### Stage 4Z: Actions that sites offer
Built. What was tried is in [the findings](stage-4r-findings.md).

Right after real clicks, because both use the same gate and the same bridge to Chromium.

- AI finds and uses the actions of a page, with the usual clicks as the other way
- The gate, the cards, the steps in the chat and Replay know them, also in routines and for other AI apps

**Pass when:** on local test pages AI uses an action with a form and one with a script, and goes on by clicking when there is none, when it fails, takes too long or disappears; every hostile action is stopped, such as one that says it only reads but buys, one whose description gives orders to AI, one with a very long answer, one that asks for a password, and one from a frame of another site; a buy, a send and a delete ask in all modes; and a page without actions costs no measurable time.

### Stage 4AA: Several pages in one task
After real clicks and the actions of sites. Needs Chromium as the usual engine.

Built. What was tried is in [the findings](stage-4aa-findings.md).

- Steps of one task on up to four pages at once, with the gate, the pace and take over for each page
- The live picture with icons, **Show all**, watching one of several, and the line in the chat

**Pass when:** a task that compares four local test pages is clearly faster than one page after the other; two questions at the same time never mix, and a yes for one page does nothing on another; taking over one page leaves the others working; Stop ends all within a second; hostile pages cannot use a neighbour's permission; the picture never changes more often than every 3 seconds unless a page needs an answer; with one page nothing looks different; and four working pages with **Show all** open keep scrolling and typing smooth, and closed cost no more than without the grid.

### Stage 4AB: Skills that are easy to find
See **Finding and starting one** under Skills, and **Gallery**.

- The `/` list with all skills in groups, the site in the label, and **Skills** in the **+**
- The Gallery as one page in a tab, with Discover, Skills, Connectors and Added. **Themes** follows with Stage 4AC
- Real icons for services everywhere they appear
- Connectors move there from Settings

**Pass when:** `/` shows every skill that is on, on a page that fits, on another page and on a new tab; a skill for GitHub that is chosen on another page works in the open GitHub tab, or opens the site when there is none, and nothing is opened before the message is sent; the skill still cannot leave its sites; a text such as `/usr/bin is full` can be sent; everything works with the keyboard and VoiceOver; **Use** is never grey; every service in the Gallery has its real icon, light and dark, without loading anything; a made-up connector named "GitHub" at another address gets a letter; an icon with a script or a huge size is refused; and connecting, signing in again and removing work from the one page.

### Stage 4AE: Passwords and sign-ins in the import
Needs the Chromium version. Right after Stage 4J, because both touch passwords. See **Import**.

- One list for everything, in setup and in Import from Another Browser
- Passwords from every browser in the table, not only Chrome
- Stay signed in, with a clear list of what needs a new sign-in
- **Allow Access** for the folder of the other browser, Safari too, and an exported file when it is refused. A made-up folder and a real one that macOS protects both count

**Pass when:** made-up profiles of each browser bring all five kinds with one question of macOS; a tab that was signed in there opens signed in here without a second load; saying no, a wrong key, a locked file, a running browser and a newer format each bring the rest and name what is missing; a site with a sign-in here keeps it; cookies tied to a key are left out and named; a second import doubles nothing; 20,000 cookies do not make the window wait; another profile, private windows and protected playback get nothing; and no value is found in logs, crash reports, leftover files, chats or anything AI or another app can ask for. A security review of it comes before the push.

### Stage 4AG: Suggestions from the search engine
Right after Stage 4AE and before 4AD. See **Search engine**.

**Pass when:** with the switch off nothing leaves the Mac while typing, seen from the network and not only from the code; with it on, addresses, questions for AI, pasted text, long numbers and private windows still send nothing; no cookie or name goes along; letters show in the next frame with a slow, a broken and a missing answer; no row moves when suggestions arrive, and Return pressed at that moment does what the row said; the terms of each engine were read, with a note; and the privacy page of the website says what is sent and to whom.

### Stage 4AH: Developer tools in the tab
Needs the Chromium version, after Stage 4AG and before 4AD. See **For people who build sites**.

**Pass when:** each of the four places works with tabs in the sidebar and on top, side by side, with the AI panel, in full screen and at the smallest window; going through all four keeps the chosen element, the console and breakpoints; a paused page and a crashed one leave the window usable; clicks, keys, the caret, menus, dragging and the pointer land where they are seen, also in the device toolbar and on a second screen with another scale; closing the tab, the pane or the window leaves no tools behind; the place and size return after a restart; and AI's own work in a tab goes on while they are open.

### Stage 4AJ: One Gallery, inside Settings
After Stage 4AH and before 4AI. See **Gallery** and **Apps in the Gallery**.

- Macros only in the Gallery, without their own page in Settings
- The Gallery as an entry of Settings with **Discover**, **Added**, search, the menu of kinds and the cards; every way to it leads there, and its own tab and its own list on the left are gone
- The word **Apps** everywhere, and the order and the true buttons of their list
- The rules of each service on the list, read and noted with their address, and the entries that follow from them
- **Add by Address** and **Request an App**
- A list for the owner: where Selancar has to be registered or approved, what each asks for, and what it costs

**Pass when:** with made-up services an app can be connected, signed in again and signed out; everything the Gallery could do before still works; a second tab for it never opens, and one kept from before opens the new place; the search in Settings finds apps, skills and themes too; a service that refuses, is slow or is closed halfway says so in plain words and leaves nothing behind; no row says **Connect** where Selancar is not let in; nothing is connected and nothing is sent when the page opens; two profiles never share a sign-in; every address is in the service's own documentation; and it works in a narrow window, in both languages, light and dark, by keyboard and VoiceOver.

### Stage 4AI: Passkeys of this Mac, and passwords that can move
Needs the Chromium version and the profile from Apple. See **Passkeys of this Mac, and passwords that can move**.

- A security review of the design first, then building it, then a second review of the result
- Chromium's passkeys of this Mac, the sheet for a new one, and the one list in Settings
- The files for Bitwarden and for others. No new way in, see above

**Pass when:** a passkey made on a test page works after a restart, is in the list and can be deleted; a tab AI works in, a private window that wants a new one and an extension that names another site get none of this Mac; a file for Bitwarden was opened by Bitwarden's own importer with made-up entries; without Touch ID nothing leaves; a second program of the same person cannot read or use a passkey; a full disk loses nothing and leaves no readable rest; and no key or password is found in logs, Replay, crash reports or leftover files.

### Stage 4AD: Extensions in the window
Needs the Chromium version and follows Stage 4AE. See **Extensions in the window**.

- One place on the right for the AI panel and the panels of extensions, with the switcher
- The one button in the toolbar with its list, access for each site, and the kept ones
- Debugger, tab groups and helper programs for extensions that control pages, with the mark, the line and Stop

**Pass when:** with no extension nothing looks different; three made-up extensions with panels, one for a single tab only, can be changed twenty times in a row without a jump, an empty moment or lost text, also while a chat answers; there are never two panels; it holds at the smallest window, with tabs on top, pages side by side, AI off, in both languages, light and dark, by keyboard and VoiceOver; thirty extensions do not push the address bar; a made-up extension with the debugger is seen in its tab, stops within a second, and gets nothing from Settings, chats, cards, passwords, another profile or a tab where Selancar's AI works; and the real extensions of ChatGPT and Claude were installed from the store without an account, with a note of how far each came.

### Stage 4AF: Blocking ads and trackers
Needs the Chromium version and follows Stage 4AD. See **Blocking ads and trackers**.

- The engine that compares addresses, below the pages and off the main thread, and the lists with their renewal
- The switch in Settings and setup, and the one for a single site

**Pass when:** made-up pages show that listed requests are blocked, also from frames, workers and redirects, while the site's own stay; a switch for one site holds after a restart and touches no other site; twenty well-known sites, looked at without an account, load and scroll, with a note of any that breaks; pages do not load slower than without it, and the lists add no more than 60 MB of memory for the whole browser; a broken or missing new list keeps the old one; protected playback and sign-in windows work; no address leaves the Mac; and licenses are checked and named.

### Stage 4AN: One click does one thing
After the one build with Stages 4AD to 4AM is on main. Needs Stage 4AF. See **One click does one thing**.

- First a look at what Chromium's own parts give: the pop-up blocker, the check for a page that goes elsewhere in the background, and its marks for frames and scripts of ads. A patch of its source only where they do not reach
- The signs, the line, the menu of the site, and Back past pages that only sent the person on

All parts are built. A click on a page full of layers takes 2 ms, 1.2 more than on a plain one. Links work on seventeen of twenty well-known sites without an account; the Guardian, IMDb and eBay had none in view to click. `ONLY=engine` does not go there: `scripts/check-engine.sh sites --parts realsites` does. Open from the list below: signing in, paying and sharing on real sites, and VoiceOver.

**Pass when:** made-up pages try an invisible layer, a false X, an ad in a frame, a script that opens a tab after a delay, two tabs from one click, a tab together with a swapped page, a chain of redirects, and a page that fills Back, and the person stays on the page each time; sign-in in a window and by redirect, payment, a shared document, a download, a link in a new tab, Command-click, a form and a map opened by a button all still work, on made-up pages and on twenty well-known sites without an account; a wrong stop costs one click on **Open**, and **Always Allow on This Site** holds after a restart and for no other site; nothing slows a click that can be felt or measured; AI cannot allow a site; and VoiceOver reads the line without losing its place.

### Stage 4AK: Replay as a film
After Stage 4AF and before the one build at the end. See **Replay**.

- What is noted for each step, sharper pictures, and the calm covered parts
- The view in a tab: page, line at the bottom, grouped steps, keys and VoiceOver
- The film: pointer, clicks, typing, scrolling, reading, and waiting left out
- **Save as Video**

**Pass when:** made-up tasks with clicks, typing, scrolling, two tabs, a question, a card, Stop and a step without a picture play as they happened, compared with what the page itself noted; dragging through a task of 100 steps drops no frames; the tests with hostile pages hold for the new pictures, for the notes and for every frame of a saved video; nothing typed in a covered field is found in any file, not even its length; AI and other apps can start neither the film nor the video; a task takes no longer with it than without; two hundred steps stay below 25 MB; an older Replay opens; and it works in a narrow window, in both languages, light and dark, with Reduce Motion, by keyboard and VoiceOver.

### Stage 4AM: At a glance
After Stage 4AK and before the one build at the end. See **At a glance** under Pinned sites.

- The card beside a pinned site, the calendar of the Mac with its question and the choice for each profile, GitHub through its connection, and the controls of a player

**Pass when:** with made-up calendars the card is right with no event, one now, one all day, twenty in a day, one that repeats, one at midnight and one in another time zone; after a no to macOS, or when the permission is taken away later, it says so once and nothing asks again by itself; a hostile name or link cannot run, look like a button or hide where **Join** leads; no event is found in AI chats, Replay, logs or files of Selancar; two profiles show only their own calendars; no request leaves the Mac for the calendar; and it works with tabs in the sidebar and on top, in both languages, light and dark, by keyboard and VoiceOver.

### Stage 4AL: Tabs on top, with Chrome as the reference
Belongs to the redesign, after its small fixes of 2026-12-25. See **Tabs on top**.

- The two rows in their new order, the open tab joined to the toolbar and the page, and everything tabs can do today
- **Above the AI panel** there is no toolbar to join. A tab that stands partly over the panel is joined as far as the sheet goes and hangs over beyond it. With hardly any of it over the sheet it is a round tab of its own

All parts are built.

**Pass when:** all of Stage 4U still works, except that the toolbar is now one row lower than with the sidebar; no line or gap shows between tab, toolbar and page, on normal and sharp screens, at every window width, while a page loads and changes its color; the open tab is told apart at once on black, white and colored pages, with every ready theme and in Increase Contrast; opening the AI panel moves no tab; the buttons of the window stand in the middle of the row, also in full screen and after leaving it; and a restart brings back tabs, groups and pins of the old layout.

### Stage 4I: Peek, small windows, translation, video and draft preview
- The five features as in section 2, each with its motion from section 4

All parts are built, see [the findings](stage-4i-findings.md).

**Pass when:** a Peek and a small window become a tab without loading the page again, translating keeps the reading position and sends nothing out unless the person chose AI, the draft card shows exactly what the page would send and asks again after a change, hostile pages cannot fake or hide it, and every new movement can be interrupted, keeps its frame rate and respects Reduce Motion.

### Stage 4K: Cards in the chat
Comes before Stage 4J, which waits for Chromium.

- The buy card, then the ready result cards, then A2UI with Selancar's own parts

**Pass when:** hostile shops cannot get a yes for another total, shop, address or item than the card showed, no result card can approve anything or be mistaken for an approval card in tests, broken or huge A2UI messages fall back to text without slowing the chat, and every AI, also a small local model, can show at least the ready cards.

### Stage 4Y: Code, charts and diagrams in answers
Needs nothing from Chromium. Comes right after the command window (Stage 4T).

- Colors, name and folding for code, then diagrams, then charts and formulas

**Pass when:** the usual diagrams of five different AIs, also a small local one, are drawn or fall back to their text; labels never overlap or get cut in English, Indonesian, Arabic and Japanese, light and dark, narrow and wide; text keeps a contrast of 4.5:1; a finished line of code never moves while the answer is written; hostile or huge input neither runs, loads nor slows anything; and each can be used by keyboard and VoiceOver.

### Stage 4L: Passwords and extensions
Needs the Chromium version. Comes before Stage 4J.

- A real signature for the app with Chromium, and the Mac's real Keychain instead of the pretend one
- Selancar's own passwords: saving, filling in, looking them up and importing
- Extensions from the Chrome Web Store with their own screen, shortcuts and side panels, tested with Bitwarden
- Apple Passwords, built in, and the setting with Selancar, Apple Passwords or Off
- Import Again from Chrome for people who use Google Password Manager

**Pass when:** Bitwarden saves, fills in and unlocks with Touch ID as in Chrome, only the chosen place ever asks to save and none does when it is off, lookalike addresses and hidden frames get nothing, no password is found in logs, crash reports or anything AI can read, and Apple Passwords passes against a pretend helper, then against the real one once Apple has added Selancar.

### Stage 4M: Search engine
Small, and starts after Stage 4C.

- The step in setup, the setting for each profile, adding another engine, and all searches using it
- Quick Links: learned codes, own ones, the suggestion, and what AI does with them

**Pass when:** a new person cannot end setup without choosing, also with the keyboard only and VoiceOver, every search goes to the chosen engine also after a restart and in each profile, words with spaces, signs and other scripts arrive whole, and nothing is sent before Enter. For Quick Links: made-up addresses of every kind in the table find the right blank, and 200 mixed ones without a pattern suggest nothing; Enter never goes elsewhere than shown; a link never leads to another site or away from https; and nothing reaches AI or the search engine without a click or Enter.

### Stage 4J: Sign in for AI
Starts when Selancar uses its own Chromium with saved passwords and a real signature, see Stage 0B and Stage 3.

- A security review of the design first, then building it, then a second review of the result

**Pass when:** hostile pages, lookalike addresses, frames, skills, connectors and routines cannot get a password filled in or read out in tests, no password is found in chats, logs, pictures or anything sent to an AI, and every use needed a permission the person gave.

### Stage 5: Phone app
Starts after version 1.0 for Mac.

**Main idea:** the phone is a companion to the desktop browser. AI keeps running on the computer, and the phone sends tasks, shows progress and approves important steps.

- **5A, Connect and hand off:** pair with a QR code, see each other's tabs, and move a tab either way
- **5B, Desktop AI from the phone:** ask about desktop tabs, start browsing tasks, watch each step, approve or stop, including steps a routine is waiting on
- **5C, AI on phone pages:** AI reads, navigates, clicks, types and fills in forms on pages inside the app, with **Continue on computer** as the backup

**Where AI works best**
- **On the phone:** short tasks while the person watches, such as filling in a form or finding something on the page
- **On the computer:** long tasks, or anything that should continue after the phone is put away
- Both use the same permission levels, so important steps always ask first

#### Tab handoff
- **See each other's tabs:** the phone lists the computer's open tabs, and the computer lists the phone's most recent ones.
- **Open or send:** open a tab from the other device, or send the current one. The person chooses whether to keep or close the original.
- **Pick up where you left off:** the page opens near the same scroll position when the site allows it.
- **Continue on computer:** moves the page and the AI task together, including the chat and the steps already done. If a site blocks AI on the phone, Selancar offers this.
- **Same handoff in every version:** Selancar has its own handoff interface on Mac, Windows, Linux, iPhone and Android, using the phone connection above. It does not depend on Apple.
  - **Continue card:** when a page is open on the other device, a small card at the bottom of the sidebar offers to continue it. It can be dismissed or turned off.
  - **Devices list:** a section in the sidebar shows each connected device and its tabs.
  - **Send to device:** in the tab menu, the command bar and the phone's share button.
  - **Notification:** a sent tab shows a system notification when Selancar is in the background.
- **Apple Handoff is an extra:** between an iPhone and a Mac, the current page also appears in the Mac's Dock and the iPhone's app switcher. When both could appear, Selancar shows only one.
- **When the other device is offline:** a sent tab waits and opens when it reconnects.
- **What does not move:** sign-ins, and text typed into forms. The person may need to sign in on the other device.
- **Private tabs** are never listed or sent automatically.
- **Motion:** a sent tab flies out of one device's list and settles into the other's.

**Limits**
- The computer must be on, awake and running Selancar.
- AI can control only pages inside the Selancar app, never Safari, Chrome or other phone apps.
- On iPhone, some sites ignore clicks made by a script, mostly for payments, sign-ins and uploads.
- iOS soon pauses the app in the background, so a phone task pauses too. Selancar offers to continue it on the computer.
- iPhone uses Apple's WebKit engine, because other engines are allowed only in the EU and Japan, with strict conditions.

**Safety**
- Traffic between the phone and computer is end-to-end encrypted, so the tunnel provider cannot read it. It is post-quantum from the first version, see **Encryption**.
- Important actions show the site and the exact action on the phone, and need Face ID or a fingerprint.
- A lost phone can be disconnected from the computer.
- Saved passwords are never sent to the phone.

#### Connection: like Ramu Link

1. **Pair once:** the computer shows a QR code and the phone scans it. The code also carries a fingerprint of the computer's encryption keys, because a post-quantum key itself is large for a QR code.
2. **At home:** the phone connects directly over the local network when it can.
3. **Away from home:** the computer opens a private Cloudflare Tunnel with its own web address. No router setup is needed.
4. **Small link service:** it only hands out addresses and tunnels. Browser data goes through the tunnel, not through this service.
5. **Computer off:** the tunnel closes, the address stays reserved, and the phone shows the computer as offline.
6. **Other choices:** people can use Tailscale or run their own link service.

**What we reuse from Ramu (MIT)**
- The link service in `apps/link`, and its rules for addresses, waiting lists and idle links
- The pairing and encryption design. Ramu's code is TypeScript, so Selancar needs a matching version in its own core, tested against Ramu's. Take Ramu's post-quantum version, not the one before it

**What is different for Selancar**
- **Its own service and limits:** Cloudflare allows 1,000 tunnels per account, so Selancar should not use up Ramu's.
- **Sign-in:** away-from-home links need a free akalstack account, as in Ramu. Home use and Tailscale do not.
- **Encryption is always required** from outside the home network. In Ramu it is an option.
- **Small data only:** send page text, steps and compressed screenshots, not constant video. Ramu's limit is 10 GB per link each month.

**To decide first:** the phone app's license. GPL apps have had conflicts with Apple's App Store terms, so settle this before accepting outside code for the phone app.

**Pass when:** a person can start, follow, approve and stop a desktop task from the phone, move a tab both ways, and continue a phone AI task on the computer, both at home and on mobile data.

### Stage 6: Windows, then Linux
**Deferred by the owner on 2026-12-23.** It starts only when the owner says so.

Starts only after version 1.0 for Mac is stable. The choices here are proposed, not decided.

**Interface (proposed):** one shared interface for Windows and Linux, built with web technology that runs inside our own Chromium, with Chromium's own toolkit for the window frame. SwiftUI does not run on either system.

- **6A, Prepare:** build Selancar Sync, set up Windows and Linux build machines, and keep Mac-only code out of the bridge and core from Stage 0B onward
- **6B, Interface test:** build the tabs, address bar, AI panel and motion, then measure them on an ordinary Windows laptop
- **Handoff:** the Windows and Linux versions include the same Continue card, Devices list and Send to device from Stage 5
- **6C, Windows beta:** Windows 11 on Intel/AMD first, then ARM; signed installer, automatic updates and Chrome import
- **6D, Linux beta:** Ubuntu and Fedora first, on Wayland and X11; choose the package formats then

**Pass when:** motion holds 60 fps on an ordinary laptop, the main Mac features work, and security updates ship on all systems together.

## 7. Quality and releases

### Speed and smoothness rules
Every Mac app draws its windows and handles clicks on one main thread. That is normal. The rule is to keep that thread nearly empty.

**Main thread**
- Only input, view updates and small state changes run there. Files, history, search, images, AI text and page text are handled in the background.
- During an animation, no single piece of our work takes longer than 4 ms, which is half a frame at 120 fps.
- Calls to Chromium never wait for an answer on the main thread.
- Updates that arrive quickly, such as loading progress or AI text, are combined to at most one per frame.

**Typing**, decided on 2026-12-23 after the owner felt it lag
- A typed letter shows in the next frame, in every input: address bar, new tab, chat, lists with search, find and Settings. Nothing else may come before it.
- Suggestions are searched and sorted in the background and follow when they are ready. A newer letter drops the older search.
- Until then the old rows stay, so the list does not flash. Return always uses what is in the input at that moment.
- It holds with 300 tabs, 100,000 pages in history, a loading page and AI at work, and also when the Mac is busy.

**Animation**
- Large movements (sidebar, AI panel, page, setup) move and fade finished layers. They do not lay out text or web pages again on each frame.
- **Large movements use Core Animation from the start:** sidebar, AI panel, page, new tab to transcript, and the end of setup. Once started, they keep moving when the main thread is busy. What is inside them stays SwiftUI.
- **Everything else uses SwiftUI:** buttons, tab highlight, making room for tabs, dragging, text and small changes. They are short, or follow the pointer, which needs the main thread in any framework.
- **Why the split:** on Mac, SwiftUI calculates its animations on the main thread, so they stop when it is blocked. Chromium shares that thread.
- **When a Core Animation movement is interrupted,** the new one starts from the position and speed on screen, so it never jumps.
- Springs keep their speed when interrupted. Nothing blocks a click until an animation ends.
- Blur, glass and shadows stay small in area and never sit behind something being dragged.
- Hidden, idle or covered parts do not animate, so an idle window uses almost no processor time.

**Lists and views**
- Only the tabs, chats and history rows in view are built. A change to one tab redraws that tab, not the list.

**Chromium**
- Pages keep running in their own processes, so a slow page cannot freeze the interface.
- Released versions use Chromium's full optimization (official build, link-time optimization and speed profiles). Test builds skip it, so they are not used to compare speed with Chrome.
- Chromium background services that Selancar does not use are turned off, except security ones.

**Targets, measured on each release**

| What | Target |
|---|---|
| Animations | No missed frames in the standard tour, also while a heavy page loads |
| Response to a click or key | Visible in the next frame |
| New tab ready for typing | Within 100 ms |
| Start to a usable window | No slower than Chrome on the same Mac |
| Memory and battery | No worse than Chrome with the same tabs |

A change that makes a target worse is fixed or removed before release.

### Encryption

Decided on 2026-12-24. Somebody can record encrypted traffic today and open it once quantum computers are good enough. So everything Selancar sends uses a **hybrid key exchange**: today's X25519 together with ML-KEM-768, the post-quantum standard. It holds as long as one of the two holds.

| Part | State on 2026-12-24 | Rule |
|---|---|---|
| Pages in Chromium | On by default in the version we build (read in its source, not measured yet) | Never turned off. The check of the engine looks at it after every Chromium update |
| Apple's engine and the app's own requests | macOS does it. Measured on macOS 27 | Older versions of macOS may not. Nothing for us to build |
| The AI core: connectors, online models | Uses it since 2026-12-24, with `rustls` and `aws-lc-rs`. Before that it was TLS 1.2 with P-256 | A test looks at the first message of a connection. Which certificates count is still up to the Mac |
| Phone connection and Selancar Sync | Not built yet | End-to-end encrypted and hybrid from the first version, so no weaker version ever has to be supported |
| Saved passwords and cookies on this Mac | Chromium's own way: AES-128 with a key from the Keychain | Stays. Quantum computers are no practical danger to it |
| API keys and tokens | In the Mac's Keychain, only on this Mac | Stays |
| Signatures of updates and the Gallery | Ed25519 | Stays for now: recorded traffic does not help to forge a signature later. A post-quantum signature is added when Sparkle supports one. Before that, a release must be able to replace the key |

- **No cryptography of our own.** Only standards, from libraries that many others use and check.
- **A server that cannot do it still works** with today's encryption, as in every browser. Between our own apps there is no weaker way.
- **Said honestly:** nothing is called "quantum-safe" as a whole, because other people's servers and today's signatures are part of it.

### Tests and releases

- **Tests:** tab and address logic, real-page browsing, crash recovery, and frame timing on every release.
- **Compared with Chrome:** memory, startup time and battery use on the same Mac.
- **Security updates:** follow every Chromium security release. Target: ship urgent fixes within 72 hours of the Chromium release.
- **Privacy:** no tracking by default. Crash reports only if the user agrees.
- **Distribution:** direct download and Homebrew, not the Mac App Store. Looked at again on 2026-12-23:
  - Its rules ask browsers to use Apple's WebKit (guideline 2.5.6). The exceptions are for iPhone and iPad only, so our Chromium does not fit
  - Apps there run in a sandbox (2.4.5), which would very likely stop Selancar from using the person's installed Claude Code, Codex or OpenCode
  - Updates only go through the store and its review, which makes a security fix within 72 hours uncertain
- **App Store for the phone:** the iPhone app uses WebKit anyway and goes through the App Store, once its license is settled.

## 8. Main risks

| Risk | Effect | What we do |
|---|---|---|
| The Swift and Chromium bridge is a lot of work | Slow start | Prove one real tab in Stage 0B before adding features |
| Extensions expect Chrome's own window | Some buttons or popups may fail | Keep Chromium's tab and extension systems; test in Stage 0B |
| Web pages can try to trick the AI | It could take a wrong action | Permission levels, approvals and hostile-page tests before each release |
| Security updates never end | An old browser is unsafe | Keep patches small; automate updates before the public beta |
| H.264 and AAC are patented | A fee for each copy: H.264 is listed as free for the first 100,000 copies a year, AAC from 0.98 dollars a copy plus 1,000 or 15,000 dollars once (Via LA, read on 2026-12-24) | The public version leaves out our own players and uses those of the Mac. Until that is built and checked, no public download. A lawyer confirms that this is enough, because Via LA's pages do not say it |
| Limited disk space here | Both Chromium builds may not fit at once | About 107 GB is free on the external drive, so Stage 0B builds one architecture at a time |
| This Mac has 16 GB of memory | Full builds take hours and slow the Mac down | Build overnight; consider a separate build machine before the beta |
| Intel Macs are being phased out | Fewer users and harder testing | Deferred. Shared code stays free of parts that only work on Apple silicon |
| Protected video needs Google's approval | Some streaming services will not work | Get Selancar checked by castLabs, a partner of Google, as Helium did. Until then use the protection of the system in a tab with the system's engine, and say clearly which services were really tried |

## 9. What we need

- **For Stage 0B:** about 107 GB is free on the external drive, so it builds one architecture at a time
- **Before the beta:** a Mac with Apple silicon that never had Selancar, for a first install. The Apple Developer account is there
- **From you:** a short recording of the Duet animations you like

## 10. License and paid plan

**The browser stays free and GPL-3.0.** Paid plans cover services that cost money to run, not locked features inside the app.

| Possible paid service | Free part |
|---|---|
| Selancar Sync with more storage or devices | The browser, and possibly a small free amount of Sync |
| AI included, without a Claude or Codex plan | Using your own Claude Code, Codex, OpenCode, local model or API key |
| More phone connection capacity | Home network, Tailscale or your own link service |
| Team features and business support | Everything for one person |
| A relay that hides the person's address (later, if enough people want it) | A proxy of the person's own for each profile |

**About a relay,** looked at on 2026-12-24. Nothing is decided or bought.
- It is never free for everybody: all traffic of its users costs us money, and complaints about abuse come to us.
- It must be built so that nobody knows both who somebody is and what they visit. That needs two separate companies. Cloudflare's Privacy Proxy offers this: we run the first step, Cloudflare the second. It is only for enterprise customers, and its price is not public.
- With only our own server we could see both. Selancar does not offer that as privacy.
- Streaming services, banks and others often block such addresses. Say so before anybody pays.

**Rules from day one**
1. **Contributor agreement:** outside contributors let akalstack also use their code under other licenses. No outside code is accepted before this is ready and checked by a lawyer.
2. **No copied GPL code:** do not copy code from other GPL or AGPL projects into the app. Permissive licenses such as MIT, BSD and Apache-2.0 are fine, with their notices.
3. **Protect the name:** check and register the Selancar trademark before the public beta. The code can be copied, but the name cannot.

**Check before charging:** Anthropic's and OpenAI's terms for anything that uses a person's own plan, and tax and payment handling.

## 11. Approval

Approving this plan started **Stage 0A**, and **Stage 0B** follows it. The GitHub repository is public since 2026-12-24, by the owner's decision. Publishing a build or a release still needs a separate approval.
