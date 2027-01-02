# Changelog

## 0.2.1

**Tidier**
- Words, menus, switches and buttons of a row in Settings, the Gallery and small windows end on one line, and a field stands as close to its button everywhere
- A hint in an empty field begins where your own words will begin
- The cards of the Gallery are equally wide and keep their distance, also in a small window
- In the smallest window, the shortcuts on a new tab have room below the input
- On top of the page, the first tab of a group stands as close to the name of the group as the other tabs to each other
- The editors for skills, routines, Quick Links and search engines look like the rest: one title, equally wide fields, our own switches and a thin scroll bar
- With Increase Contrast, the search of Settings has a line around it as all other fields do

**Fixed**
- **The plus key zooms in on every keyboard.** With some layouts only the key for "=" did
- When you look for commands on a page of Nua, such as Settings, the command bar no longer shows an address that means nothing to you
- AI reads the name of a menu on a page without all the choices in it. A long list could hide what the menu was for. Routines you already have go on working
- OpenCode and other AI apps get more time to start, so they no longer fail to answer on a busy Mac
- **All tasks** says what will be there while it is still empty

## 0.2.0

**Selancar is now Nua.** Nua is Irish for "new", and said "NOO-ah". It is the same browser by the same people. Everything stays where you left it: tabs, bookmarks, passwords, passkeys, extensions, chats and settings.

- An update keeps its place on your Mac, so the file can still be called Selancar there. macOS shows it as Nua
- The command for the terminal is `nua` now. `selancar` goes on working if you had it
- AI apps you connected go on working. New connections are called "nua" in their settings
- If you load Nua yourself and still have the old one, it offers to keep only the new one

**A calmer look**
- Settings, the first setup and small windows have white cards with fine lines, and longer explanations open from a small "i"
- The sidebar is quieter: a group is held together by one thin line, and the word "Tabs" with Clear comes up when you point at it. It takes less room below the pinned tabs
- There is no empty box for pinned tabs any more. Pull a tab above the first row to pin it, or use its menu
- The pictures of the shortcuts on a new tab are finer and equally large, Skills has a new one, and the glow below the input is softer
- While AI works, the panel says what it does in one row, and nothing lies below its words

**Fixed**
- **Import from Another Browser** shows the browsers, profiles and what to bring again, and all of what came over. Its card was too low for them. What was not there gets a quiet line instead of a blue check, and large numbers are written as in your region
- The other small windows were looked at for the same fault. **What Is Wrong with This Page** shows its list again, the questions of another app or the terminal keep their buttons and notes whole, the notes about a proxy or a payment card are no longer cut, and the list of what AI did grows while it works. In a small window you can read a skill before you add it
- In the first setup, Skip keeps its word in one line beside a long button
- While `nua` reads a page in the terminal, no tiny dot appears in the corner of the screen any more
- "Back to safety" on a warning, with no page before it, no longer closes Nua. You get a new tab. Chromium's own new tab page did the same when you typed its address
- "Relaunch" on a settings page, or among the experiments of Chromium, starts Nua again. It only closed it
- Testing a proxy that wants a password, or a page icon through one, no longer opens a message of macOS that sends you to System Settings. Nua says itself whether the password is missing or wrong
- On a busy Mac, an AI that opened a dangerous address a second time was told that it had opened. The warning stood all the same. Now it hears of the warning every time
- Dragging the edge of the sidebar or of a panel no longer shifts the page to and fro. The page stands still until you let go, and then takes its new width once
- With a mouse connected, pages and lists no longer have a wide scroll bar that always shows. A thin one comes up while you scroll. If you chose "Always" for scroll bars in System Settings, you keep the wide ones

## 0.1.2

**Fixed**
- With VoiceOver on, the menu of a picture no longer offers descriptions from Google. Selancar leaves out what belongs to Google, and this entry only came up with a screen reader

## 0.1.1

**New**
- **Tasks go to your AI, searches to the search engine.** Words such as "try", "log in" or "coba" are understood better, and Selancar learns when you switch. Settings > Search has a choice for what Return does: automatic, always search or always ask AI
- **An import says where it goes.** Choose the browser and profile it comes from, and the profile in Selancar it goes into, or a new one. It goes on when you close its card
- **AirPlay for YouTube.** View > AirPlay opens the page again in the player of macOS, at the same place, where YouTube has its own AirPlay button. You may have to sign in again, and extensions and ad blocking are off there. Not tried with a real TV
- **Google Cast.** View > Cast shows a whole tab on a TV with Google Cast, or lets the TV play what a site such as YouTube casts by itself. Selancar only looks for devices while you use it. Showing a tab was tried with a test receiver on a Mac. Nothing was tried with a real device

