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

## Peek
`scripts/check-engine.sh chromium --parts peek`, 31 checks with our Chromium.

- **The page decides first.** A click with Shift goes to the page as always. Only when the page leaves it alone and Chromium would open a window of its own, that wish comes to Selancar as a look. So a page that uses Shift itself, such as a list or a map, keeps working.
- **It is a real tab for the engine from the start,** opened by the page below, with its sign-in and with the page it came from. Keeping it only gives it a place in the list. The time at which the page began was the same before and after, and typed text was still there.
- **Nothing typed gets lost.** Closing asks. Where there is nobody to ask, because another look comes or the tab below closes, the page becomes a tab behind.
- **It waits with its tab.** Another tab shows nothing of it, and going back shows it again.
- **Its address is always in view,** in letters no theme can change, and with "Not secure" where that is so. Questions of its site, passwords and downloads work as in a tab, and stand over the panel.
- **Not where AI works,** from the menu of a right click, or for forms.
- **A pinned tab that is no App** now also opens links to other sites this way. Before, only Apps did.
- **Movement:** the panel is laid out once, and only its layer grows from where the link was pressed. Closed on the way, it goes back from where it is. With keys, and with Reduce Motion, nothing travels. The longest hold of the interface was 27 ms while it opens, in a debug build.
- **A firm press** asks the page which link is there, and lets go outside the link, so that it is no click as well. The search for the link was tried. The press itself needs a real trackpad and stands in [DEFERRED](DEFERRED.md).

## Small window
`scripts/check-engine.sh chromium --parts links`, 18 checks with our Chromium. The link comes as the same event macOS sends for a click in another app, sent by Selancar to itself. The default browser of this Mac was not changed.

- **A window like the others below its toolbar,** so finding, passwords and questions of a site work. It has no tabs, no AI and no sidebar.
- **Open as Tab** moves the running page. The time at which the page began was the same before and after, and typed text was still there. The page grows from where the small window showed it, and its tab is lit for a moment.
- **What its page opens** goes to the tabs of the other window, because this one has no list.
- **Another profile loads the page again,** since its sign-ins are others.
- **Several links at once,** and files, open as tabs: one window for each would be a flood.
- **Not kept.** When only small windows are left, the tabs of the last real window are what the next start brings back.

## Translate a page
`scripts/check-engine.sh chromium --parts translate`, 34 checks with our Chromium and the real translation of this Mac, on made-up pages in German and Indonesian.

- **On this Mac.** Apple writes that this translation works on the device, and that it may count the use of it with the two languages, but never with the text ([TranslationSession](https://developer.apple.com/documentation/translation/translationsession)). The language of a page is found with macOS too. Chromium's translate service is not used.
- **What each macOS can do:** before 15 nothing, so only an AI is offered. From 15 on through a view in the window, which also asks before it loads a language. From 26 on directly. From 26.4 on there are two models, a careful and a quick one. An app that names none gets the quick one also where only the careful one is loaded, so Selancar asks for what is there. Indonesian is among them, in both directions.
- **It is not quick.** The careful model needs about one second for a paragraph of two sentences, and more questions at the same time do not make it quicker. A long article of 80 paragraphs would take over a minute. So Selancar begins with what is in view, then goes a little further, and waits for scrolling. The first words were there after 3.4 s, the ones in view after 5.3 s. The quick model was not loaded on this Mac and could not be measured.
- **Links in a sentence** travel as marks. Between German, English and Indonesian they came back right in all 24 sentences of a trial and in all but one of the check. Into Japanese half of them lost a mark. Such a sentence is translated in pieces, which keeps the link on the right words but reads worse: "syarat layanan dan kebijakan privasi kami" became "service terms and conditions and privacy policy us".
- **Quality:** good enough to understand a page, and most sentences read well. Mistakes that were seen: fresh mackerel ("ikan kembung") became "bloated fish" once and "cucumber" another time, and "Makrelen" became "cod". Names of food, animals and tools are the weak place. The card therefore always offers an AI, if there is one.
- **Nothing of a translation can become part of the page.** Only the words of text that is already there change, so a page or an answer with code in it shows it as text.
- **The original comes back letter for letter,** compared over the whole page, also when it is stopped in the middle.
- **An AI gets the text only from a click** that names it, and only for that page. **Always** and the next pages of a site work with macOS alone.
- **Not translated:** frames of other sites inside of a page, pictures, the title of the tab, and hints in empty fields.
- **Movement:** each text fades in its place. The reading position moved by 0 points. The longest hold of the interface was 21 ms in a debug build.

## Floating video
It was built with Stage 4V and is on main, with the rules of the plan: only with sound, never for ads beside a text or tabs of AI, one switch, and closed stays closed. Its window is Chromium's own.
