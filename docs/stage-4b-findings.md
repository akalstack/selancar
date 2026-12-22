# Stage 4B: connectors and routines

What was built, what was chosen, what was measured and what was not tested. Work in progress.

## Leftovers of Stage 2

**Drag into the chat.** Tabs, a page of a split view, links, text and files can be let go anywhere on the side panel or the full chat, and on the input of a new tab.
- The input says what letting go does ("Add 2 tabs to the question"). It keeps its size and place, so nothing jumps
- A tab becomes a card. The tab list goes back to how it was, and the chat stays in view
- A link becomes its address in the message, and text becomes words, both at the end. Long text and files become cards, as when they are pasted
- Escape cancels and puts everything back. With Reduce Motion it only fades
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
