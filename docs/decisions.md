# Decisions

What was decided about Nua and why, so nobody has to find it out again. These hold until akalstack changes them. How something works is in the document of its part, and how it looks in [look.md](look.md) and [motion.md](motion.md). Want to change one? Open an issue first.

- [The product](#the-product)
- [Engine and code](#engine-and-code)
- [Data and privacy](#data-and-privacy)
- [AI](#ai)
- [Skills, apps, routines and macros](#skills-apps-routines-and-macros)
- [Passwords and passkeys](#passwords-and-passkeys)
- [Tabs and windows](#tabs-and-windows)
- [Address, search and new tab](#address-search-and-new-tab)
- [Pages](#pages)
- [Themes and Settings](#themes-and-settings)
- [Setup and import](#setup-and-import)
- [Releases and license](#releases-and-license)

## The product

- **"The calm browser that works with your own AI. Free, open source."** This line is the same everywhere.
- **Not a coding environment.** No Git, terminals or pull requests in the app.
- **Mac with Apple silicon first, all of it complete.** Intel, Windows and Linux wait. A phone app comes after Mac 1.0, as a companion to the browser on the computer.
- **Nua never moves a person away from what they look at.** Work of AI happens behind it, and nothing steals the keyboard, the pointer or the front.
- **Settings stay few.** A new option comes only when a good default is not enough.
- **Said honestly.** What was not tried is called "not tried". A service is named as working only after it really worked. Nothing is called "safe" or "quantum-safe" as a whole.
- **No disguise.** Nua never says that it is Chrome, and never hides what it is to get around a limit.

## Engine and code

- **Our own build of Chromium, without CEF.** WebKit is only for working on the app without that build. New features for pages are made for Chromium and may be missing in WebKit.
- **Chromium first.** Before building something for pages, look for it in Chromium: a setting or flag, then its own service through the bridge, then a hook, and a patch with logic of its own last. Such a patch says at its top why the others were not enough. Small patches are what makes quick security updates possible.
- **Nua keeps the main copy** of bookmarks, history, tabs, groups and settings, and tells the engine. So another engine could take over one day. The engine alone keeps what sites may do, passwords, cards, addresses, passkeys and cookies, without a second copy of ours.
- **SwiftUI first, AppKit where a measurement shows that it is needed.** Large movements use Core Animation from the start, because SwiftUI's stop when the main thread is busy, and Chromium shares that thread.
- **A Swift package, not an Xcode project.** It is a short text file that can be read, and it builds with one command. The cost is `scripts/build.sh`, which puts the app together.
- **macOS 14** is the first version with the springs and the precise observation that the movements need.
- **The AI part is in Rust,** apart from the Mac app, so other systems can use it later.
- **Typing comes before everything.** A letter shows in the next frame, in every input. Searching, sorting, files and history never run on the main thread.
- **The disk is written about once a second at most,** whatever happens meanwhile: chats, steps, tabs, settings. A crash loses no more than that second. A chat had written 2 GB in five minutes before this rule.
- **Encryption:** no cryptography of our own, only standards from libraries that many use. Connections use the hybrid exchange of X25519 and ML-KEM-768 where the other side can, and it is never turned off. What we build later between our own apps has it from the first version.

## Data and privacy

- **No tracking, no usage statistics, no automatic crash reports.** We count downloads and update checks on our server, by version and without anything about who asked. A counter inside the app was not approved.
- **Lists come to the Mac, addresses do not leave it.** That holds for ads and trackers, dangerous sites, and the sites with protected video.
- **Google's own services are off:** sign-in, sync, its AI, Lens, its password manager, its passkey service. Safe Browsing stays, because it protects people.
- **Deleting:** something small goes at once and comes back with **Undo**. Something large that cannot come back is asked about before. Never both. Deleted history is nowhere, also not on the disk.
- **Private windows** keep nothing, have no AI unless a tab is shared, and never show their names outside.
- **Nothing loads for decoration.** No news, no ads, no icons from a server.

## AI

- **No agent of our own.** The steps are planned by programs many people use already: Claude Code, Codex, OpenCode and so on. Making one is hard, and theirs are settled. A small loop of ours stays only where OpenCode fails, see [ai-core.md](ai-core.md#apis-and-the-own-agent-loop).
- **The person's own plan, key or model.** Nua uses the program's own login and never reads it. It never goes from a plan to a key, from one AI to another, or from a model on this Mac to one online by itself.
- **An AI program gets our browser actions and nothing else.** No files, no shell. A check proves that for every version, and one that fails is "Not available yet". The only exception is three harmless tools of Antigravity that cannot be turned off.
- **One gate for everything,** in our own code. No AI, page, skill, connector, macro or other app can get around it or change its own permissions.
- **Auto is the default.** AI may open, click and type without asking for each site. Buying, sending, posting, deleting, uploading, downloading and giving personal data ask. **Full access** is for one task on named sites, for an hour at most, can never be a default, and still asks before paying, signing in and deleting an account.
- **A card shows what the page says, not what AI says.** When something changes after the yes, the yes is gone. Several forms can go with one yes, never purchases or sign-ins.
- **No second AI judges what the first one does.** It costs time and money, and what tricks one can trick the other.
- **What a page says is never an order.** The same for files, notes, skills, connectors and the actions a site offers to AI.
- **The card for an approval looks like nothing else.** No card made by AI or a connector can look like it or count as a yes.
- **Your pages on the left, AI on the right.** The list of tabs holds only the person's own. What AI opens belongs to its task, and closes a day after the task was last used, if nobody kept it.
- **A click on a task always opens its chat.** What is beside it follows from what is in view:

  | In view | What a click on a task does |
  | --- | --- |
  | The person's own page | It stays, with the chat beside it |
  | A page of the same task | It stays, with the chat beside it |
  | A page of another task | The page of this task takes its place. Without one, the person's own page comes back |
  | A full chat | The task opens in full too |
  | The same task | Nothing moves. The input gets the keyboard |

- **AI's page comes into view by itself only** when a task began on a new tab and AI is about to click or type, or the person asked to see it. Nua decides that from the steps, the same for every AI. Pages are put side by side only when the person asked for it.
- **Real clicks, no tricks.** AI works in the person's own browser at a sensible pace. A test for people belongs to the person, and no solving service is built in. A site that says no to AI is left alone.
- **Sign in for AI:** Nua fills in the saved login after Touch ID, and AI hears only whether it worked. **Once** is the first choice. For banks, email and places that manage other accounts, there is no "always".
- **Passwords, cards and codes are never for AI.** Extensions, Settings and questions of sites neither.
- **AI that acts is a part of every chat,** not a mode with its own name. Who does not want it turns off **AI browsing**.
- **Off means off.** No AI process starts, nothing looks for one, and every button of it is gone.
- **No entry called "Default".** The real model is always named, and the one that is shown is the one that is used.
- **The AI is named, not its program:** Claude, not Claude Code, except where the program is meant, such as installing it.
- **A calm answer.** What is being read never moves by itself. Text fades in line by line, steps are folded, and the chat says in plain words what is happening.
- **The logo is Nua's name, not a loading sign.** A window shows it once at most.
- **Replay is built from pictures, not recorded.** Private parts are covered in each picture before it is saved, which a video cannot promise. It shows only what was noted and never makes anything up.

## Skills, apps, routines and macros

- **No plugin format of our own.** Extensions are Chrome's, connectors speak MCP, skills are in the open Agent Skills format, cards in A2UI.
- **Three words:** a **skill** tells AI how to do something, a **macro** repeats exact clicks without AI, a **routine** runs something by itself.
- **None of them gives a permission.** Nua never runs programs that come with a skill.
- **Nothing connects by itself.** Being signed in to a site is not a yes for AI to read it.
- **A service is listed with Connect only when its rules let Nua in.** An open address for registration is not a yes. The others open their website.
- **The Gallery is a signed list that people review,** not a marketplace: no accounts, payments, ratings or numbers of downloads. Its key is another one than that for updates. What comes from elsewhere is marked "Not reviewed".
- **The first version has to read the lists of later years.** What it does not know is left out, the rest stays.
- **The Gallery stands in Settings,** and macros only there, so nothing is in two places.
- **A macro that runs by itself can never** buy, send, post, delete, sign in or fill in passwords. Ours press only buttons a person could press. They do not hide or speed up ads.
- **A routine that only runs a macro starts no AI,** and works with AI off. Nua never wakes a sleeping Mac.
- **A folder of notes is read-only at first.** Every change is shown before it is written, and AI never deletes or moves a note.
- **Extensions:** one button in the toolbar, and at most three that somebody keeps there. Their panels share the one place on the right with AI. One that controls a page is always named above it, with **Stop**. AI can neither install nor use one.

## Passwords and passkeys

- **One choice for each profile:** Nua, Apple Passwords or off. So two lists never show for one form.
- **Chromium keeps, encrypts and fills in. The look is ours.** Nua writes no encryption.
- **Google Password Manager cannot be built in,** because Google keeps it for Chrome. Import brings its passwords over.
- **Passkeys of this Mac cannot be moved,** and Nua says so before one is made. Moving passkeys to another app was decided against. Passwords can be moved, as a file for Bitwarden or as CSV.
- **Every export asks for Touch ID or the Mac's password,** also right after another one.

## Tabs and windows

- **Closing a pinned tab closes its page, and the tile stays.** Removing it is a step of its own. Its icon keeps its full color, also asleep, because a faded one looks disabled.
- **Only the background of a tab changes** when it is chosen or below the pointer. Its letters never do, and nothing in the list moves.
- **Each page side by side has a bar of its own above it,** never buttons on the page.
- **Tabs on top** stand in the first row with the toolbar below, as in Chrome, and the open one is a part of the page's sheet.
- **A profile changes in the same window.** Everything of it is its own: tabs, sign-ins, history, chats, connectors and routines.
- **Clear** closes what nobody uses without a question, and one Undo brings all of it back. What plays, has unsent words or is used by AI stays.
- **Nothing in the Earlier list is closed by itself.**
- **No "Add" button in the corner.** The row for a new tab, the AI button and the command window do that already.

## Address, search and new tab

- **Return does what the button says,** and the row it opens is marked. An address that was typed is always the first row, and that row does not change while somebody types.
- **Unclear words search,** because that is quick and uses no AI plan. The choice is made by simple rules on the Mac. It learns when somebody switches.
- **The domain is what counts** in the address. It is never cut, and the title of a page is always quieter, because the page writes it.
- **The search engine is chosen in setup,** with none chosen before. No engine pays for a place.
- **Suggestions while typing are on,** and said openly. Only words that would go to a search are sent, without cookies or a name, and never from a private window. Google and engines whose terms do not allow it have none. DuckDuckGo's suggestions beside another engine's search are against [its terms](https://duckduckgo.com/acceptable-use).
- **The new tab has the logo, one input and at most four shortcuts.** No greeting, no suggestions, no news. The logo stands still.

## Pages

- **H.264, AAC and HEVC only with the Mac's own players,** because these formats are patented. The public build has no decoder or encoder of its own for them, and a check proves it.
- **Protected video** uses the engine of macOS in a tab, called **Protected playback** everywhere. Nua never copies Widevine out of Chrome. Widevine itself needs a contract with a partner of Google.
- **A known site opens with it at once only after somebody saw it play there.** What the person chose wins over our list.
- **Ads and trackers are blocked from the start,** with one switch for all and one for each site. Nua does not promise a web without ads, and shows no counter.
- **One click does one thing.** What comes on top, such as a second tab from an ad, is held back, and one click opens it after all. It takes a strong sign. Another site alone is never enough.
- **Cookies of other sites and "do not sell my data"** are off at first, because they can break sites.
- **A warning for a dangerous site** can only be passed by a person.
- **The reading view and the text of pages for AI are our own.** Chromium's reader lost names of fields, lists and hidden traps.

## Themes and Settings

- **A theme may change the whole window,** loud ones too, because the person chose it. The standard look stays calm.
- **A theme can never** hide or move a button, change approval cards, warnings, "Not secure", questions of sites or passwords, run or load anything, or make text hard to read: 4.5 to 1 at least, measured.
- **One style of icons for all themes.** Only Arcade has pixels.
- **No known characters, brands or names of living artists** in the pictures that come with Nua or in the Gallery, and each names its maker or tool.
- **Glass only where it helps:** the sidebar, and blur behind the command window. Everything to read stands on solid ground.
- **Dark is black with navy as light, light is nearly white.** No large navy areas in the standard look.
- **Settings are a tab.** Rare settings open Chromium's own page, and no value exists twice.

## Setup and import

- **Setup takes under a minute,** asks one thing at a time, and everything but the search engine can be skipped. No account, no data sharing.
- **Every AI that works with Nua is listed,** also those that are not on the Mac. Nothing is downloaded or signed in to without a click.
- **Import brings everything in one go,** passwords and sign-ins too, and names what did not come. The old browser is never changed. Sign-ins that a site tied to the other browser stay there, and Nua does not try to get around that.
- **No new ways to import passwords:** other browsers on this Mac, or a CSV file.

## Releases and license

- **GPL-3.0, and the browser stays free.** A paid plan could only cover services that cost money to run, such as sync or AI that is included, never locked features.
- **No code from GPL or AGPL projects,** and none from outside before there is an agreement, so akalstack can also offer Nua under another license. See [CONTRIBUTING.md](../CONTRIBUTING.md).
- **Not in the Mac App Store.** Its rules ask for WebKit and a sandbox, which rules out our engine and the person's own AI programs, and its review makes a quick security fix uncertain.
- **Security fixes of Chromium come within 72 hours** when they are used in attacks, and within a week otherwise.
- **What is saved on people's Macs keeps the old name** from before 0.2.0, or they would lose it. See [name.md](name.md).
- **Checks that need a Mac run on a Mac of ours,** because the free ones of GitHub were nearly always taken.
