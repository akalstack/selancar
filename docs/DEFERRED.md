# Waiting for the owner

Things that could not be finished without the owner, another device or a paid account. Work goes on around them. Each stage adds to its own section, with one line on what is needed and what was done meanwhile.

**Rule since 2026-12-23:** the owner asked for all stages to go on without stopping. A stage no longer waits for the owner's approval. Whatever is blocked is written here, with a sensible choice made for now, and the next part starts.

## Needs approval first
- Publishing a build or a release, or spending money
- Anything sent to other people or services in the owner's name

## Made-up data of tests in the real folder
- [ ] **Look at your profiles in Selancar.** On 2026-12-23 window tests wrote into `~/Library/Application Support/Selancar`, the last time at 21:26, see [the findings](stage-4d-findings.md#tests-reached-the-real-selancar-folder). A profile "Work" or tabs with an address like `127.0.0.1` are from the tests. Tabs and profiles of your own from before may have been replaced there. Nothing in the folder was read, repaired or deleted since. If nothing of yours is in it, move the folder to the Trash while Selancar is closed. **Until a checkout has this fix, its window tests still do it**

## Stage 0A and 0C
- [ ] Approve the feel of the motion, new tab, chat and setup
- [ ] Look at the open address bar, the tab list, the AI choice and the glass sidebar. Built as described, and pictures are in the report
- [ ] Listen to it with VoiceOver, and try Increase Contrast. Labels are tested, but nobody has listened yet
- [x] Measure again on a calm Mac. Done on 2026-12-23, see [the findings](stage-4-findings.md#smoothness)

## Stage 0B
- [ ] **The Chromium build for Intel. Deferred by the owner on 2026-12-23: Apple silicon first, all of it complete.** It ran for about an hour with version 160.0.8195.45, without an error, and got through 42,000 of 120,000 steps. The begun build (4.4 GB) is kept in `out/x64` and can be deleted at any time. To go on, with nothing else heavy running: `JOBS=4 scripts/chromium/build.sh x64`, then `make build`, `scripts/chromium/bundle.sh x64`, and `ENGINE_ARCH=x86_64 APP=build/chromium-x64/Selancar.app scripts/check-engine.sh intel` for the check under Rosetta. A newer version of Chromium starts it from the beginning
- [ ] Test on a real Intel Mac
- [ ] Try the Chromium version by hand for a while, on real sites and with real input methods. So far a program typed and clicked on local test pages, behind a locked screen
- [ ] A Mac or build machine with at least 32 GB of memory for the official, fully optimized build. This Mac has too little
- [x] A real signature for the app with Chromium. Done on 2026-12-23 with `scripts/with-signature.sh`, see [the findings](stage-4l-findings.md)

## Stage 4K
- [ ] Ask a real AI with your plan, and a small local model, to compare two products and to show a list to choose from. Both should come as cards. The checks used a pretend AI

## Stage 4L
- [x] **Ask Apple to add Selancar to the browsers that may use Apple Passwords.** Sent on 2026-12-23 with the owner's yes: https://github.com/apple/password-manager-resources/issues/2003. It works only after Apple adds it and a later macOS update brings the change
- [ ] When the first public build exists: add the website and the link to the signed and notarized download to that request. Apple's form for a pull request requires both, so Apple may wait for them. Any answer in public goes out only with the owner's yes. The names and the extension folder in it must not change any more
- [ ] **Passkeys from Apple Passwords.** Apple has to give its permission for browsers (`com.apple.developer.web-browser.public-key-credential`, a separate form for macOS). The form asks for an organization's developer account, and the current certificate is in a person's name. Decide whether akalstack gets an account as an organization. Others report long waits, so ask early. Passkeys kept by Selancar, on a phone and on security keys do not wait for this
- [ ] **Apple Passwords with Apple's real program.** Built and tested against a pretend one, because macOS ends the real one until Apple has added Selancar. Until then the choice says "Not available yet", and it starts to work by itself. Then try: the six digits, filling in, a one-time code, saving (Apple's own window should ask), and whether `www.` in front of a site matters to it. How codes and saving look was read from open projects and never seen answered
- [ ] **Bitwarden with a real vault**, by hand: install it from the Chrome Web Store, sign in, save, fill in, a passkey, and unlock with Touch ID through its desktop app. In Selancar only loading it was tested, see [the findings](stage-4l-findings.md#bitwarden). Touch ID needs the desktop app with an account, and that app is the owner's. The way it uses, a helper program with the name `com.8bit.bitwarden`, passed with a made-up helper
- [ ] The full run of tests for this stage, and the open points in [the findings](stage-4l-findings.md#not-tested-on-2026-12-23). No owner needed
- [ ] **Import passwords from your real Chrome once.** It was only tested with made-up ones. Look at these: the question of macOS after our own explanation, whether both the passwords of this Mac and of your Google account arrive, and then change one in Chrome and press **Import Again**
- [ ] Import a file exported from the real Google Password Manager, and let Selancar move it to the Trash. Only made-up files were used

## Stage 1
- [ ] Use Selancar as the main browser for one week
- [x] Decide on the patent licenses for H.264 and AAC. Decided on 2026-12-24: only the Mac's own players, none of ours in the public version
- [ ] Try split view, dragging and the sidebar that slides out by hand. So far only recordings and pictures were checked, with a pretend pointer
- [ ] Listen to groups, the tab list and split view with VoiceOver. Labels and actions are there, but nobody has listened yet
- [ ] Try the tabs with real sites that show unread counts. Only a local test page was used
- [ ] Import from your real Chrome once, in Settings or with **Import from Another Browser** in the command bar. It was only tested with made-up profiles, because the real one is private. Open tabs are the part to look at: their format is not documented by Chrome
- [ ] Let a real site ask for the camera, the microphone and the location, for example a test call. macOS shows its own question first, and nobody was there to answer it. The card and what follows from the answer were tested with a pretend question
- [ ] Drag a tab out of the window, and onto another window. It was tested with a pretend pointer while the Mac was locked, so the moved page was only seen in a picture of its engine, not on the screen
- [ ] Print one page. The print window opens, but nothing was sent to a printer
- [ ] Listen to the find bar, the Library and the question of a site with VoiceOver

Waits for Chromium, see [the findings](stage-1-findings.md#what-changes-with-chromium):
- [x] Saving and filling passwords, and importing them. Done with [Stage 4L](stage-4l-findings.md)
- [x] Notifications of websites, while Selancar runs. Built with Stage 4S
- [x] Extensions. Done with [Stage 4L](stage-4l-findings.md)
- [ ] Chromium's own Memory Saver, and the comparison of 100 tabs with Chrome

Can go on without the owner, in a later part of Stage 1:
- [ ] Watch the new movements with the screen unlocked. They were measured on a calm Mac behind a locked one
- [ ] Unread counts that a site only draws into its icon. Selancar only shows a dot, and only when the address of the icon says that something is new

## Stage 2
- [ ] Confirm that each AI provider's terms allow using its installed app and login this way. What they say is in [ai-core.md](ai-core.md#what-the-providers-terms-say). Codex and OpenCode look allowed. **Claude Code is unclear**: ask Anthropic before a public release. Meanwhile it is built in and works
- [ ] Look at the step Search in setup and at Settings > General > Search, light and dark: whether all six icons are sharp and can be seen. The icons of Ecosia (48 pixels) and Startpage (64) come from their own sites, because neither has a page with files for others. A larger one would need a message to them. If an owner of an icon objects, `EngineIcon` can show a letter instead. The full order of the engines is new for each person, so yours differs from that of others
- [ ] **Try Quick Links with your own work.** Open one ticket, then type the code of another. Look at **Make a Quick Link…** and at Settings > General > Quick Links. One public ticket was tried on 2026-12-24 and worked, no site that needs a sign-in. Not taken over on import: keyword bookmarks of Firefox and site searches of Chrome, because the readers of the import do not see them
- [ ] **Search once with Brave Search.** On 2026-12-24 it asked an empty profile "Verifying you're not a bot", with one button. The address was right, and the other five showed their results at once. Press the button once and see whether it asks again. If it does so every time, other people will meet it too
- [ ] **Grok Build:** press Get and Sign In in Settings > AI, and try a real task, a message in the middle of it, and Sign Out. The real SDK was only tried against a pretend service, without a sign-in. Look at a plan that has only Auto too
- [ ] **Ask a lawyer about the SDK of Grok Build** before a release. Its licence is "All rights reserved", under Cursor's Terms of Service. Selancar is GPL, passes nothing of it on, and fetches it from the maker after a click. Is that fine for both sides?
- [ ] **Muse:** install Muse Code, sign in (`muse`) and try a real task. It is built in from its documents and was only played with a pretend program. Its row in Settings then says whether the check of its tools passes. Look at how Muse Code says that nobody is signed in
- [ ] **Antigravity:** press Sign In in Settings > AI, paste the code from Google's page, and try a real task. Look whether a chat finds the login, because Selancar gives the program an empty folder of its own and relies on the login being in the Keychain. Its tools and the start of the sign-in were tried with the real program, a real login was not
- [ ] **Sign in to Codex from setup or Settings** with a real account, once with Selancar as the default browser and once with another. Only tried with pretend programs. Claude and Muse show their command for Terminal instead: Anthropic's terms do not let other products offer its login, and Meta has to be asked
- [ ] Ask Meta whether a plan may be used through Selancar. Their login is "for use with Muse Code only", and Selancar uses the unmodified Muse Code.
- [ ] A real task with Codex. The plan's limit is used up until 2027-01-05. It passed with a pretend model
- [ ] Decide whether our own small agent loop goes too. It is only used for Ollama and for models with at most 24,000 tokens, where OpenCode 2.6.7 fails. The way out for Ollama would be a copy of the model with more room, made on the person's Mac through `/api/create`. The reasons are in [ai-core.md](ai-core.md#added-models-and-keys-without-an-app)
- [ ] A real task with OpenCode. Its free models were at their limit or did not answer. It passed with a pretend model
- [ ] A real task with a local model. Ollama is installed but has no model, and none was to be downloaded. LM Studio is not installed. Both passed against a pretend server
- [ ] A real task with an API key of OpenAI or Anthropic
- [ ] Run the core on a real Intel Mac. It is built for Intel, but only ran on Apple silicon
- [ ] Try the ready prompts in your real Gmail, Outlook, Google Calendar, GitHub, Notion and Slack. They were only tried on local test pages, because the real sites need your accounts. They end in a draft and never send
- [ ] Watch AI work with the screen unlocked, and take over in the middle. So far only recordings and pictures were checked
- [ ] Listen to a chat, a card and the permission list with VoiceOver. Labels are there, but nobody has listened yet

Waits for Chromium, see [the findings](stage-2-findings.md#what-an-engine-must-support):
- [ ] Reading and using frames from other sites, such as some payment and login boxes
- [ ] Real clicks. Clicks are made by a script now, and a few sites refuse those

## Stage 3
What was built and tried is in [the findings](stage-3-findings.md), and the steps are in [releasing.md](releasing.md).

- [ ] Sign and notarize with the real certificate. The owner has the Apple Developer account, the certificate and a key for notarization (2026-12-23). The release script is ready, and was only practiced without them. This no longer waits for the owner. Publishing still does
- [ ] Keep a second copy of the real key for updates in another safe place, such as a password manager. The key was made on 2026-12-24 and lies on the owner's Mac, outside the repository
- [x] An address and a host for the feed, the downloads and the website. Decided on 2026-12-24: Cloudflare, with `selancar.akalstack.com` for the website and `selancar-downloads.akalstack.com` for the feed and the files. The store for files is there and empty
- [ ] Approve the public download. The website is online since 2026-12-24 at https://selancar.akalstack.com, and its download button says that it is not out yet
- [ ] Take the website's pictures again on a Retina screen, with `scripts/site-pictures.sh`
- [ ] A lawyer for the contributor agreement and the privacy page. Drafts of both are there, marked as drafts. They need akalstack's legal name, a contact and the host
- [ ] Trademark check for the name
- [ ] Import once from your real Safari, Firefox, Arc and Dia. Only made-up profiles were used, because the real ones are private. The open tabs of Safari and everything in Arc and Dia are not documented by their makers
- [ ] Two or three people who never saw Selancar, for the first day: install, import, browse, update
- [ ] Test on a real Intel Mac, with and without an update
- [x] Remove the pretend keychain when the app with Chromium is signed. Done on 2026-12-23. Only tests still use it
- [ ] Decide who watches Chromium's security releases, and a machine that can build them within 72 hours

## Stage 4T
- [ ] Look at the command window (Shift-Command-P) over a light and a dark page: whether the page behind it is dark enough, and whether the first list has what you need
- [ ] Send an address and a question from there, and an address from a new tab, and look at the way they take. The films of the plan are not made yet, because pictures are paused. They belong to the run at the very end, with the tests that were written and not run

## Stage 4Q
- [ ] **Send a message while each real AI works**, once with Return and once with a file. It was only built from what the apps document and compiled. The run at the very end tries it with pretend ones. Muse Code never says when a message was read, so its line stays until the answer ends
- [ ] Look at the list of waiting messages above the input, and drag one. Hold Send while AI works, and see whether the choice opens where you expect it
- [ ] Listen to it with VoiceOver: "Sent", "Waits until AI is done" and "AI read your message"

## Stage 4O
Tests and measurements were stopped by the owner on 2026-12-23, to run once everything is on main. What was run before and what was not is in [the findings](stage-4o-findings.md#not-tested-and-not-measured).

- [ ] Run the tests of the typing work, first `make test ONLY=InputBoxTests`, `ONLY=TypingTests` and `ONLY=SkillTests`, then `make test-all`
- [ ] Measure again on a calm Mac with `make typing`, `ARGS=--much` and `ARGS="--much --busy"`, in the release build and in `make dev`. Movements too, with `make bench`
- [ ] Type a Japanese or Chinese word, dictate, and listen with VoiceOver, in the address bar, a new tab and a chat. Only composing was tested, by a program
- [ ] The search in the password settings still filters while the list is drawn. It is fast with a few hundred passwords and was not measured with thousands
- [ ] The Library builds up to 200 rows after a letter, and the list of tasks sorts all chats twice for each. Look here first if the search in bookmarks, history or tasks is late on a busy Mac

## Stage 4: smoothness, accessibility, battery
What was changed and measured is in [the findings](stage-4-findings.md).

- [ ] Look at the movements on an unlocked screen, best on one with 120 Hz. `make bench` plays all of them and prints the table. It takes several minutes. Leave the Mac alone meanwhile
- [ ] Listen with VoiceOver for ten minutes: the tabs, a chat with an approval card, find, Settings. Tests read the same names and actions, but nobody has listened
- [ ] Say whether chats should have a text size of their own. macOS has no such setting for apps of other makers. Meanwhile pages can be zoomed, chats cannot
- [ ] `make idle` on a Mac that runs on its battery, and one start right after a restart of the Mac

## Stage 4B
What was built and tried is in [the findings](stage-4b-findings.md).

- [ ] Try one or two connectors you really use, with their sign-in. Only pretend ones were used so far
- [ ] A public page that describes Selancar to sign-in services (a "client ID metadata document"). It needs the website. Until then, a service that does not let new apps sign up by themselves asks for a client ID, which can be entered in Settings
- [ ] Two weeks of routines running, with the Mac asleep at night
- [ ] Say yes to notifications when Selancar asks, and see one arrive from a routine

## Stage 4C
What was built and tried is in [the findings](stage-4c-findings.md).

- [ ] Look at the icon in your own menu bar, in light, dark and tinted, while a routine works and while one waits for an answer
- [ ] Turn on **Open at login** in the installed app and log in once. No window and no Dock icon should appear
- [ ] Log out and shut down once with only the icon there. Nothing should hold it up
- [ ] Two weeks with **Keep routines running after I quit**, with the Mac asleep at night
- [ ] When Chromium is the engine: the first and the third point under "What Chromium needs for the same", which are the memory it takes with only the icon there, and pages of a run without a window. The other two are built

## Stage 4D
What was built and tried is in [the findings](stage-4d-findings.md).

- [x] Where the Gallery's list will be on the internet: `https://selancar-downloads.akalstack.com/gallery/`, decided on 2026-12-24. Nothing is there yet, so `SelancarGalleryAddress` in Info.plist stays empty until the first list is up
- [ ] A key pair for the Gallery. Make it on your own Mac, keep the private half outside the repository like the key for updates, and put the public half into `SelancarGalleryKey`. `scripts/gallery.py --sign <file>` prints it
- [ ] Read the 24 skills once, as a person who did not write them
- [ ] Add one or two of the 10 connectors that you really use, and sign in
- [ ] Choose your own notes folder for a week, and look at what AI finds there
- [x] The same watcher for errors of a page with Chromium. Built with Stage 4S
- [ ] The app's list of licenses has to name the crates of the AI core too

## Stage 4H
What was built, decided and measured is in [the findings](stage-4h-findings.md).

- [ ] Swipe on the sidebar with your own trackpad, slowly, quickly, and turning back halfway. So far a program moved the fingers
- [ ] Control-1 to Control-9 do nothing when macOS uses them for its desktops. Then choose others in Settings > Shortcuts
- [ ] Films and `make bench` with the screen unlocked. It was locked during all of Stage 4H, so web pages are white in the films and nothing was measured
- [ ] VoiceOver: listen once to the list of tasks, the live picture and the status line
- [x] Built with Stage 4S. It waited for Chromium's bridge: muting a page, **Open Link in Work** in the menu of a link, and "Always open this site in" for a clicked link. All three work with WebKit. In the version with Chromium, typed addresses, tabs and links from other apps already follow the rule
- [ ] Look at the live picture of a task's page in the version with Chromium

## Stage 4P
- [ ] **Look at the eight themes**, light and dark: View > Customize Theme and New Tab. Their colors were chosen by numbers and every one can be read, but nobody has looked at them, because no pictures were wanted meanwhile. Say which ones to change or drop

## Stage 4AC
- [ ] **Look at the colored themes** in light and dark, with the slider at both ends and with several colors: Customize > Theme. Every text is measured, but nobody has looked at them yet. The redesign chooses the final colors of the ready ones
- [ ] **Look at the app icon in the Dock** with **Match the Theme** and the ready ones: Settings > Appearance > App icon. It changes only while Selancar runs. The icon in Finder stays
- [ ] **Look at the six whole themes**, light and dark: Gallery > Themes. Night City and Cherry Blossom are painted with Antigravity, see `Resources/Themes`. Rainy Day, Arcade, Paper and Deep Sea keep the pictures we drew until theirs are painted: six are missing, and the plan for pictures opens again on 2026-12-31, about 18:05. Say which ones to change or drop
- [ ] **Make the first real picture with Codex, and one with Antigravity:** Customize > Make your own, for example "a rainy harbor at night". Both were tried only with made-up sign-ins, so no plan was used. Look whether the picture comes, and whether Antigravity finds its sign-in: it runs shut off from your folders, and only its own files and the Keychain are open to it
- [ ] **Wikimedia Commons** asks every program for its name and a contact. Selancar says its name and its website, nothing about the person. Say if you want an address there. Its search was too busy on 2026-12-24, so the reader follows their documentation and has not been seen with a real answer
- [ ] **Pictures from Grok Build** are not offered. The kit names a picture tool, but nothing without a sign-in shows that it gets only the description

## Stage 4X
Checked on the web on 2026-12-23, without legal advice.

- [ ] **Ask castLabs for the price and the steps of a check for Widevine** (3pl@castlabs.com). Google itself answers that browsers go through such partners. After the check, castLabs' service signs each build. The price is not public: people in forums name about 9,000 to 10,000 dollars, which nobody has confirmed. Helium asked Google in October 2025 and had it in December 2026, Zen is still waiting, so ask early. Nothing is sent, signed or paid without the owner. Sources: [castLabs on custom browsers](https://github.com/castlabs/electron-releases/wiki/EVS#3pl), [Helium's request](https://github.com/imputnet/helium/issues/116)
- [ ] **Try your own streaming services with protected playback**, such as Netflix. On 2026-12-23 Spotify and Apple TV played in Selancar, after Apple TV had shown an error once whose reason is open. The rest needs your subscription
- [x] **Where the list of sites for protected playback is fetched from.** From this repository, which is public since 2026-12-24
- [ ] **Protected playback on Windows, with Stage 6.** Check on a real PC which protection WebView2 offers to other apps, and whether extensions, passkeys and real clicks work in it. Its official pages do not say this clearly
- [ ] **Patents of H.264, AAC and HEVC before the first public download.** Selancar will use only the Mac's own players (decided on 2026-12-24). Ask the lawyer whether that is enough. Via LA's pages do not say how a browser is treated that uses the players of the system
- [ ] **A key and terms for Google's list of dangerous sites.** The key belongs to whoever publishes the app. Check whether its free terms fit an app with a paid plan. It goes into `SELANCAR_SAFE_BROWSING_KEY` when building ([releasing](releasing.md#every-release)). Until then the warnings are only tried with made-up sites that Chromium is told to treat as dangerous, and Settings says that this build has no list
- [ ] **Notifications of sites that are closed** go through Google's push service. It needs a key of whoever publishes the app, as the list of dangerous sites does. While Selancar runs, an open site can show them without it
- [ ] **Try your everyday sites once** and what needs a real thing plugged in. [everyday-sites.md](everyday-sites.md) has the list: Meet, Zoom, WhatsApp, YouTube, Spotify, Netflix, Google Docs, your bank and a shop, and below it passkeys on a phone or a key, USB and Bluetooth devices, a card with Touch ID and a proxy
- [ ] **A SOCKS5 proxy with a password** does not work, because Chromium cannot sign in there. Selancar says so and offers no field for it. HTTP and HTTPS proxies take one
- [ ] **Tell macOS that Selancar is the default browser** in Settings, General. macOS asks you itself. Nothing here ever changed it on this Mac
- [ ] **Media keys, full screen video and VoiceOver**, with the screen unlocked: play a song, press the keys of the keyboard and of your headphones, make a film full screen, and listen once to the player and the Solve window
- [ ] **The makers' test pages for CAPTCHAs.** Selancar was only tried with made-up copies. Open the demo pages of reCAPTCHA, hCaptcha and Turnstile in a task once, and see that **Solve** comes and AI goes on after you did it
- [ ] **Limits that stay for now:** the window of a floating video looks like Chromium's and closes without gliding back, H.264 with 10 bits or full color does not play, and calls send H.264 only when the Mac's encoder is free
- [ ] A real call with your own camera, microphone and headphones, such as Google Meet, and sharing the screen once. macOS asks for permission first

- [ ] **Packages with your own accounts:** set up GitHub (a key), Jira and Confluence, Linear, Notion and Todoist once from their pages in the Gallery, and start one skill of each. The new skills for Jira, Confluence, Linear, Todoist and Outlook, and those of Engineering, Product, Office and Study, were written without a real account, so none of them was tried on a real site
- [ ] **Slack and Gmail have no connector.** The one of Slack lets in only apps that were registered there, so the skills use the website. Register an app for Selancar at Slack if you want it

## Tests
How they work is in [testing.md](testing.md).

- [ ] **GitHub runs the tests only for pull requests and by hand, as before.** Work goes straight to main, so nobody but the person who pushes has run them. A run for every push to main would find what they missed, and costs minutes of a paid Mac runner while the repository is private. Chosen for now: no added cost
- [ ] `make test ONLY=updates` works only from the login session, such as Terminal. Started by an agent in the background it fails, whatever the code. The thread of Stage 4C saw all 33 checks pass in the login session on 2026-12-23. Run it once in a Terminal of your own before a release
- [ ] 830 small settings files of old test runs are left in `~/Library/Preferences` (`com.akalstack.selancar.scratch.*`). They can be deleted. New runs leave none
- [ ] On macOS 27, SwiftUI can ask a text field for its own name without end while it comes in, and the app crashes. Seen once in about 40 test runs, inside Apple's code, so it could also happen to somebody with VoiceOver. The tests now look when nothing moves. It is worth a report to Apple, which needs the owner's account
- [ ] **Two tests of routines can fail when the Mac is very busy:** `a_run_that_was_cut_off_starts_again_only_if_it_did_nothing` and `off_means_off_and_removing_leaves_nothing`, seen once in 7 runs, at a load of about 20. They say "It took longer than 10 minutes", because the ten minutes of a routine last only about 12 seconds in `Days` of `core/tests/it/routines.rs` (`Pace`), and the pretend AI answers for real. Where the limit itself is not tested, it should be longer. Not corrected yet, because tests were stopped on 2026-12-23
- [ ] The full run after all branches are on main. Stopped before it was done: ten full runs in a row (six ended, all passed), the times before and after side by side, and `make test ONLY=engine`

## Stage 4AA
- [ ] One real task with a real AI and a real plan that compares a few pages, and a look at the icons below the live picture and at **Show all**

## Stage 4E
- [ ] **Turn on Press Skip on YouTube** (Gallery, Macros) and watch something with an ad. Selancar was only tried with made-up players
- [ ] Turn on **Refuse optional cookies** on two or three sites you visit. The words of their buttons differ, and one that is missing can be added under Edit
- [ ] Make a routine of one of your macros (Settings, Macros, ···, Make a Routine…), and look the next day whether it ran. The checks ran it only on made-up pages and with a clock that a test moves
- [ ] Record one macro of your own work, and let AI run it once with a real plan

## Stage 4F
- [ ] Use Selancar in Indonesian for a day (Settings, General, Language) and say which words sound wrong. The least sure ones stand at the end of [languages.md](languages.md)
- [ ] Look at it once: the checks measure that no word is cut in a large and in the smallest window, but not whether a line that wraps looks good
- [ ] The website in Indonesian, when you want it. [languages.md](languages.md) says what it needs

## Stage 4G
- [ ] **Connect your own Claude Code:** Settings, AI, Other AI apps in Selancar, Connect… beside Claude Code. It shows the command first. Then start `claude` again and ask it to read a page in Selancar: a card asks once, with Ask before acting chosen. The same works for Codex, OpenCode, Claude and Cursor. The real Claude Code did a small task this way with a pretend model. With a real model it uses your plan, so that is yours to try
- [ ] Let AI do something on two or three of your own sites and look at its **Replay**: is anything readable that should be covered? The checks used made-up pages
- [ ] For Ramu and other apps, choose Another AI app and paste the text into their MCP settings

## Stage 4J
- [ ] **Let AI sign in once on a site of your own** where you saved the login in Selancar: ask for something behind the sign-in, choose Sign In Once and confirm with Touch ID. The checks used made-up pages and no real Touch ID, because a script has no finger. If a site does not take it, note which one: some want presses that only a person makes
- [ ] Renew Apple's profile for Selancar before its certificate ends in December 2027, see [releasing](releasing.md)
- [ ] Codes and passkeys stay with you, as the plan says. Whether Selancar should fill in codes for AI as well is a later choice of yours

## Stage 4AE
- [ ] **Import once from the browser you really use.** Look at which sites are signed in, which ask again, and whether signing out in one browser ends it in the other. Only made-up browsers were used
- [x] Do the folders of other browsers open after Allow Access? Yes, the owner tried it on macOS 27 on 2026-12-25 with `Tools/FolderAccess`
- [ ] After a restart of the Mac, open `build/Folder Access.app` once more: do the rows still say Open? Settings asks again if not, so nothing breaks

## Stage 4AG
- [ ] **Ask DuckDuckGo whether its suggestions may stand beside a Google search.** You wished for it. Its rules forbid to "display any portion of the services within another service" (https://duckduckgo.com/acceptable-use), so it is not built. Google itself could be asked the same for its own suggestions
- [ ] Read Ecosia's terms in a normal browser. Their page turned the look-up away

## Stage 4AH
- [ ] **Open the developer tools on a second screen with another scale** and press something in the page and in the tools: it should land where the pointer is. This Mac had only one screen for the checks
- [ ] Drag the edge between a page and its tools with a real trackpad. The handle should come after a short rest, and the page follows the edge

## Stage 4AJ
Services that let Selancar in only after you registered it or asked them. Until then their button is **Open**, and AI works on the website. Nothing was registered, asked or accepted for you. Read on 2026-12-25; where no price is named, none was found.

- [ ] **Decide about secrets first.** Asana, HubSpot, Canva and the web sign-in of GitHub give the app a secret, and a secret inside a Mac app can be read by everybody. Either a small service of yours keeps it, or these stay on their websites. GitHub also has a sign-in without one, with a code to type in
- [ ] **GitHub:** a form with name, homepage and return address. No review, no fee. Until then it takes a key the person makes
- [ ] **Asana:** a form with name, kind "MCP app", return address and who may use it. For every workspace a review with icon, pictures, descriptions, company details, a support page and a privacy policy. Free
- [ ] **HubSpot:** a free developer account, then name, description, return address and icon. No review is mentioned
- [ ] **Canva:** its Developer Portal, with Canva MCP turned on. It takes no product that competes with Canva
- [ ] **Google** (Gmail, Calendar, Drive, Chat): a project in Google Cloud, a homepage on a domain of yours, a privacy policy, a reason for each right and a video. Mail, files and messages can need a yearly security check by an outside company, which names the price itself. About six weeks. Up to 100 people can use it before that, with a warning
- [ ] **Zoom:** an app for everybody is reviewed: results of security tests, documents and a privacy policy. Three to four working days
- [ ] **Slack:** only through its marketplace: at least ten active workspaces, a website, privacy policy, support, a video and test accounts. Ten working days, then up to ten weeks. Ask Slack first whether an app that only reads for the person counts
- [ ] **Dropbox:** ask its support to be trusted, or register an app, which needs its approval after 50 people. It may say no without a reason
- [ ] **Figma:** a waiting list with a form. It wants apps that can also write back
- [ ] **Salesforce, Outlook, Teams and SharePoint:** nothing for you to do. An administrator of each company sets it up, and pays by use
- [ ] Connect one or two real services with an account of yours, such as Notion or Linear, sign out and in again
- [ ] Read the full terms of Sentry and Todoist before the public beta

## Stage 4AI
- [ ] **Make and use a real passkey** of this Mac with Touch ID on a site of yours that you can also enter in another way. The checks have no finger, so they use a made-up page that does not ask for one
- [ ] **Bring a file with passwords into your real Bitwarden.** The checks use made-up entries, without an account
- [ ] **Extensions with an account of yours (Stage 4AD):** sign in to the extensions of ChatGPT and Claude in Selancar and let each do a small task in a tab. How far they come without an account is in the findings of [Stage 4AD](stage-4ad-findings.md). Anthropic supports only Chrome, so Claude may refuse, and Selancar does not get around that
- [ ] **One more real password extension beside Bitwarden,** such as 1Password or Proton Pass. 1Password's app for the Mac only talks to browsers it knows or that you add in its Settings, Browser, Add Browser, and wants the browser signed ([source](https://support.1password.com/additional-browsers/)). So it needs the signed Selancar in Applications

## Stage 4I
- [ ] Press firmly on a link on a real trackpad: its page should open over the one you read, and letting go should not follow the link. A script cannot press a trackpad
- [ ] Make Selancar the default browser of this Mac and click a link in another app, such as a chat: it should open in a small window. The checks hand Selancar the same event of macOS without changing your default browser
- [ ] Translate a page from a language macOS has not loaded yet, such as Thai: macOS should ask in the window, load it and then translate. Loading a language is a change of your Mac, so it was not tried
- [ ] Try the translation on macOS 15 and on macOS 26 before 26.4, where macOS translates in another way. This Mac has only the newest

## Stage 4AM
- [ ] Pin your calendar, rest the pointer on it and choose **Show Events**: macOS asks for your calendars, and only you can answer. Then look whether the events, a repeating one and **Join** are right, also after you take the permission away in System Settings. All tests use made-up calendars
- [ ] With GitHub connected under Settings, Gallery: rest the pointer on a pinned github.com and compare the numbers with GitHub. This needs your sign-in

## Stage 5
- [ ] The phone app's license
- [ ] An iPhone and an Android phone for testing, and the store accounts
- [ ] The link service's own Cloudflare account and address

## Intel Macs
**Deferred by the owner on 2026-12-23.** Apple silicon first, all of it complete. The points about Intel in the stages above wait for this too. Everyday builds make only the Apple silicon version.

## Stage 6
**Deferred as a whole by the owner on 2026-12-23.** No Windows or Linux builds, interface or build machines until the owner says so. Shared code still stays free of Mac-only parts where that costs nothing extra.

- [ ] Windows and Linux computers for building and testing
