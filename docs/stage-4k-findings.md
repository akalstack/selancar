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
