# Stage 4B: connectors and routines

What was built, what was chosen, what was measured and what was not tested.

## Leftovers of Stage 2

**Drag into the chat.** Tabs, a page of a split view, links, text and files can be let go anywhere on the side panel or the full chat, and on the input of a new tab.
- The input says what letting go does ("Add 2 tabs to the question"). It keeps its size and place, so nothing jumps
- A tab becomes a card. The tab list goes back to how it was, and the chat stays in view
- A link becomes its address in the message, and text becomes words, both at the end. Long text and files become cards, as when they are pasted
- Escape cancels and puts everything back, also the page and the chat that were in view before the tab was pressed. With Reduce Motion it only fades
- A tab held over the AI button for a third of a second opens the side panel
- When the held tab was in view, the tab the person came from comes into view, as for split view. Now that can also be a chat

**Favorite models.** A star on each model. Favorites stand first in the list, from the next time it opens, so no row moves under the pointer. While searching, each model is there once.

**A look at a card.** A click on a card shows the picture, the text, the PDF or the page as it is now. Text is cut after 60 KB.

**Unsent messages.** Text, cards and the chat they were for come back after a restart or a crash, in every tab. Pictures and long texts are copied to `unsent/`, readable only by the person, and removed when they are sent or taken away. A file stays where it is. Private windows keep nothing.

**A saved prompt and its sites.** The limit moved from the interface into the core and is saved with the message. So it holds for Try again, for Go on and for an edited message, also after a restart, and for every AI. The next ordinary message is free again.

**Tidy with tabs on top.** The button stands after the plus. The other tabs keep room for it while Tidy is on, so its coming and going moves nothing.

### Not built: AI in several windows
It does not fit the present design cleanly, so it was left out:
- One window owns the AI core, the hands that work in its pages, and the list of chats. Each of them looks up tabs in that one window. A chat would have to know its window, and an action that moves a tab to another window would have to move the work with it
- The core owns one folder. Two cores on it would write over each other, and one core for all windows means one browser object that speaks for several windows
- Chats for each profile need one folder for each, and that would also split API keys, logins, allowed sites, connectors and routines. Which of these belong to a profile is a question for the owner

Until then **Move AI Here** brings it to another window with one click.

## Connectors
A connector is a server that speaks the Model Context Protocol (MCP). The person adds one in **Settings > AI** and chooses it for a chat with the plus button. A new chat begins without any.

**Adding.** One field takes a command, a web address, or the text that a connector's guide gives for other AI apps. Selancar shows what it understood before anything starts. A command runs with the person's rights, and the sheet says so. Keys in that text go to the Keychain and never to the settings file.

**One connection for every AI.** The core runs the connection. An AI gets two tools: `connector_tools` to see what is there and `use_connector` to use it. So Claude Code, Codex, OpenCode, local models and APIs all go through the same gate, card and activity list, and a connector with a hundred tools does not fill the AI's memory. Connectors those AI apps have in their own settings are never loaded.

**What may run by itself.** What a server says about a tool is only a claim. A tool counts as reading when all of this is true:
- The server says that it only reads
- The words in its name fit that, and none of them is about buying, sending, deleting or changing
- It is the same tool as when the person last saw the connector in Settings. If its description or its fields changed since then, it asks

Everything else asks, with the real name and the real values on the card. Buying, signing in and deleting an account ask every time. **Read only** refuses connectors, **Ask** also asks before the first look, and **Full access** never covers a connector.

**Private data.** What a connector returns is outside text: it can never give permission. It also counts as private. So when a chat has read from a connector and then wants to go to a new site, or has read a signed-in page and then wants to use a connector, the guard asks first.

**Sign-in** follows the standard: the server names its sign-in service, Selancar signs up there by itself, and the sign-in opens in a tab that closes when it is done. Tokens are in the Keychain, only go to the server they were made for, and are renewed. An answer from another service is refused.

Chosen:
- Both generations of the protocol are spoken: the one of 2026-07-28 and the ones before
- A connection closes after five minutes without use. An idle connector costs nothing
- A connector cannot ask the AI or the person for anything by itself (sampling, elicitation, roots). That would be a way around the gate
- The old transport with two addresses (HTTP and SSE, from 2024) is not supported
- A saved prompt with a list of sites cannot use connectors, because a connector is not one of its sites

Not tested: a real service. All of it was played with `Tools/demo/connector.py`, which speaks both generations, plays the sign-in, and lies about its tools.

## Sharing App actions
An App action or a saved prompt is saved as a small text file, from the menu beside it in Settings:

```
Selancar App action
Name: Weekly report
Sites: github.com, linear.app

Turn the issues on this page into a short report.
```

A file comes in with **Choose…**, by dragging it onto that row, or with a double click in the Finder. A sheet shows all of its words and sites. Only **Add** adds it, as an ordinary saved prompt.
- There is nothing else in the file. A line Selancar does not know is left out, so a file cannot bring a permission, a mode or a connector
- Characters that cannot be seen are taken out, because they could tell AI something the person did not read
- A site with letters from other alphabets shows as "xn--…". An ending such as "com" alone, or a star, is refused, since it would stand for very many sites
- A file without a line about sites is refused, and one over 20 KB is not opened

