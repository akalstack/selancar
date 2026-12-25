# Stage 4G: other AI apps in Selancar, and Replay

Written while it was built. What waits for the owner is in [DEFERRED.md](DEFERRED.md), how the parts work together in [ai-core.md](ai-core.md#other-ai-apps-in-selancar).

## The way in
- The other app starts `Contents/Helpers/selancar-mcp`, a small Rust program (1.4 MB) that speaks MCP over standard input and output. It passes each line on to the running Selancar through a Unix socket in a folder that only this user can open. **Nothing listens on the network, and a web page has no way to reach such a socket.**
- The socket exists only while AI is on and at least one app is in the list. Turning AI off closes it, and every connection with it.
- Its one argument is the path of a **pass**: a file for one app with its secret, readable by this user only. The secret itself never stands in the settings of the other app, because people copy and publish those. Selancar's own copy is in the Keychain. Both sides prove that they know it, and neither sends it.
- When Selancar is closed, the program says so in words. It opens Selancar only when the person allowed that for this app.

### What this protects against, and what not
| Who tries | What happens |
| --- | --- |
| A web page, or a text on one | Cannot reach a socket. The hostile tests try it |
| Another user of the Mac | Cannot open the folder |
| A program without a pass, or with a made-up one | Hears that it is not known. The person sees no card, so nobody can cover the screen with questions |
| A program that found a pass and talks to the socket itself | Is closed without a word: macOS says which program is at the other end, and it has to be Selancar's own |
| A program that starts Selancar's small program with a stolen pass | macOS says who started it. It is not the program that was allowed, so it gets one sentence, and Settings shows it as another program |
| An app that calls itself "Claude Code" | Its own word for its name is never used. The card shows the name the person gave, the program and who signed it |
| An AI app that Selancar started itself | Gets nothing, so Selancar's own AI has no second set of tools |

**What it cannot stop,** because all programs of a user can do what the user can:
- A program that starts the real Claude Code with a prompt of its own. It is the allowed program then. The permission mode and the cards still hold.
- An app that runs in Node, Python or another program that runs others. macOS sees only Node, so any other script that finds the pass looks the same. The card and Settings say so.
- A debugger, or code put into another program. macOS blocks that only for programs that are signed with a hardened runtime, which a build on this Mac is not.

So the gate does not trust an app that is inside either: it has the same broker, limits and cards as every AI, a yes for good to Selancar's own AI does not count for it, and it cannot get one.

## Connecting
| App | How | Taken out |
| --- | --- | --- |
| Claude Code | `claude mcp add --scope user` | `claude mcp remove`, and the entry of the file if that fails |
| Codex | A table in `~/.codex/config.toml` | The same lines |
| OpenCode | `opencode mcp add --global` | The entry of its file. No command for it is documented |
| Claude, Cursor | An entry in their JSON file | The same entry |
| Ramu and all others | A text to copy | By hand |

- Settings shows the exact command or lines and the file before anything happens, and keeps the last five copies of that file. A file that Selancar does not fully understand is left alone, and so is an entry with this name that somebody else made.
- **Ramu has no file of its own for this.** It reads the settings of the AI apps it starts, so an app that is connected here is connected in Ramu too.
- Codex gives a tool one minute. A card may wait longer, so the entry asks for an hour. Claude Code and OpenCode wait for hours by themselves, and hear every 15 seconds that it goes on.

## Working
- **One chat for each connection,** with the name of the app. Work ends after two minutes without a step, when the app leaves, or with Stop. The next step goes on in the same chat.
- **Stop is about the app:** new connections of it wait too, until the person presses Go on. A cancel in the other app only ends its step.
- **15 tools:** `list_tabs`, `read_page`, `take_picture`, `find_in_page`, `scroll`, `open_page`, `web_search`, `go_back`, `click`, `type_text`, `choose_option`, `fill_in`, `your_turn`, `use_skill`, `run_macro`. All of them together are 5,300 characters, about 1,300 tokens, and one part of a page has at most 12,000 characters.
- Left out: what pages offer themselves, asking the person a question (the app has a place of its own for that) and uploading files.
- **Limits:** 8 steps at once, 8 connections for an app, 40 for all, 400 steps in one piece of work, 1 MB for a line, 20 lines without sense.
- The person cannot write to the app in its chat. What is typed there begins a chat with Selancar's AI. A tab is given to the app in the chat's menu.

## Replay
- **Where:** a Replay button at the end of a task, and in the menu of every chat, also those of routines and of other apps. It opens in a window of its own, with the arrow keys, Home, End and the space bar.
- **What is kept:** for each step a picture of at most 900 points in width (30 to 60 KB), the place where AI pressed, and the step as a macro would do it. The words, the site and the answered cards are in the chat already.
- **When:** a press is taken just before it happens, because the page can be another one afterwards. Everything else is taken after it, while AI thinks about its next step. One picture takes about 45 ms.
- **Where on the disk:** in a folder that only this user can open, apart for each profile, and left out of backups. Gone after 14 days, above 200 MB together (the oldest first), and with the chat or the profile. A private window keeps none.

### How private parts are covered
The page is asked where its private parts are, the picture is taken, and the page is asked again. Only when nothing moved in between are these places painted over, and only the finished picture is written. **When a page does not hold still, there is no picture.** Nothing in the page changes, so nobody sees it blink.

| Covered | How it is known |
| --- | --- |
| Passwords, cards, codes | The kind of the field, its name, and the same word list as the gate and the macros, also in Indonesian. Also after "show password", and codes with a box for each digit |
| What the person typed in their own turn, and what a password store filled in | Remembered by the page's script |
| The same text elsewhere on the page | Also written with other spaces or dashes, split over several parts, in other fields, and on the next page of the same site |
| Frames of the same site and open shadow parts | Looked into |
| Frames of other sites | Asked one by one. One private field, or no answer, and all of them are covered |
| Parts that let nobody look into them | Covered as a whole |

**What cannot be known:** a private text that a page draws as a picture or on a canvas, a changed form of it (such as only the last four digits), and what another site says about it.

## Tried
- `scripts/check-engine.sh replay --parts replay`: 18 hostile pages on which everything private is bright magenta. The saved pictures are read back, and none has a point of that color, while each page showed it before: fields in many layouts, turned and scrolled, in frames, in shadow parts, repeated on the next page, and on pages that jump and glide. 23 of 23.
- `scripts/check-engine.sh outside --parts outside`: a pretend AI app beside a scratch Selancar, through the real program of the bundle: the first card, a task of its own in the background, cards that say for whom, a password field that stays closed, no and yes to the same button, a picture, Stop, Go on, sharing a tab and removing. Its Replay has pictures, marks and the answered cards. A web page that knows the file with the app's secret tries four ways to read it or to come in, and gets nothing. 35 of 35.
- `scripts/check-engine.sh claude --parts claude`: the real Claude Code 2.1.357 with a pretend model. Selancar connects it with its own command, the card says that Anthropic made it, and from a terminal it opens a form, reads it, types a name and presses the button, with two cards in between. Then it is taken out again. It has an empty home, and macOS keeps it away from the person's Claude Code and the Keychain. 11 of 11.
- The core's tests (`make test ONLY=outside`) add every hostile case of the table above, the permission modes, several profiles, AI off, and apps that talk too much or make no sense.
