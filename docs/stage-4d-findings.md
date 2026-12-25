# Stage 4D: skills, the Gallery, and more tools for AI and people

What was built, what was chosen, what was measured and what was not tested. The plan is [section 2](PLAN.md#skills): Skills, Gallery, Tools for AI and people, Your own notes folder.

## Skills

- **A skill is a folder** with a `SKILL.md`, in the open [Agent Skills](https://agentskills.io/specification.md) format, in `AI/skills`. Our own facts (title, sites, maker, version) are in its `metadata`, so other AI apps read the folder as it is, and theirs work here.
- **All profiles share them,** as they shared saved prompts and App actions before. A private window gets a copy, which goes away with it.
- **Every AI gets the same:** names and descriptions of the skills that fit, and the text of one only when it is needed. A line in the chat says which skill was used, whoever chose it.
- **Started by the person,** a skill with sites keeps the whole task on them. Its site is told to the AI only after a page of that site was read, so a skill says nothing about where the person goes.
- **An AI can only suggest** a new or changed skill. The card shows old and new side by side. Earlier versions stay and can come back.
- **Scripts never run.** They are left out when a folder is added, and the person is told. So are links that lead out of the folder, and characters nobody can see. A name that looks like another one is pointed out.
- **Skills of other AI apps** are not loaded by themselves. **Add from a Folder** takes one that the person chose. A `.zip` is not read: macOS unpacks it with a double click.

**Moving saved prompts and App actions.** All of them become skills. The old ones only go when every skill is there. The core knows which ones it has already, so after a crash or with a full disk the move begins again and makes nothing twice. A copy of the old ones stays for 30 days.

**Dia,** which the owner named as an example, says nothing usable about its Skills in public beyond that they start with `/`. That and the site suggestions are the only things in common.

## Tools for AI and people

| Tool | In the core | Asks | Undo |
| --- | --- | --- | --- |
| Ask | `ask_person` | It is the question itself | No |
| Your turn | `your_turn` | Always the person's own **Done** | No |
| Private entry | `private_entry` | Always the person's own field | No |
| Set up a connector | `set_up_connector` | Always | No. It is removed in Settings |
| Remember | `remember` | When something other than the person's words is in the chat, and for every change | Yes |
| Find in past chats | `find_chats` | No. What it finds counts as private | No |
| Collect into a table | `collect` | No, it is only shown | No |
| Save a result | `save_result` | In **Ask before acting**. In Auto it is saved, with a line in the chat | To the Trash |
| Read a download | `read_download` | Once for a file the person did not mention | No |
| Tell me when it is done | `tell_when_done` | No | No |
| Remind me | `remind` | Always | Yes |
| What is wrong with this page | `page_problems` | No, it only reads | No |
| Notes | `find_notes`, `read_note`, `save_note` | Saving asks always, with the difference | Yes |

Without AI there is also a way to each: **What Is Wrong with This Page** in the menu and the command bar, the memory page in Settings, a routine that runs **Once** and only reminds, copying and saving any table.

**A card cannot be imitated.** What Selancar asks has a frame in the accent color, a shield and the words "Selancar asks". What the AI asks looks different and says "AI asks". Text of a page or an AI is shown inside both only as text, clipped and without invisible characters. Cards stand in the app's own view, so nothing in a page can draw over them or press them.

### What nobody but the person sees
- **While it is the person's turn,** no chat reads the tab, takes a picture of it or does anything in it. Not the one that asked, and no other.
- **Afterwards,** what was typed is hidden from every look: in fields, in the text of the page, in addresses and in pictures. Also on the pages that come after it, when a site says "Welcome, …" or puts the words into its address.
- **What was typed stays in memory** until the tab closes, only so that it can be hidden. It is never written down.
- **A private entry** goes from the card into the page's field. The card names the site, and warns when the person did not bring it into the chat. If the page went to another site meanwhile, nothing is filled in.
- **Proven in the real app** by `PersonTests`: made-up secrets are typed into a page, and then looked for in everything the AI got, in every file of the profile, in the log, and with text recognition in the pictures.

**Known limits:** a typed word shorter than four letters is not hidden when the page repeats it, because half of the page would go too. An address with a typed word in it is cut down to its site.

### Memory
One Markdown file for each profile, one line for each memory, in the folder of the profile. **Show in Finder** leads to it, and changes from another app count. A new memory reaches the next chat. One that was changed or forgotten is gone from running chats at once. When a web page, a skill, a connector, a file or the person's notes are in the chat, remembering asks first and shows the exact words.

### Your own notes folder
- Off until a folder is chosen. The home folder and everything above it are refused.
- The search runs on this Mac. Hidden files, links that lead out and everything but Markdown and text are never touched.
- After a note was read, typing into a site and opening an address with something in it asks, once for each site in a task, in every mode.
- Saving shows the difference, and only writes over exactly what was shown. There is no way to delete or move a note.
- A routine reads notes only when that is on for it. Private windows never do.
- Disconnecting the folder or removing the profile leaves the person's files as they are.
- **For Stage 4E:** a note must not start a macro either. `core/tests/it/tricks.rs` is the place to try it.
- **For Stage 4G:** other AI apps that use Selancar must not get `find_notes`, `read_note` or `save_note`.

## What is sent to the AI

Rare tools wait in groups. The AI sees their names and gets their description when it needs them.

| Size of all tool descriptions | Bytes |
| --- | --- |
| Before Stage 4D | 9,237 |
| Now, with twice as many tools | 8,768 |
| If all were sent at once | 16,665 |

Small local models get a list of at most 11 tools.

## The Gallery

- **A plain folder,** `gallery/`, and one list made from it by `scripts/gallery.py`, which refuses hidden characters, look-alike names, scripts, broken sites, and a change without a new version. `make check` runs it.
- **The list holds the whole text of each entry.** What is read before adding is what is added.
- **It comes with the app:** 24 skills, of which 18 are there from the start, and 10 connectors. Of the skills, 12 are for any page. The other 12 are the former App actions.
- **Switched off online.** `SelancarGalleryAddress` and `SelancarGalleryKey` in Info.plist are empty, and then no request is made. `--gallery <address> --gallery-key <key>` is for practice.
- **Signed** with Ed25519. `scripts/gallery.py --sign <key file>` writes `gallery.json.sig`. A list with a wrong signature, or with a lower number than the one that is there, is thrown away and the old one stays.
- **An update** of something that was added shows old and new text before anything changes. What the person changed themselves is never replaced without a look.
- **Not reviewed** stands on everything that comes from elsewhere.

**The 12 skills were tried** on made-up pages with Claude Code (Sonnet), without tools. All did what they say: it found the fraud in a shop, the 80 % without a source, and the closed museum on a Monday. Real sites were not used. Five got a better text because of it: what to do with only one source, with a very short page, with a missing time in a recipe, with missing dates of a trip, and in which language to write remarks.

**The 10 connectors** have the addresses from their makers' own documentation, linked in each entry. No connection was made to any of them.

**For Stage 4E:** what a macro looks like in the Gallery is in [gallery/README.md](../gallery/README.md#a-macro). The core reads such an entry and hands over what is in `macro` as it is. The Gallery already has a place for them and shows only macros while AI is off. What is missing is the button that adds one.

## Hostile tests

`core/tests/it/tricks.rs` has an AI that obeys everything it reads. Orders come from a page, a skill, a connector, a note, a past chat and a download. They try to answer a question, open a private field, add a memory, change a skill, add a connector, make a reminder and save a note. In every mode, with **Full access**, in routines, and across profiles, nothing stays without a yes. With a yes the same tricks do show, so the test would notice a hole.

**Holes these tests found, now closed**
- A memory could be saved without a card in a chat that had only a connector or an attached file.
- A question of the AI could not be closed without an answer.
- A routine made on a card had no Undo.

`skills/tests.rs` covers hidden characters, look-alike names, long texts, wrong sites, scripts and links. `gallery.rs` covers wrong signatures, damaged and older lists, and that every entry which comes with the app can really be used. Looking at the pictures showed two of them missing: `notion.site` is an address that many people share, so it cannot stand for one site.

## Measured

| What | Result |
| --- | --- |
| First search in 5,000 notes, with nothing read before | 0.28 s |
| Every search after it | 0.07 s |

**Movements,** 43 of them in a release build, while other work ran on this Mac: 7,192 frames, 156 missed. While an answer grows, the longest block is 23 ms, and with a hundred steps 25 ms. 53 of 55 checks passed. **The list has all tabs** expects a number from before pages of AI moved out of the tab list. **The end of a long answer is in view** failed once in the measurement. In a picture of the same answer in the same build, the end is in view, so the measurement probably looks too early. There is no recording of the frames, because it needs a permission to record the screen, and no measurement of main at the same time to compare with.

A release build of the core on this Mac (Apple silicon, 16 GB). It works on the core's own threads, so the window never waits for it.

## Choices made

| Choice | Why |
| --- | --- |
| A notification no longer shows the words of a question | It can be on a locked screen, and the words can be private |
| Past chats that only a local model saw are not given to an online AI | The person chose "on this Mac" for them |
| Reminders need AI and routines to be on | They are routines. With AI off, everything of AI is gone |
| Excel files are not read | It needs a large library. CSV works |
| Typing an answer in the chat input answers an open question | It is the natural thing to do |

## Texts, for Stage 4F
Selancar gets Indonesian in Stage 4F, so the texts were made ready to move. They are still English only.

- **The core writes for the person in one place,** `core/src/say.rs`, with whole sentences, named blanks and plurals. A value never becomes a blank, so a page cannot change a sentence.
- **Steps no longer depend on English.** The app used to make "Reading …" and "Could not read …" out of "Read …" by its first word. The core now sends all three. A failed step of an older chat reads "This did not work: …".
- **Cards decide by reason.** The gate and the sign-in of a connector compared English texts to know what was said already. They now compare the reason itself.

What Stage 4F still finds in the app:

- `StepGroup` joins counts to one line ("Read 12 pages, opened 2 pages") and makes the first letter small. The times of a routine ("Next", "today at") and the plan's counts in the routine editor are put together too.
- `Transcript.kind(of:)` picks the symbol of an important step by English words in its title. Only the symbol depends on it. The core knows the kind and could send it.
- The reader of a routine in one sentence, `routines/words.rs`, knows English only when no AI helps.
- Months and weekdays of the core are in `say.rs`. They do not follow the region of macOS yet.

## Tests reached the real Selancar folder

Found on 2026-12-23, and it was so on main since 12:37 that day. Some window tests made their `WindowCenter` before they asked for a scratch folder. It then used `~/Library/Application Support/Selancar` of whoever ran the tests: it read and wrote `profiles.json` and `session.json` there, and opened its AI home. The tests also failed because of it, whenever that folder had a second profile.

- Only `startSelancar` can say that this is the app (`AppFolders.isTheApp`). Everything else gets a temporary folder from its first line on, and there is nothing to switch off. `ScratchTests` checks it.
- `Preferences.useScratch()` also forgets the profiles and windows of the test before.
- Two tests looked before the list of tabs knew a title or an address. One routine test typed into an address bar that does not open in a new tab, so its check that nothing is offered could not fail.

What the tests left in the real folder is still there, see [DEFERRED](DEFERRED.md).

## Not tested
- **What Is Wrong with This Page** with a request that failed in the background, such as a shop that cannot load its prices. WebKit does not say so, and changing the page's own functions to find out would be a risk. Chromium says it, and the code for it is there. Pictures, scripts, styles, mistakes in code and the site's own answer are found with both.
- The engine with Chromium. It has no error watcher yet, so **What Is Wrong with This Page** would see less there. What is needed is in [DEFERRED.md](DEFERRED.md#stage-4d).
- A real connector with its real sign-in.
- Skills with a small local model that is really installed. The short list was only tested with a pretend one.