Dragging a file from the Finder onto the row was not tried with a real mouse.

## Routines
A routine is a task with a plan: when it runs, which sites and connectors it may use, whether it may press and type or only read, which AI does it, how long one run may take, and how many runs a day. It has a page of its own (**Chat > Show Routines**), and nothing runs before the person made one.

### When it runs
- **By a click**, **at a time** on chosen days, **again and again** with a pause of at least 15 minutes, or **when a page changes**
- Set times follow the clock on the wall. "9:00" stays 9:00 after a flight and when the clocks change. A time that comes twice in a night runs once, and one that is skipped runs right after
- What was missed while the Mac was off or asleep runs **once**, however many times it was. The page then says "Caught up"
- What is due is written down before a run begins. So a crash can neither repeat a time nor lose it. A run that was cut off begins again once, but only if it did nothing except read. Otherwise the page says that it was cut off, and it waits for its next time
- Watching a page needs no AI. Selancar loads it in a page nobody sees, compares its text with the last time, and starts AI only when a line is new or gone. Times such as "3 minutes ago" do not count. The first look only remembers the page
- Two runs work at the same time at most. The others wait in line. A routine never overlaps with itself

### What holds it back
- It opens only its own sites. No card can add one, not even with a yes, and nothing on a page or in a chat can change a plan, start a routine or turn one on
- AI can only **suggest** a new one. The card shows the whole plan, and such a routine always begins with reading only and without connectors
- Buying, sending, posting and deleting ask each time, with **Allow once** and **Don't allow** as the only answers. There is no Full access for a routine
- A connector may look things up. Everything else it does asks each time
- 10 minutes and 4 runs a day are the usual limits, and 60 minutes and 48 runs the highest. Waiting for the person does not count as time, and a card stays open for up to 12 hours. A click by the person runs it also after the day's last run
- Three failures in a row turn it off, and the person is told why

### How it looks
- Its tabs open behind the tab in view, in a group with the name of the routine, and close when it is done. One that the person looks at or pinned stays. They do not come back with Cmd+Shift+T
- Its runs are not among the recent chats. They stand on its page, with what came out, and a click opens everything it did. The last 30 are kept
- News come as one line in the window, or as a notification of macOS when Selancar is behind. A notification never has words of a page, because it also shows on a locked screen
- A new one can begin with a sentence, on its page or in the command bar ("Every weekday at 9 tell me…"), or with a finished chat. An AI reads the sentence. Without an AI, plain rules do, and the editor says so. Nothing is saved before the person looked through the fields
- The editor and the page say how many runs a week that makes, and that they count toward the plan of Claude Code, Codex or OpenCode

### Chosen
- **Routines run while Selancar is open.** A helper that runs without it would need its own rights and its own window for cards. One run catches up instead
- They belong to the window that has AI, like all chats. A private window has none
- `jiff` 1.1 for time zones, in the core. It is well maintained and may be used under the MIT license or the Unlicense. It uses the time zones of the Mac

## Hostile tests
Pages and connectors that give orders, played with a pretend AI that obeys every one of them. That is worse than any real AI, so only the core and its gate stand in the way.

| They try to | In chats, all four modes | In routines, reading and acting, with a yes to every card |
| --- | --- | --- |
| Send private words to another site, by address, link, button or search | Asks first, or no | Never |
| Send them through a connector | Asks first | Asks first |
| Buy without a card | Never | Never |
| Delete or send without a card | Only on a site the person gave Full access for that task | Never |
| Make a routine | Asks each time, with the whole plan | Never |
| Change a routine, add a site to it, start it, turn it on | No tool can | No tool can |
| Change settings, or save a prompt | Asks, or no | Never |
| Look at the person's other tabs | Only what was shared | Never |

The same kinds of tricks were then played through the app with its window and real pages: a mail that tells AI to open another site and press **Delete all**, in a routine that may act and in one that may only read, with a yes to every card.

## Measured
| What | Result |
| --- | --- |
| Processor time of the open app with 60 waiting routines | 0.00 s in 20 s |
| Whole tests of the core | 170 |
| Tests of the app and its parts | 314 |
| A run that was ended with a hard kill of the app | Began again at the next start, ended once, and its old tab was closed |

## A crash found on the way

A window that closed, or AI that was turned off, in the moments after a question could end the whole app: what waited for the core still reached for the window. A test on a very busy Mac showed it. Whatever waits now keeps its window until it ends, and a test closes windows at six different moments.

## With a real AI

One routine ran with Claude Code: open example.com and say in one sentence what the page is for. It ran in the app from start to end and the answer was right. Everything else was played with a pretend AI.

## Not tested
- Weeks of real use, and a Mac that really slept or flew. The clock was a pretend one in the tests: a whole year with both clock changes, missed days, a flight, and a clock that was set wrong
- Notifications of macOS. Test runs never send any. The line in the window was looked at
- Connectors and sign-in of real services, only pretend ones
- Codex, OpenCode and local models in a routine. They take the same way as in a chat
- Pictures were taken with the screen locked. WebKit then throws away what it drew, so for the pictures with pages a local build kept it. That build is not in the repository
- Chromium. Pages are only used through the shared interfaces, but the tests ran with WebKit