**Better**
- Importing and choosing a search engine are small cards now, not a whole window that looked like the first setup
- Pinned tabs keep their icon in full color, also while they sleep or are closed. Sleeping tabs in the list are easier to see
- One thin line goes around the toolbar and the page, the same on every site
- Signing in with a passkey asks in the middle of the page, and the code for your phone says what to do with it
- An earlier chat in the suggestions says that it goes on with that chat, and the same search is not listed twice

**Fixed**
- The `selancar` command no longer touches a file of the app you use every day
- A skill that you removed and added again right away stays

## 0.1.0

The first version, a beta. For Macs with Apple silicon and macOS 14 or later.

Selancar is a calm browser that works with your own AI. It is free and open source, and uses its own build of Chromium.

**Browsing**
- Tabs in the sidebar or on top, with groups, pinned tabs and up to four pages side by side
- A pinned tab stays when you close it. Only its page goes, and a click opens it again
- One input for addresses, searches and questions
- Profiles, private windows, bookmarks, history, downloads and extensions from the Chrome Web Store
- Extensions can work with your bookmarks, and you can undo it when one changes many
- Your webmail can open email links, if you say yes
- Energy Saver, for a longer time on battery
- Passwords and passkeys, filled in with Touch ID
- Bookmarks, history, open tabs and, if you choose, passwords and sign-ins come along from other browsers
- Ads and trackers are blocked, and sites that Google suspects of being dangerous are stopped first
- Peek at a link, float a video, translate a page on your Mac, or show it for reading
- Have a page read aloud, copy the text in a picture, and get live captions for what a page plays. All of it happens on your Mac. Live captions need macOS 26
- A Gallery with skills, apps, macros and themes that can grow without a new version of Selancar
- AirPlay sends a video or a song from a page to your TV or speaker, when the site gives it an address. YouTube and protected videos do not work that way
- Install a site as an app, with its own window and icon in the Dock and the sign-ins you have in Selancar
- A command for the terminal, `selancar`, that takes a page as Markdown, text, picture or PDF, or only the values you name, without opening a window. It takes lists of addresses, and Playwright and Puppeteer can use it
- Themes that change the whole window, from the quiet Deep Sea to the strong Carbon, Night Drive, Orbit and Summit. You can also make one from a photo or a few words
- In English and Indonesian

**With your own AI**
- Works with Claude Code, Codex, OpenCode, Muse, Grok Build, Antigravity, a model on your Mac or an API key. Selancar sells no AI
- Ask about the page you are on, or hand over a task and watch it. You can take over at any time
- Of an article AI reads the main text first and is told what was left out, so it needs less
- It takes a long list off a page into a table, which you can save as CSV
- Put AI's page beside yours and watch it work while you go on
- It asks before it buys, sends or deletes something. How much it may do alone is your choice
- Several forms on several sites go out with one yes, after you saw what stands in each
- Choose which models are listed, in which order and under which name
- Type / in a chat for commands like /clear, /stop and /model, and for your skills
- Sign in for AI: it can sign in for you without ever seeing your password
- Replay shows every step afterwards
- Skills, routines, macros and connectors. Where one needs a key, a button opens the page that makes it, filled in already
- AI can be turned off completely

**Privacy**
- Block cookies from other sites, or ask sites not to sell your data. Both are off until you turn them on
- No tracking, no usage statistics and no automatic crash reports. Only how often the download and the list of updates are asked for is counted, by version, on our server and without addresses or ids. The [privacy page](https://selancar.akalstack.com/privacy) names every connection

**What does not work yet**
- Apple Passwords, until Apple allows it
- Notifications of websites are not fully tried. They should show while Selancar runs, also when the site or every window is closed. After you quit, none arrive
- Some protected video. Spotify and Apple TV have played, Netflix and others have not been tried
- Intel Macs, Windows, Linux and phones
- It is young. Keep your other browser for banking, and [tell us what feels wrong](https://github.com/akalstack/selancar/issues)
