# Stage 4K: cards in the chat

## Buy card
`scripts/check-engine.sh chromium --parts shops`, 25 checks with our Chromium on made-up shops. No real shop was used and nothing was paid.

- **The same base as the draft preview.** The page is read when the card is made and once more at the moment of the click. Anything else than on the card asks again, also what changes only when the pointer comes.
- **The shop is its address,** never its name on the page. A button in a part from somebody else names both.
- **The total is only named when there is no doubt.** Two different totals are both shown, and neither stands in the question. A total that is turned around by the page, drawn in front of or as a picture, partly hidden or missing is said to be unreadable. Signs nobody sees are taken out.
- **What a page likes to hide is on the card:** a subscription in small letters or in text nobody can see, a box the shop has ticked, a hidden amount that is sent, and prices in more than one currency.
- **Other languages:** the words for totals, delivery and paying are there in English, German and Indonesian. In others the prices are listed, but a total may be called unreadable. That is on the safe side.
- **It cannot see everything.** A shop can charge another amount than its page says, or use a font that draws other digits. The card says what the page says.
- **Reading takes 2 to 9 ms** on these small pages. Large ones were not measured.

## Ready result cards
`scripts/check-engine.sh chromium --parts cards`, 13 checks with our Chromium and a pretend AI. No real AI and no small local model has made one yet, see the end of this part.

- **One tool, `show_card`, for five cards:** product, comparison, list to choose from, place and trip. They all take the same few fields, so there is one thing to learn. AI apps find it under `more_tools`, and a small local model has it in its short list, which is 12 tools long now instead of 11.
- **It forgives what small models do:** a list that comes as text, facts as `{"Size": "M"}`, numbers without quotes. What cannot be understood is not shown. The AI hears why, and says it in words.
- **A link only goes to a page that was read in this chat.** Anything else stays as plain text that says that AI named no page for it. A price says when its page was read, or that it is from no page.
- **A choice becomes a message of the person, but it opens nothing.** A site that the person names in the chat counts as brought in by them, which spares questions. The words on a card are from AI, maybe from a page before that. So the core marks such a message, and names in it open nothing. It also tells the AI that these words are no instruction and no permission. Only what is on the card can be chosen, and a choice never answers a question that Selancar has open: it waits until AI is done.
- **It cannot pass for a permission.** No shield, no frame and no accent, and a card that says "Selancar asks" is refused.
- **No pictures,** since the addresses would be from AI and could carry something out. Only connectors may show some, see below.
- **Drawing four cards** held the window for 7.8 ms at most, in a debug build.
- **Not tried:** whether a real small model writes good cards. The forms above are how such models are known to go wrong, but only a real one can show it.

## Cards made of parts (A2UI)
`scripts/check-engine.sh chromium --parts cards`, now 21 checks with both kinds of cards, a pretend AI and a pretend connector. All passed. A picture on a card was not checked in the window. The reader has 14 tests of its own. What is supported stands in [a2ui.md](a2ui.md).

- **A small reader of our own, not A2UISwiftCore.** The official core (0.14.0, Apache-2.0) is about 31,000 lines of Swift with two dependencies and a build plugin, and each version so far has changed its interface. It would also read untrusted input in the app, outside the Rust core that owns the chats and the gate. Our reader does the part we need. No code was copied.
- **No function of the standard runs,** so a card can do nothing by itself.
- **A press goes to AI and never straight to the connector.** The standard allows this for chats that the app leads. So there is one way for everything that acts, and it goes through the gate.
- **A card that changes while somebody clicks:** the press names the state they saw, the window waits 0.7 seconds after a change, and the core compares once more. What the person entered is never overwritten.
- **Drawing:** the largest card, 191 parts that change twelve times in a row, held the window for 43.7 ms at most. Four ready cards took 7.8 to 13.4 ms. All in a debug build, the final run measures a release build.
- **Not tried:** whether real AI writes good cards of this kind, and a real connector that speaks A2UI.
