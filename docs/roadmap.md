# Roadmap

What is open, and what may come. No dates: Nua is young, and this changes. What is out is in the [changelog](../CHANGELOG.md), and why things are as they are in [decisions.md](decisions.md).

## Next

- **What people report** after the first beta versions
- **Trying what needs real things,** see [below](#not-tried-yet). You can help with each of these
- **A repository of its own for the Gallery,** so others can offer skills, apps, macros and themes
- **Faster updates of Chromium.** A build machine with more memory, which also allows the last step of optimizing
- **An agreement for contributors,** so code from outside can come in

## Waiting for others

| What | For whom |
| --- | --- |
| Apple Passwords | [Apple has to add Nua](https://github.com/apple/password-manager-resources/issues/2003) to the browsers that may use it |
| Passkeys from Apple Passwords | A permission of Apple for browsers |
| Netflix and other protected video in every tab (Widevine) | A contract with a partner of Google, and its check |
| Sign-in to GitHub, Google, Slack, Asana, HubSpot, Canva, Figma, Dropbox and Zoom as apps | Each has to register or review Nua first. Some also want a secret, which an app on a Mac cannot keep. Until then AI uses their websites, and GitHub takes a key |
| Suggestions from Google | Google does not open them to other browsers |

## Later

- Intel Macs. Then Windows, and then Linux
- **A phone app** as a companion: send a tab either way, start a task on the computer, follow it and answer its questions. End-to-end encrypted. AI runs on the computer
- **Nua Sync:** bookmarks, history, pinned tabs, groups and settings between your devices, end-to-end encrypted, optional and with a key only you have
- Routines while the computer is off
- Themes from the Chrome Web Store, and moving backgrounds
- More languages. [Adding one](languages.md) is a single file
- A text size of their own for chats
- The website in Indonesian

## Known limits

- Notifications of websites only arrive while Nua runs
- AirPlay does not work where a site hands its video over in pieces, as most large sites do. YouTube has a way of its own in the View menu
- A SOCKS5 proxy with a password does not work, because Chromium cannot sign in there
- H.264 with 10 bits or full color does not play
- Install as App makes Chromium's own window, without AI and without our toolbar
- When a site puts a menu of choices inside its label, the card that asks before sending shows all the choices as the name of the field. The value is right
- On macOS 27, SwiftUI can crash while a text field comes in and something asks for its name. Seen once in about 40 test runs, inside Apple's code
- What AI may misread is under [Known limits](ai-core.md#known-limits) of the AI core

**Import**

- The files of Arc, Dia, and Safari's open tabs are not documented and can change any day. What cannot be read is named, and the rest still comes.
- The sidebar of Dia is not read, because Dia locks it with a secret of its own.
- **Safari gives its sign-ins to nobody.** Passwords come from the file that Safari exports.
- **Some sign-ins do not come along.** Chrome ties some to a key in the chip of the Mac. When Nua cannot read which ones, no sign-in comes at all. Other sites look at more than a cookie.
- After an import, signing out in one browser can also end the sign-in in the other.
- An import stops at 3,000 cookies, and at 150 of one site. Chromium keeps 3,300 and then throws away the oldest, which could be the person's own.
- Keys and values are overwritten in memory after use. What Chromium and Swift made of them in between is not.

**Translation**

- It needs macOS 15. Before that only an AI can translate.
- The careful model of macOS took about one second for a paragraph, and several at once were not quicker. So Nua translates what is in view first.
- Into languages with another order of words, links in a sentence can lose their place. Nua then translates the sentence in pieces. The links are right, but it reads worse. Into Japanese this was about every second one.
- Frames of other sites, pictures, the title of the tab and hints in empty fields stay as they are.

**Files and other programs**

- A program that runs as the same person can change the files of a browser's profile. That is so in every browser. The keys of passkeys are not among these files.
- An exported CSV of passwords can be read by everybody who opens it. Nua cannot reach copies that a backup or a synced folder made.

**With WebKit instead of our Chromium**

- No notifications of websites, because WebKit offers them only to Safari.
- No extensions.
- AI cannot see into frames of other sites, and a few sites refuse its clicks.
- Muting a tab uses a part of WebKit that is not public. If it goes away, the switch does nothing.

## Not tried yet

Tests use made-up pages and pretend devices. These need a person, an account or a thing to plug in. If you try one, [tell us](https://github.com/akalstack/nua/issues) how it went, also when it just worked.

- **Your sites:** see the list in [everyday-sites.md](everyday-sites.md)
- **AirPlay and Google Cast** with a real TV
- **Notifications:** one that shows on the screen and is clicked, with Nua in front, behind another app, and with every window closed
- **VoiceOver** for ten minutes: tabs, a chat with a card, Settings. Tests check what it is told, nobody has listened yet
- **Japanese or Chinese input,** and dictation, in the address bar, a new tab and a chat
- **A screen with 120 Hz,** a second screen with another scale, and a firm press on a trackpad
- **Codex, OpenCode, Muse, Grok Build and Antigravity** with a real account and a longer task, and local models with Ollama or LM Studio
- **Connectors** with a real account. Most were only tried with pretend ones
- **Bitwarden** with a real vault, 1Password, and the extensions of ChatGPT and Claude when signed in
- **Import** from a browser with years of history
- **Routines** that run for two weeks, with the Mac asleep at night
- **macOS 15,** and macOS 26 before 26.4, where translation works in another way
- **Indonesian** for a day. The least sure words are at the end of [languages.md](languages.md)
