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
