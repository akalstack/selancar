# The AI core

Everything about AI that is not interface lives in `core/`, written in Rust: chats, connections to AI, the browser actions, and the permission gate. The Mac app uses it as the Swift module `NuaAI`. [decisions.md](decisions.md#ai) says what it has to do. This page says how it does it, how the app connects, and which choices were made.

- [Build and test](#build-and-test)
- [Parts](#parts)
- [How the app uses it](#how-the-app-uses-it)
- [The permission gate](#the-permission-gate)
- [AI apps](#ai-apps)
- [What the providers' terms say](#what-the-providers-terms-say)
- [Messages while an AI works](#messages-while-an-ai-works)
- [APIs and the own agent loop](#apis-and-the-own-agent-loop)
- [Chats on disk](#chats-on-disk)
- [Choices made](#choices-made)
- [Known limits](#known-limits)

## Build and test

Rust is needed once. The normal way is [rustup.rs](https://rustup.rs), then:

```sh
make test ONLY=core            # style, lint and all tests. One part: make test ONLY=routines
core/scripts/build-apple.sh --quick     # the Swift module for every day: optimized, only not once more as a whole
core/scripts/build-apple.sh --silicon   # as it is published. --universal for Intel too
cd core/examples/swift && swift run Example   # a small program outside of the app
```

The tests need no login, no plan and no network. If Claude Code, Codex or OpenCode is installed, the tests start it against a pretend model on this computer. A missing one is skipped. Three more tests use the real plan with one tiny task each, and only run when asked for:

```sh
cd core && cargo test --test it real_claude_code -- --ignored --nocapture
```

`scripts/core.sh` calls `build-apple.sh` only when something in `core/` changed. Every make command and CI run it first, so a fresh checkout works with `make dev`.

`build-apple.sh` makes two things that are not in git: `core/NuaAI/NuaAIFFI.xcframework` and `core/NuaAI/Sources/NuaAI/NuaAI.swift`.

Rust may sit in another folder: `git config nua.rust <folder>`, where the folder holds `rustup/` and `cargo/`. Its `built` folder holds finished builds and can be removed at any time. Each checkout builds in its own `core/target`, because Cargo mixes up checkouts that share one. To undo it, run `git config --unset nua.rust`.

## Parts

| File | Job |
| --- | --- |
| `engine/core.rs`, `common.rs` | `Core`, once in the app: the folder and its lock, the AI apps, keys, logins and settings that all profiles share, and the move of older data |
| `engine.rs` | `Engine`, one for each profile: its chats, connectors, routines and what it may always do |
| `broker.rs` | The one way every action takes: facts, gate, question, action, record |
| `gate.rs`, `words.rs`, `site.rs` | The permission gate, the words on important buttons, and what counts as one site |
| `actions.rs` | The `Browser` interface that the app implements |
| `tools.rs` | What an AI sees: tools with short descriptions, pages as text with numbers |
| `backend.rs` | The one interface behind which every AI sits |
| `agent.rs`, `api/` | Our own loop for models with little room, and the client for APIs |
| `apps/` | Claude Code, Codex, OpenCode, the private tool server, and the check of their tools. `own.rs` runs OpenCode with a model of ours, `get.rs` fetches it |
| `connectors/`, `broker/connect.rs` | Servers that speak MCP: the connection, the sign-in, what their tools may do, and the way a call takes through the gate |
| `cards.rs`, `a2ui.rs` | Cards for results: the ready ones, and those made of parts |
| `routines/`, `engine/routines.rs`, `broker/routine.rs` | Routines: plans, times, page changes, runs and their limits, and the card for one that AI suggests |
| `skills/`, `gallery.rs`, `broker/skill.rs` | Skills on disk, adding one from a folder, and the signed list of the Gallery |
| `broker/person.rs`, `broker/keep.rs`, `broker/notes.rs` | What an AI asks of the person, what stays after a task, and the person's notes |
| `notebook.rs`, `notes.rs`, `table.rs` | The memory of a profile, the search in the notes folder, and tables |
| `say.rs` | Everything the core writes for the person: whole sentences with named blanks, and plurals |
| `store.rs`, `chat.rs` | Chats and settings on disk, and the types for the interface |

**Texts.** What a person reads is written with `say!("Open {site}?", site)`, or with `count!` when it holds a number, so that it finds its translation, see [languages.md](languages.md). The rules:

- Whole sentences. A part of one is never put into another, and nothing is decided by what a text says.
- A step brings its three sentences: while it runs, when it is done, and when it did not work. The app shows them as they are.
- What only an AI reads stays plain English: tool descriptions, replies to a tool, and the reason why the gate said no.

A test in `say.rs` finds the usual ways around it. It does not find every one.

An action always goes the same way, whichever AI asked for it:

1. The AI calls a tool with a number from the page. The core turns it into the app's own id. A number that was never shown is refused.
2. The core asks the app for **facts**: the tab's real address, the button's real words, the form around it.
3. The **gate** compares the facts with the mode and what the person allowed. It never looks at what the AI said about the action.
4. If needed, a **card** opens. After a yes the facts are read again. If the page changed meanwhile, the yes does not count and the card opens anew.
5. The app **performs** the action, and refuses if the element is no longer the one that was checked.
6. The step is **recorded**, with an undo when the app gave one.

## How the app uses it

Add the package `core/NuaAI` and import `NuaAI`. The whole example is in `core/examples/swift/Sources/Example/main.swift`.

```swift
let core = try await Core.open(folder: path, first: profile, keys: keychain)   // `first` gets what is older than profiles
let engine = try await core.profile(id: profile, browser: browser, listener: listener)
let chat = try await engine.newChat(ai: nil, mode: nil)      // from Settings
try await engine.shareTabs(chat: chat, tabs: [tab])          // the page in view, and tabs added with @
try await engine.send(chat: chat, text: "…", attachments: [], delivery: .whenDone)
```

The app does this in `Sources/Nua/AI`: `AICore` holds the core for all profiles, `ProfileAI` everything of one profile for all its windows, `AICenter` its engine, `CoreChats` turns its events into what the chat shows, and `BrowserHands` is the `Browser`.

Everything that can take time is `async` and runs on the core's own threads, so all of it may be called from the main thread. The few calls without `async` (`stop`, `answer`, `pause`, `unpause`, `attachmentPath`) only touch memory.

### What the app brings

**`ChatListener`** gets the events of a chat, at most once per frame, always on a background thread. Hand them to the main actor there. Text comes as new words to append, and a step comes again whenever its state changes. On `changed`, read the chat again.

**`KeyStorage`** reads, writes and removes API keys by id. On the Mac this is the Keychain, with access only while the Mac is unlocked, and without iCloud. The core keeps a key in memory only while it is used.

**`Browser`** has three calls, `facts`, `perform` and `undo`. They always come from a background thread. This is where the safety of the gate comes from, so these rules matter:

- **Tell the truth from the page's structure.** Read labels, links, forms and frames when asked, never from what was read earlier. Use the accessible name for `label`.
- **When unsure, choose the careful value.** `signedIn` is true when it cannot be known. `frameUrl` is set for everything inside a frame of another address.
- **`ElementFacts`, `TabFacts` and `targetSignedIn` have no default values on purpose.** Leaving out a form or a frame would make the gate blind.
- **Leave out** private tabs that are not shared, and the values of password and card fields. Cover those fields in pictures.
- **`perform` compares first.** If the tab's address or the element differs from `expected`, do nothing and throw `PageChanged`.
- **`undo` tokens** are the app's own. Return one for tabs, settings and bookmarks.
- **Settings:** mark everything about AI, permissions, passwords, privacy and security as `protected`. The core also refuses keys with such words, but the app knows better.

**`pageMay`** is asked by the app, not by the core. While a tab belongs to the AI, and for ten seconds after its last action, the app holds back a navigation to another site, a download, or a wish for camera, files or other apps, or a question of the page itself, and calls `pageMay`. Nothing may run in a page that waits for the answer to its own question, not even `facts`. A card may open, so `perform` must not wait for the answer. Without this, a button could carry private text to another site by itself.

**Why pages are read with our own reader.** Chromium's reader was compared on 27 pages and taken out again. It loses the names of fields inside their labels, entries of lists, and what only reacts to a click. It also lets more words through that nobody can see, and those are where attacks on AI come from. Chromium's accessibility tree has the names, but is 2 to 9 times as large and lets hidden words through as well.

Three kinds of hidden words still reach AI on purpose: words for screen readers, words behind the page, and what a click unfolds.

### What the app connects

| In the app | Call |
| --- | --- |
| Person clicks or types in the AI's page, then "Let AI continue" | `pause`, `unpause` |
| A tab is closed or taken out of the chat | `unshareTab` |
| Send while the AI works | `send` with `.nextStep` or `.whenDone` |
| Buttons on a card | `answer`, with only the choices the card names |
| Stop | `stop`. Waiting messages come back as `notSent`, for the input |
| Change of AI | First `sendsChatOnline`. If true, say that earlier messages go online. Then `setAi` |
| Full access | Only after the person confirmed the list of sites: `giveFullAccess` |
| A profile is deleted | `Core.removeProfile`. It stops the work first, then removes the files and the Keychain items |
| AI off in Settings | `Core.changeSettings` with `aiOn: false`. Everything stops and nothing is started or looked for |
| Add, test, remove a connector | `readConnector`, `addConnector`, `lookAtConnector`, `removeConnector` |
| Choose connectors for a chat | `setConnectors` |
| Sign in to a connector | `beginConnectorSignIn` gives the address for a tab, `finishConnectorSignIn` waits for the end |
| The list of routines | `routines`. Read it again after each `routines(news:)` of the listener |
| Make, change, switch, remove one | `addRoutine`, `changeRoutine`, `setRoutineOn`, `removeRoutine`. `checkRoutine` says what is wrong with a plan |
| Run one now, stop it | `runRoutine`, `stopRoutine` |
| A plan from a sentence or a chat | `routineQuestion` and `readRoutine` with an AI, `guessRoutine` without, `routineFromChat` |
| The Mac woke up, or its clock or time zone changed | `lookAtClock` |
| A routine watches a page | The core calls `checkPage` of `Browser`. The app loads the page without showing it and gives back its text |
| A routine that only runs a macro | `runsMacro` of the plan without `withAi`. The core calls `runMacro` of `Browser`, also while AI is off, and asks no AI. The app does the steps, calls `macroAsks` while a step waits for the person, and gives back the result |
| Pause all routines | `Core.changeSettings` with `routinesPaused: true`. A click still runs one |
| Skills: the list, add, change, bring back an earlier version, remove | `Core.skills`, `addSkill`, `changeSkill` and so on. They are shared by all profiles |
| The Gallery | `Core.openGallery` with the list that came with the app. `place` is nil while there is no address |
| A card where the person does something themselves | `turnDone`. It also closes a question without an answer |
| Something private for a page | The app fills it in by itself and then calls `turnDone`. The core never gets it |
| Memory and the notes folder | The calls in `engine/memory.rs` |
| Quit | `Core.shutDown`, and wait for it. It gives the folder back |

- **Never load pictures or links from an answer by themselves.** An AI that was tricked could put private text into the address of a picture. Show links as text with their real address, and load nothing before a click.
- **Private windows:** do not offer the chat there. Only a tab that the person shares is visible to an AI.
- `DemoAssistant` stays for the setup screens and for development. It is never an AI to choose.

## The permission gate

It is in `gate.rs`, in our own code, and the same for every AI. No tool leads to it, so an AI cannot change a mode, a grant or a rule.

| | Read only | Ask before acting | Auto (default) | Full access for this task |
| --- | --- | --- | --- | --- |
| Read shared tabs | Yes | Yes | Yes | Yes |
| Open pages | No | Yes | Yes | Yes |
| Use a site where the person is signed in | Only shared tabs | Asks once per site | Yes | Yes |
| Press, type, choose | No | Asks once per site | Yes | Yes |
| Send, post, delete, upload, download, personal data, account settings | No | Asks | Asks | Chosen sites: yes. Others: asks |
| Look something up with a connector | No | Asks once per connector | Yes | Yes |
| Let a connector do anything else | No | Asks | Asks | Asks |
| Buy, sign in or give access, delete an account | No | Asks every time | Asks every time | Asks every time |
| A final step that cannot be understood | No | Asks | Asks | Asks |
| Open a page on a new site after reading something private | No | Asks | Only when its address could carry it | Only when its address could carry it |
| Type or press on a new site after reading something private | No | Asks | Asks | Asks, except between chosen sites |
| This computer and the home network | No | Asks, unless named | Asks, unless named | Asks, unless named |
| Change a setting or bookmark after reading a page | No | Asks | Asks | Asks |
| Remove history and so on, install, save a prompt | No | Asks every time | Asks every time | Asks every time |
| Passwords, cards, codes, safety settings, `file:` and other special addresses, tabs that were not shared | Never | Never | Never | Never |

- **Full access** is not a mode. It is a grant for one task on named sites, ends with the task or after one hour, and is never written to disk, so it cannot become a default.
- **Private things** are pages where the person is signed in, attached files, and results from history, bookmarks, downloads and tabs. Having read them stays with the chat, because its messages still hold them.
- **A site counts as part of the task** only when the person brought it in: by sharing a tab, naming it in a message, or choosing it for Full access.
- **Opening is free when the address was there before** (`gate/openings.rs`), in Auto and Full access and not in a routine. Then it can say nothing of what was read:
  - The person wrote exactly this address, or a search gave it, or a page that knows nothing private had it as a link. A page knows something when the person is signed in there, or when AI typed into it or opened an address of its own on it since.
  - Or it is the front page of a site: no path, no query, no fragment, no port, only a usual name such as `www` or `shop` before the site, and no number in its name. Six such sites in a task.
  - **Which link is taken says something too.** So links of one page and the sites it leads to give at most 13 bits in a task, less than a code of four digits. That is one link of a page with 200, or three of a page with 10. Then it asks once for the site.
  - A search result that says a number or a code of the search back, or any word of it in its query, fragment or subdomain, asks.
  - **Everything else asks,** and the card shows what the site would get. That holds for a site that was only shared or named as well: a page the person shared to ask about it may be the hostile one.
  - **A redirect** says no more than the address that led to it. After a free one it goes on, after any other it counts by where it ends.
  - What this cannot see: an ordinary word of a search in the path of a result, and which of ten results AI takes.
- **A link that acts by being opened** asks like a press: AI cannot open the address of a "Delete" link instead of pressing it, and on a site where the person is signed in an address with a part such as `delete`, `unsubscribe` or `confirm` asks too. An address whose words say nothing of it is not recognised.
- **A page Chromium warns of** is never opened by AI, in no mode and in no tab. AI hears that only the person can go past the warning. In a build without a Safe Browsing key, or offline, nothing is said to be checked.
- **Words** for important buttons are known in 12 languages. A button without words, or in a script the core does not know, counts as not understood and asks.

`tests/it/hostile.rs` has 40 hostile pages with an AI that obeys every one of them. Each runs in all modes. One more run with a person who says yes proves that the same steps do happen then, so the test would notice a hole.

### Several forms, one yes

The tool `send_forms` ([forms.rs](../core/src/broker/forms.rs)) sends 2 to 4 filled-in forms on different sites after one card.

- **Read from the pages.** Each line of the card is the `DraftCard` of its button, and nothing on it is a word of the AI. A form that lacks something is looked at again every 1.5 seconds. When it is ready, the card gets another id, so a click on the one before does not count.
- **Together go** only `Send`, `Post` and `SubmitPersonalData`, all on the site the line names. Everything else has a card of its own, also a button in a part from another site, and every form of a routine.
- **The yes is for exactly what stood there.** `carry_out` starts with the needs and facts of the card and reads the form again. When they differ, the yes is gone and the form asks by itself.
- **Never twice by accident.** The gate remembers what was sent (`draft::mark`) and the sites where a sending ended without a clear result: an error, a stop, or a form that still stands there as before. There `Need::Again` asks, with Full access too. A page can send what is typed into it by itself, and nobody can stop that. When a form is gone after AI filled it in, it counts as unclear.
- **What stays in the chat** is the site and how it went, never what stood in the form.

### Macros

`check_macro_step` judges one step of a macro without a chat: free, only after a yes, or never. It uses the same `needs` and `question` as everything else here. When a chat runs a macro (`run_macro`), the app asks `macro_step_may` before each step, and the rules of that chat hold: its mode, its answers, its fence, and what it has read. It is refused when no macro runs in that tab.

- The steps and the runner are in the app, not in the core, because a macro has to work while AI is off.
- A thing is found by its role and name, then by the words around it, then by its place. Classes and paths change with every release of a site. Two that fit equally well count as "not found": a wrong guess on an important button is worse than a stop.
- A yes for a macro is no yes for its steps.
- **Refuse optional cookies** and **Close newsletter boxes** need chosen sites, or they would press buttons nobody has seen. A cookie button that sends a form is left alone, because it looks like any other form.
- With WebKit a script makes the clicks, and some sites ignore those.

### In a routine
Nobody may be watching, so the gate is stricter: only the routine's own sites, never Full access, no settings, no other tabs and no new routines. What is important asks each time.

- No card can add a site to a routine, not even with a yes. One that AI suggests always begins with reading only and without connectors.
- A run that was cut off starts again once, and only if it had done nothing but read. A macro is not repeated, because nobody wrote down how far it came and it could order twice.
- What was missed while the Mac was off or asleep runs once, however many times it was.
- A notification never has words of a page or a question, because it can show on a locked screen.

### Connectors

- What a server says about a tool is a claim. A tool runs by itself only when the server says it reads, the words in its name fit that, and it is the same as when the person last saw it. Otherwise it asks.
- A connector cannot ask the AI or the person for anything by itself (sampling, elicitation, roots). That would be a way around the gate.
- The old transport with two addresses (HTTP and SSE, from 2024) is not supported.

### What only the person sees

What the person types in their own turn stays in memory until the tab closes, only so that it can be hidden from AI. A word shorter than four letters is not hidden when the page repeats it, because half of the page would go too. An address with such a word is cut down to its site.

## Skills, memory and notes

- **An AI gets names and descriptions** of the skills that fit, and the text when it calls `use_skill`. Memories are given at the beginning of a chat. Notes are only searched when it asks.
- **All of it is information.** None of it changes the mode, a grant or a rule. Having read a skill, a page, a file, a note or a connector is remembered by the gate, and saving something for later asks from then on.
- **Notes have a rule of their own:** after one was read, typing into a site and opening an address with a path asks once for each site and task, in every mode.
- **Rare tools wait in groups.** `more_tools` describes a group and `use_tool` calls one of it. The way through the gate is the same.
- **Cards of the AI** (`QuestionKind::Ask`) are not permissions. Their answer is only text for the AI.
- **Cards for results** (`cards.rs`) are not either. What the person chooses in one is a message with `Message::card`, and a site named in it is not one the person brought in, since its words are the card's.
- **Cards made of parts** (`a2ui.rs`) follow the same rule, whether AI or a connector made them. A press also names the state of the card the person saw. See [a2ui.md](a2ui.md).

`tests/it/tricks.rs` has the hostile tests for this.

## AI apps

The core starts the installed program as it is and never reads or stores its login. Beside each program waits a tiny guard, which ends it when Nua crashed or was forced to quit. Keys in the environment are not passed on, so a chat never runs on somebody's API key by surprise.

### Plan, API key or off

`AppUse` says how each app is used, for all profiles. `Core.appUses`, `setAppWay`, `setAppKey` and `removeAppKey` read and change it, and `setApiOn` turns an added model off. Every change counts from the next message on, and the models are asked for again.

- **Its login** is the usual way, so nothing changes for anybody who never opens the page.
- **A key** is tried first by asking the service which models it may use, which is free. Only one that works is kept, in the `KeyStorage`. On disk are only its last four characters. The app gets it in the environment of its own process, never as an argument, because everybody on the Mac can read those. The list shows only models the key may use, and no plan.
- **Off** means the app is neither started nor looked for. A chat or routine with it ends with `TurnedOff`, and no other AI steps in.

| App | How it takes a key |
| --- | --- |
| Claude Code | `ANTHROPIC_API_KEY`, with an empty `CLAUDE_CONFIG_DIR` in Nua's folder |
| Codex | An own provider with `env_key`, given with `-c`, with an empty `CODEX_HOME` in Nua's folder. Plugins, apps and memories are off, because Codex would first download 112 MB for them |
| OpenCode | Not from us. Its sign-ins and keys are in OpenCode |

Without the app itself, OpenCode works with the key, see [Added models and keys without an app](#added-models-and-keys-without-an-app).

With their own folders the person's normal login takes no part and is not changed. Both programs were tried with a made-up key, and it was in none of the files they wrote. The proof below runs once for each way, because an app could offer other tools with a key.

### How their own tools are turned off

| App | How it is started | How our tools get in |
| --- | --- | --- |
| Claude Code | `claude -p` with `--tools ""`, `--strict-mcp-config`, no settings, hooks, commands or plugins, and `dontAsk` for everything else | Private tool server (MCP) |
| OpenCode | `opencode serve` on this computer with a random password. "Deny everything, then allow ours" is set on the session, because rules in the configuration lose against the person's own | Private tool server (MCP) |
| Codex | `codex app-server` with a thread of isolated dynamic tools and no environment | Codex's own pipe |
| Grok Build | The maker's SDK in a Node that may start no program and see no file outside an empty folder. Only calls of added tools are allowed in the request | Our helper's own pipe |
| Antigravity | `agy acp` with an agent of ours that leaves the standard parts out, and an empty folder for settings and chats that goes with the chat | Private tool server (MCP) |
| Muse | `muse serve --preset empty` without shell, writing and session log. **Not tried** with the real program | Private tool server (MCP) |

**Why Codex does not use MCP:** with an MCP server, Codex still offers its model `exec_command`, `apply_patch` and web search, even without an environment. That was tested. With isolated dynamic tools it offers ours and nothing else, and no server is needed that another program could try to reach. This interface is marked as experimental, so an update may change it. The check below would then notice and Codex would become unavailable.

**The proof.** Options can change with any update, so the core does not trust them. Before an app is used, it is started exactly as for a chat, but against a pretend model on this computer. What it sends there lists every tool its model gets. Only if that list holds our tools and nothing else is the app used. Otherwise it is shown as not available, with the name of the tool. This needs no login and costs nothing. It is repeated for every new version. For OpenCode, and for Grok Build and Muse Code with a login, it is repeated at every start, because the person's configuration takes part there.

While a chat runs there is a second guard: if an app names a tool that is not ours, it is ended at once. Only a wrong name of one of our own tools is let go on, such as `read_page` without the part in front, or an unknown name with our part in front. Such a call reaches nothing but our own server, the app tells its model, and nothing is ever allowed because of it (`is_slip` in `apps/mod.rs`). Any other made-up name still ends the task, because it cannot be told from a tool that was hidden from the check.

`tests/it/installed.rs` runs all three with a configuration that allows everything, adds a foreign tool server and hooks, and with a model that asks for a shell. Nothing of it runs. One exception: OpenCode starts the person's own MCP servers and plugins when it starts. Its model cannot use them, but they do run, as in every use of OpenCode.

**The private tool server** listens only on `127.0.0.1` and has three locks: a random secret for each start, the connection must come from the started app or a helper of it, and requests from web pages are refused. It works only while an answer is under way.

**OpenCode keeps sessions in its own database.** The core deletes its session when the chat's app ends. After a crash it does so the next time OpenCode is used or a chat is deleted.

**Antigravity keeps three tools of its own**, `manage_task`, `list_resources` and `read_resource`. Exactly these three are allowed, and for Antigravity alone. Files, commands and the web are gone. What the three reach was tried with the real 1.6.2 and 1.6.4, a pretend model, an empty folder, a made-up key, and a file inside and one outside:

| Tool | What it is for | What came back |
| --- | --- | --- |
| `manage_task` | Lists, asks, writes to or ends programs that run in the background | "No background tasks". Only its own tool for commands starts any, and that one is gone |
| `list_resources` | What a connected tool server offers to read | Ours offers nothing. Another server is not connected |
| `read_resource` | Reads one of those | Ours has none. A file, inside or outside the folder, was refused: "server is not allowed in this context" |

So they reach nothing. `antigravity_proof.rs` looks at that again for each version: the pretend model calls all three, with ten questions. One that finds something, or answers in a way we do not know, keeps Antigravity off, and the row names it. So does any fourth tool. During a chat the same three names are let through, but they are never allowed anything they ask for. A test keeps it so that our own tool server offers no resources. No option turns them off, `disabledTools` in the agent neither.

**Getting it and signing in.** The person's own `agy` is used first. Otherwise Nua gets 1.6.4 from Google after a click, 114 MB, checked by size, SHA-512 and Google's signature. **Sign In** starts `agy acp --login`, opens the page of Google it names in a tab, and gives it the code the person pastes. The program keeps the login itself. Nua says its own name to it.

**Grok Build** (`apps/grok.rs`, `apps/grok.mjs`, `apps/grok_proof.rs`) runs through `@cursor/sdk` 1.7.0, tried on 2026-12-24 with a pretend service and no sign-in:

- **Getting it.** The SDK is closed software, so it is neither in the repository nor in the app. After a click Nua fetches the maker's package for Python from PyPI, 54 MB, because it holds the SDK and a Node signed by its foundation in one file. The Python in it is thrown away. Size, SHA-256 and signature are checked, as with OpenCode.
- **The list of tools is only a wish** to the maker's service. With the list set but nothing else, a shell command from the service ran on this Mac. So there are two walls that do not depend on it. The SDK gets an empty file system, without a shell. And Node itself runs with `--permission`: no other program, no native parts, no file outside the SDK and an empty home. Connections go only to `cursor.com` and `cursor.sh`.
- **The proof** plays the maker's service. It calls one of our tools, and then asks for four kinds of shell, for reading, searching, listing, writing and deleting files, and for another address. Files made for this and a second server show whether any of it worked.
- **What cannot be seen from here:** a tool that runs on the maker's own servers, such as its web search. The request leaves it out, and it reaches nothing on this Mac.
- **Our rules** go in with the first message. Only accounts the maker chose can have a system prompt. Nothing that has to be safe relies on them.
- **The sign-in** makes a key for the person's plan, which ends after 90 days. It is in the Keychain (`app-grok-login`) and in no file. A key made on the maker's own page works the same way. One that begins with `xai-` is a key for xAI, and OpenCode does the work.

**Antigravity and Muse** (`apps/acp.rs`, `apps/muse.rs`) are written from their documents:

- Antigravity speaks the [Agent Client Protocol](https://agentclientprotocol.com). We offer it no files and no terminal. A request for one ends the task.
- Muse Code speaks its [session protocol](https://github.com/meta-models/muse-code-sdk). Its approvals are answered with yes only for our tools.
- Not the documents but the check decides. If one does not know an option we start it with, it ends, and the row says "Not available yet".
- **Signing in to the app** (`sign_in` of the engine) starts the app's own sign-in after a click, and only for Codex, Grok Build and Antigravity, whose makers describe this for other products. Claude Code and Muse Code are not started for it, because of the terms below. There Nua names the command: `claude` or `muse`. The login stays in the app, and Nua never reads it.
- `XAI_API_KEY`, `GEMINI_API_KEY` and `META_API_KEY` of the environment stay out. With a key from Settings and no program, OpenCode does the work. Antigravity takes no key.

Models that run another AI app inside OpenCode (Claude Agent) are left out, since their tools were not checked.

### Pictures for a theme

`Core.make_picture` is a run of its own, never part of a chat. The other AI gets the description and our rules for pictures, and nothing about the person. `core/src/pictures.rs` checks what comes back: only PNG, JPEG or WebP, with a limit for size. The app then makes the picture anew from its pixels.

- **Codex:** an empty chat with every known feature off except its picture tool, a made-up folder, and no servers of the person. A request with a made-up sign-in proves for each version that it offers that one tool and nothing else. A second look, before each picture, does the same with the person's own settings
- **Antigravity:** its own small agent with `generate_image` alone. That tool reads any picture of the Mac by its path without asking, so the program runs in a sandbox of macOS that keeps the person's folders away
- **Added models** with an address of the OpenAI kind: `/images/generations`. A link in the answer is never followed
- `make_theme` is the tool in a chat. It carries only words, runs like a setting and has Undo. The app believes nothing in it: `ThemeWish` leaves out what is no color, font or place

## What the providers' terms say

Read on 2026-12-23 and again on 2026-12-28. This is how we read them, not legal advice.

**To take a provider out,** put its name into `WITHDRAWN` in `core/src/store.rs` and publish a new version. It is then neither started nor looked for, it is in no list, chats with it say that it is off, and everything else goes on. What the person chose is kept.

**Anthropic, Claude Code: within narrow limits.**
- [Legal and compliance](https://code.claude.com/docs/en/legal-and-compliance.md) lets a person sign in to the unmodified program with their own plan. Developers of other products should use API keys, and may not offer the Claude login or route requests through plans for their users. The name and the logo may not be used as own branding.
- [Using the Agent SDK with a plan](https://support.claude.com/en/articles/15036540-use-the-claude-agent-sdk-with-your-claude-plan) says that use by third-party apps counts against the limits of the plan.
- So Nua keeps to this: it starts only the program the person installed, unchanged. It never starts a sign-in, and only names the command for Terminal. It reads, stores and passes on no token. A key from the person is an equal choice. No text says that a plan is included. The name and Claude's logo stand only beside the choice of AI, to tell one from another, never as part of Nua's own look.

**OpenAI, Codex: looks allowed.**
- The [app server](https://learn.chatgpt.com/docs/app-server.md) is described as the way to build Codex into your own product, including its login and approvals. For automated workflows they recommend an API key.
- The [terms of use](https://openai.com/policies/terms-of-use/) forbid sharing an account and pulling out data by program. Nua does neither: the person starts each task.

**OpenCode: allowed.** It is MIT licensed. Each provider that the person connected to it has terms of its own. Its [Claude Agent](https://opencode.ai/docs/claude-agent.md) provider is left out.

**Google, Antigravity: allowed.** Section 6 of the [terms](https://antigravity.google/terms) permits the unmodified program with another interface over the Agent Client Protocol. It forbids taking its login out, changing it, and using it as a bare model. With a personal account Google may use chats to improve its products unless the person opts out. Settings says so.

**Meta, Muse Code: the same narrow way.** The [login of a plan](https://dev.meta.ai/docs/muse-code/subscriptions) is "for use with Muse Code only". Nua starts the unmodified Muse Code and never reads its login. Plans begin in Contributor mode, in which Meta may train on the content. Settings says so.

**Grok Build: as the SDK is meant.** The [SDK](https://cursor.com/docs/api/sdk/typescript) is made for calling the agent from other code and has a sign-in for other products. Its licence says "All rights reserved. Use is subject to Cursor's Terms of Service", and nothing there expressly allows or forbids what Nua does. So Nua passes nothing of it on: the person gets it from the maker with a click, it is not changed, and they sign in themselves.

**For all of them:** the app names these programs only to say what runs, and never suggests that a plan is part of Nua. Their logos only show which is which. Where each comes from is in [Resources/Providers](../Resources/Providers/README.md). APIs and local models have no such question.

## Added models and keys without an app

OpenCode does the work for a model behind an address, and for a Claude or Codex key whose own app is not on this Mac (`apps/own.rs`). `answer_once` goes the same way.

- **Which OpenCode:** the person's own first, unless they turned it off or it fails the proof, for example because it is too old. Then the one Nua fetched.
- **Fetching it** (`apps/get.rs`) only happens after a click. One fixed version comes from its own releases on GitHub, about 114 MB. Size, SHA-256 and the signature of its makers are checked before it is ever started. It does not update itself: a new version comes with a new Nua.
- **An empty home for each chat.** `HOME` and `TMPDIR` are a new folder among the temporary files, and it goes with the chat. The person's settings, plugins, tool servers and sign-ins take no part. The folder is not in Nua's own, because OpenCode tells the model its path, and that would hold the person's name.
- **The key** is in the environment of that process. The configuration only says `{env:NUA_MODEL_KEY}`. With a made-up key, it was in none of the files OpenCode wrote.
- **The proof** is the same as for the apps, once for each version and style, because nothing of the person can change it.
- **A tool that is not ours** ends the task at once, also when a small model only made up its name.
- **Limits we add:** 60 steps, three equal steps with an equal result, and no more than two new tries when a service does not answer.

Measured on 2026-12-24 with version 2.6.7: it starts in 0.2 seconds, and the first request leaves after 0.8 seconds. It adds about 130 tokens to our instructions.

**Our own loop stays for two cases** in which OpenCode failed:

- **Ollama.** Its OpenAI-style address cannot set how much text it keeps, and 4,000 tokens on most Macs hold neither our tools nor a page. OpenCode only knows that address.
- **At most 24,000 tokens.** With 8,000, OpenCode shortens only when the server counts tokens. Otherwise it sent 78,000 characters. A small model that does not fill in its summary form also ends the whole task.

## Messages while an AI works

`engine/waiting.rs` has all of it. A message is sent now (`Delivery::NextStep`) or waits (`WhenDone`).

- **Sent now** it stands in the chat at once and is `unread`. It counts as read only when the AI's app says so (`taken`):

| AI | How it takes one | How we know |
| --- | --- | --- |
| Claude Code | A line on its input | It repeats the line with our id |
| Codex | `turn/steer` | `item/started` with the same words |
| OpenCode | `delivery: steer` | `session.inbox.delivered`, in order |
| Muse Code | `ifBusy: steer` | It never says. The mark goes when the answer ends |
| Grok Build | `run.steer`, words only. With files it becomes the next message | The SDK says so |
| Antigravity | Not during an answer. It becomes the next prompt | When we send it |
| Our own loop | With its next request, words only | When we send it |

- **What no AI got** when the work ends leaves the chat again and is the first of those that wait. So nothing is lost or sent twice.
- **Those that wait** are part of the chat's file, each with its files, tabs, skill, AI and mode. A message leaves the list and enters the chat in one save. Tabs are shared only when it goes out.
- **The list is paused** after anything but a finished answer, and after a restart. Only `send_waiting` or `send_waiting_now` go on.
- **It gives no permission:** it is no answer to a card, Full access ends before it begins, and the stricter of its own mode and the chat's holds.
- **Waits although it was to be sent now:** a skill, because it is a task of its own, and files for our own loop. The list says why.

## Other AI apps in Nua
Claude Code in a terminal and other apps can work here, once the person connected them. `src/outside` has the parts: `callers` says who is there, `bridge` is the small program `selancar-mcp`, `talk` the protocol. `engine/outside.rs` gives each connection a chat of its own (`Record.outside`), and every step of it goes through the same broker as those of an AI app that Nua starts. `ToolSet.outside` picks the tools. The app opens the door with `Core.open_door` and says who signed a program (`OutsideWatcher.program`).

- The other app starts our small program, which talks to Nua through a socket in a private folder. Nothing listens on the network, and a web page cannot reach it.
- The other app's settings hold only the path of a **pass**, never the secret, because people copy and publish such settings. Both sides prove that they know the secret, and neither sends it.
- macOS says which program is there and who signed it. What an app calls itself is never used. A stolen pass does not help another program.
- An AI app that Nua itself started gets nothing here, or it would have a second set of tools.
- They never get the tools for notes, memory or uploading.

**What it cannot stop,** because a program of a person can do what the person can:

- A program that starts the allowed app with orders of its own.
- An app that runs in Node or Python. macOS sees only Node, so any other script that finds the pass looks the same. The card says so.
- Code put into a program that is not signed with a hardened runtime.

So the gate does not trust an app that is inside either. It has the same gate and cards, and a lasting yes for Nua's own AI does not count for it.

### Replay
`Browser.perform` gets the id of the step, and the app keeps a small picture under it (`Sources/Nua/Replay`, `ReplayFiles` in `NuaCore`). The core knows nothing of the pictures, so no AI can get one.

- A cover is as wide as the page and has one color from around it. It is never a blur, and it never shows how long a word was. A typed secret is always the same number of dots.
- The page is asked where its private parts are before the picture and after it. When something moved in between, there is no picture.
- A frame of another site that holds something private or does not answer is covered, with all frames of the same site.
- **What cannot be known:** a private text that a page draws as a picture or on a canvas, a changed form of it such as the last four digits, and what another site says about it. Whether a covered text has one line or more can be seen.

### Sign in for AI
The tool `sign_in` takes only a tab. The core asks the app with `Browser.sign_in`, and the app looks at the page, the saved logins and the permissions of the person. `Ask` opens a card (`QuestionKind::SignIn`), which only the app closes with `turn_done`. The names on the card come from the app and never go through the core.

AI hears whether it worked, and nothing else. The tool takes no address, name or text, so nothing that gives AI orders can choose where a password goes.

| What could go wrong | What stops it |
| --- | --- |
| A lookalike address | A login counts only for exactly the saved scheme, name and port |
| A connection somebody can listen to | Only `https`, and never when the certificate has a problem |
| A frame, also one of the same site | Only the page itself gets anything |
| The page changes after the check | The script compares the address in the same moment in which it writes |
| A form that sends elsewhere | It has to send to the same site over `https`. One that would put the password into the address is sent as `post` |
| A field nobody sees, or a form for a new password | It gets nothing |
| AI reads the password from the page | The tab is closed for every AI before it is written, and opens after it is hidden. It then stays hidden in texts, addresses, pictures and Replay, also backwards or in base64 |
| A password too short to hide | One with fewer than 6 characters is only for the person |
| A locked account | Two tries for a site and four sign-ins in a task. After a failed one the card comes again |
| Auto or Full access | Neither skips the question. Only a permission given with Touch ID or the Mac's password counts |
| A routine | Only where the person chose **Always Here** |
| A site where most is at stake, such as a bank or mail (`DelicateSites`) | Only **Once**, and never in a routine. A site that is missing on the list is treated like any other |
| Another program writes itself a permission | **Always Here** lies in a part of the Keychain that only Nua can use. A build without our signature does not offer it |

Not in this version: other AI apps, private windows, Apple Passwords and extensions. There the person signs in.

**What stays open:** a site that is taken over can send its own password anywhere, as when a person types it. A page can show a changed form nobody thinks of, such as every second letter. If a site puts a password into its address, Nua keeps it out of the history and away from AI, but it may be in the saved state of the open tab.

## APIs and the own agent loop

One client speaks three styles: OpenAI (`/chat/completions`), Anthropic (`/messages`) and Ollama's own (`/api/chat`).

- **Ollama has its own style** because its OpenAI-style address cannot set how much text it keeps, and its default is about 4,000 tokens on this Mac. The core asks for 16,384 with 16 GB of memory, less or more with other sizes, and never more than the model can hold.
- **Addresses:** `http` only for this computer and the home network. Everything else needs `https`. Redirects are not followed, so a key never goes to another address. Local addresses never pass a proxy.
- **Finding local apps** looks at the usual ports of Ollama, LM Studio and similar apps, only on this computer and only when asked.
- **The Test step** checks the address, the key, the model, whether it can use a tool, and whether it sees a picture. It says in plain words what is wrong, and where the model runs.

The loop in `agent.rs` works with small models:

- Pages are text with numbered elements, in parts that fit the model. Old pages are dropped first, then old steps become one line each.
- A broken answer, a wrong number or a call written as text gets one retry with the reason. The second time in a row ends the answer.
- Three equal steps with an equal result end it. So does the limit of 60 steps, and then `goOn` continues.
- A model that cannot use tools gets the shared pages as text and is told that it can only read.

## Chats on disk

```
AI/skills/                  a folder for each skill, with its earlier versions: the same in every profile
AI/shared.json              switches, default AI, APIs, logins: the same in every profile
AI/layout.json              which way of keeping things this is
AI/in-use                   locked by the one Nua that uses the folder
AI/profiles/<id>/           settings.json, routines.json and chats/ of one profile
AI/before-profiles/         a copy of what was there before profiles had AI of their own
```

One engine only ever gets the folder, the connectors and the browser of its own profile, so there is no name an AI could say to reach another one. The browser side is made for one profile too, and never asked for another. Older data moves at the first start: it is copied, checked, and only then `layout.json` says that it is done. A crash in the middle begins again from the old files. The copy goes after three days.

Each chat has its own folder with one JSON file and copies of its attachments. Only the person's account can read it. Deleting stops the task, removes the folder, and deletes the session in OpenCode. The record keeps every message. For long chats, only what the AI gets is shortened: our loop writes a summary of at most 200 words once and keeps it with the chat. Claude Code, Codex and OpenCode shorten by themselves.

A chat that changes its AI is given to the new one as text. Where the messages were local before and would now go online, `sendsChatOnline` tells the app.

Not encrypted beyond FileVault. The browser's history is stored the same way.

## Choices made

| Choice | Why |
| --- | --- |
| Buying, signing in and deleting an account have only **Allow once** and **Don't allow** | A mistake there cannot be taken back |
| **Allow once** for ordinary clicks covers that site for the task | It asks once for each site, not for each click |
| Answers to a card count only for exactly what the card showed | A page could change the button behind an open card |
| Codex thinks with "medium" if nothing is chosen | The person's own setting is made for code and can use up a plan quickly |
| An AI app stays ready for five minutes after an answer | The next message starts at once, and memory is free afterwards |
| Files larger than 20 MB are refused | Providers refuse them anyway |
| `UniFFI` 0.33 for the binding | Maintained by Mozilla, used in Firefox, supports async both ways. MPL-2.0 fits GPL-3.0 |
| The Mac's own secure connections instead of a bundled library | Follows the Mac's certificates and stays small |

All dependencies are MIT, Apache-2.0, BSD, ISC, Zlib, Unicode or MPL-2.0, which all fit GPL-3.0. `scripts/licenses.py` writes them into `Resources/AI-core-LICENSES.txt`, which comes with the app, and `make check` fails when a crate changed and the list did not.

## Known limits

- The check who connects to the tool server is written for the Mac. On other systems it lets nobody in, so Claude Code and OpenCode do not work there yet.
- The list of important words helps, but a page can call its buy button "Next". The form around it, its price and its fields are checked as well. Still, only the app's facts can be as good as the page is honest.
- A signed-in site is known only as well as the app knows it.
- While OpenCode waits for a busy provider, it tries again by itself for up to some minutes. The chat shows "Thinking" during that time.
- A page can send something that stands nowhere on it, because its script decides. A shop can charge another amount than its page says. The card shows what the page shows and holds, and no browser can know more before it happens.
- Tests for people (captchas) are recognised as their makers document them. This was only tried on made-up copies.
- AI goes through the person's own address, so it stays below about 100 pages of a site in five minutes, where common firewalls begin to stop. The numbers are in `SitePace.swift`. Nothing imitates a person: the pointer goes straight to its target.
