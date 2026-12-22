# Stage 3 findings

Stage 3 is the public Mac beta. **Part 3A** is everything that needs no account, no money and no publishing. Written on 23 December 2026.

**In short:** import from Safari, Firefox, Arc and Dia, updates that install themselves, a release script, the website, and the guides are done. A made-up new person can set up Selancar, bring their things from Arc, browse, get an update and find everything again. **Nothing is published.** **Not proven yet:** import from real browsers, real signing and notarization, and an Intel Mac. **Still open in this stage:** measuring the motion again.

## What was built

| Part | Result |
| --- | --- |
| Import | Safari, Firefox, Arc, Dia and Zen, in the same screens as Chrome. Passwords are never read |
| Updates | [Sparkle](https://sparkle-project.org) 2.11.0 with our own quiet interface. Off in every build without a feed address |
| Releasing | `make release` practices all of it without an account. The real run signs, notarizes, and never uploads |
| Website | Two pages in `website/`, without scripts, cookies or other servers. Not online |
| Guides | [CONTRIBUTING](../CONTRIBUTING.md), [releasing](releasing.md) with a checklist, a [draft agreement](contributor-agreement-draft.md) for the lawyer, and a draft privacy page |

## Import: choices made

| Choice | Why |
| --- | --- |
| Favorites of Arc and essentials of Zen become Apps. A space becomes a group, the first one open and the others folded | The closest thing Selancar has. Setup says so, because the words differ |
| With only one space, its pinned tabs are pinned here, without a group | One group around everything says nothing |
| Folders of Arc come as bookmarks | Groups cannot hold groups |
| Safari needs no permission: it exports a file, and Selancar reads that. With Full Disk Access it also brings open tabs and tab groups | macOS keeps Safari's files closed to other apps. Asking for the whole disk just for this would be too much |
| The file from Safari also holds passwords. Selancar does not open that part, and offers to move the file to the Trash | A file with readable passwords should not stay in Downloads |
| Tabs of Safari's private windows are never read | They were private |
| The sidebar of Dia is not read. Pinned and open tabs come from other files | Dia encrypts it with a secret from the Keychain, and that is not ours to open |

**Tested** with made-up browsers from `Tools/demo/browsers.py`, unit tests, damaged files, and Apple's own LZ4 against ours. **Not tested** with a real profile of any browser. The formats of Arc, Dia and Safari's open tabs are not documented and can change any day. What cannot be read is said in words, and the rest still comes.

## Updates: what was tried

`scripts/try-update.sh` runs a test app with a name of its own against a server on this Mac, in about a minute.

| Tried | Result |
| --- | --- |
| Version A finds B by itself, and becomes it at the restart | Works. Both tabs are back, although it normally starts with a new tab |
| Only quitting | B is there the next time. It does not open by itself |
| Automatic updates off | Not one request. "Check now" still works |
| One changed file | Refused before unpacking. Settings says that it was not genuine |
| A feed signed with another key | Refused |
| The download breaks off, or the app is killed in the middle | A stays whole, and the next try works |
| Only a little changed | The small update is loaded, not the whole app |
| **With our Chromium inside** (593 MB) | The first two rows work as well. It needed the bridge files the Chromium part had not finished yet |

- **What the question for updates carries:** the version of Selancar and of Sparkle. No language, no kind of Mac, no number that stays the same.
- **Not tested:** a real certificate, a real address, an app opened straight from the dmg, and a Mac with several users.
- With the screen locked, the sign in the toolbar was only seen in pictures, not used by hand.

Numbers for the size and time of a release are in [releasing.md](releasing.md#what-changes-with-chromium).

## The first day of a new person

`scripts/try-update.sh <folder> --first-day` starts with nothing, goes through setup, imports from a made-up Arc, opens a page, updates, and starts again. The pictures were looked at step by step.

| What was in the way | Now |
| --- | --- |
| "Passwords come later" could mean later in this setup | "Passwords cannot be brought along yet" |
| After importing from Arc, nothing said where favorites and spaces went | Setup says that favorites are Apps and spaces are groups |
| The small picture in setup showed four Apps when two came | It shows the ones that came |
| On a new tab, the sign for an update pushed the back button into the sidebar | The buttons get their room at once. The first download had the same fault |
| A fresh copy of the code did not build: the first step wanted a file that the second one makes | Fixed, and tried in a fresh copy: ready in one minute on this Mac, with the AI core already built |
| The code only built in a folder called "selancar" | Any name works |

This was one agent with made-up data. **Two or three real people who never saw Selancar** should do the same before the beta.

## Website

- Every picture is the real app, taken with `scripts/site-pictures.sh`. This Mac's screen is not a Retina screen, so they are a little soft on one that is. Take them again on a Retina screen before it goes online.
- Looked at in light and dark, at 1280, 390 and 375 points wide, and with the Tab key. The only movement is the logo settling, and it stays still with Reduce Motion (in the code, not checked with the system setting).
- Text and links pass without a mouse. Nobody listened to it with VoiceOver.
- It says what does not work: no download, WebKit for now, no passwords, extensions or notifications.

## Seen on the way

- With Chromium, the frame around a tab that shows the keyboard can stay on the tab before the one in view. It belongs to the Chromium part.
- SwiftPM looks for a GitHub login in the Keychain when it loads a package. All our commands turn that off.
