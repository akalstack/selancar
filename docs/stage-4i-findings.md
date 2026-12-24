# Stage 4I: draft preview, Peek, small windows and translation
Built and tried from 2026-12-25 on with our Chromium 160 on an M4, on pages that this Mac serves itself. Floating video was done with [Stage 4V](stage-4r-findings.md).

## Draft preview
`scripts/check-engine.sh chromium --parts drafts`, 16 checks, and hostile tests in the core.

- **Where it comes from:** the page is read when the card opens, once more after the yes, and a last time in the page at the moment of the click. Any difference brings the card back. Tried with a page that puts another address in when the pointer comes: nothing was sent.
- **When:** sending, posting, personal data, and a last button that nobody can name, such as **Save** in a calendar. Buying gets its own card in Stage 4K.
- **No "Allow for this task" on it,** because one yes is for one letter. Full access still sends without asking, which is what it is for.
- **What the page hides is on it:** a hidden field with an address, a box that is transparent, folded, cut off or outside the page, and words of size zero inside the text. Other hidden values are only counted, because every form has some.
- **What cannot be read is named:** frames of other sites, drawings, closed parts, the rest of a text above 20,000 letters, and a missing sender or receiver.
- **AI never gets it.** The words go from the page to the card, and are not kept in the chat.
- **"Sent"** stands on the folded card only when the click went through.

A page can still send something that stands nowhere on it, because its own script decides. No browser can see that before it happens. The card says what the page shows and holds.
