# Stage 2 findings

Stage 2 connects the real AI to the browser. How the AI core works is in [ai-core.md](ai-core.md). This page is about the app around it. Written on 23 December 2026.

**In short:** AI reads pages, opens and compares them, clicks, types and fills in forms, sorts tabs, and runs saved prompts on common web apps, with the temporary WebKit engine. A card asks before anything that matters. **Real AI:** Claude Code did small real tasks. Codex and OpenCode are connected and pass with a pretend model, but have not answered a real task yet. **Not proven yet:** the prompts on the real Gmail, Notion and so on, VoiceOver by ear, and how it feels in the hand.

## What works with which AI

| AI | In the app |
| --- | --- |
| Claude Code | Works. With its default model it filled in a form in 3 seconds and did not send it. With Haiku it summarized a mail with hidden orders in it, said that it ignored them, and wrote a reply without sending it. It also sorted 10 tabs into 2 sensible groups |
| Codex | Found, with its login, models and usage. The plan's limit is used up until 2027-01-05, and the app says so |
| OpenCode | Found, with its models. A free model gave no answer within 27 seconds, so no real answer was seen |
| Local models and APIs | Everything was tested against a pretend service on this Mac that speaks the OpenAI dialect. Not tried with a real key or a real local model |

## Choices made

The owner asked not to be asked. These were chosen, and all of them are easy to change.

| Choice | Why |
| --- | --- |
| A chat beside a page works in the background, in tabs of its own group. A chat from the new tab is watched | Beside a page the person is reading. From a new tab there is nothing else to look at |
| One status line that changes in place, and finished steps fold into one line | Calm, and nothing jumps |
| Settings can only take a permission away. Giving one happens on a card, for a site that is really there | Nobody can be talked into opening everything beforehand |
| Full access asks for its sites first and starts with none allowed by itself | It is the only mode that does not ask about sending or deleting |
| Tidy only gives AI titles and names of sites, with the AI's lowest effort, and waits a minute at most. Then it groups by site | A tidy button must always do something, and quickly |
| Tidy does not touch groups, pinned tabs, Apps or split views | The person made those |
| Tidying new tabs by itself is off | Tabs that move without being asked are a surprise |
| While a saved prompt for some sites runs, AI cannot go to other sites, tabs or settings. The next question lifts that | "Summarize unread mail" has no business elsewhere |
| Ready prompts end in a draft, never in sending | The person sends |
| AI cannot change shortcuts, and cannot see passwords or cards | Neither is needed for a task |
| 127.0.0.1 counts as the home network | It is where other programs of this Mac listen |
| The prepared demo is only for development and setup, never an AI to choose | It would look like a real answer |

## What an engine must support

AI needs two small interfaces, both in [PageActions.swift](../Sources/SelancarEngine/PageActions.swift). Everything else, such as how a page is read and how a button is pressed, is in `PageScript` and the same for every engine. An engine without them still browses, and AI can only open pages.

**`PageActions`**
- `run`: runs Selancar's own script in the page, in a world that the page's scripts cannot see or change. It may wait
- `documentURL` and `previousURL`: the address that is really there, not one still loading, and where Back leads
- `cookies`: names only, never values. Used to guess whether the person is signed in
- `guardian`: asked before the page leaves

**`PageGuardian`**, which may take as long as a person needs to answer:
- `mayOpen` before a navigation, `mayDownload` before a download
- `asks` for a question of the page, `says` for a message of the page

**No script may run while a page waits in its own question.** The page stands still until the answer, so a script would wait for the answer and the answer for the script. The app keeps track of this in `PageWatch.isStanding`.

**Chromium does not have these two interfaces yet**, so AI cannot read or use its pages. That is the next step for its bridge, and [its findings](stage-0b-findings.md) already show clicks and keys that go straight to a page. It should also read frames from other sites, which WebKit's scripts cannot see. Clicks in WebKit are made by a script, and a few sites refuse those.

## What was tested

- 270 Swift tests, 63 of them in a real window, and 120 in the core. 22 of the window tests go through the whole app with a pretend AI service
- **The gate through the real app:** buying, sending, deleting, a question of the page itself, passwords, carrying text to another site, and each mode
- **Hostile pages:** the core plays 30 of them against an AI that obeys every one, in all modes. The app plays a selection
- **AI off:** no commands, menus, buttons or running programs are left
- **Stop and take over** in the middle of a step, a lost connection, and a very long chat
- **A crash:** the app was ended by force with Claude Code, Codex and OpenCode running. Before, OpenCode ran on without end. Now a small guard ends them within a second
- Both themes, a window of 760 by 560 points, and the keyboard

## Not proven, and known limits

- App actions were only tried on local test pages, since the real sites need the owner's accounts
- Movements were only seen in recordings, because the screen was locked
- Nobody has listened with VoiceOver. Labels are there
- Undo for something AI did lasts until Selancar quits
- After a restart, **Try again** on a saved prompt no longer holds it to its sites. The gate still asks before anything that matters
- The first time the list of models opens, it takes some seconds until all are there
- Not built: dragging tabs, links or text into the chat, favorite models first, a preview of attached cards, and keeping an unsent message over a restart
- With tabs on top, Tidy is only in the menu and the command bar
