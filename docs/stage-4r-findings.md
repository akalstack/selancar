# Stages 4V, 4X, 4R and 4Z: media, everyday sites, real clicks and actions of sites
Built and tried on 2026-12-25 with our Chromium 160 on an M4, on test pages that this Mac serves itself. No real site, account, camera or microphone was used. The screen was locked all the time.

## What was tried
`scripts/check-engine.sh chromium --parts <name>`, one part after the other.

| Part | What it proves | Checks |
| --- | --- | --- |
| `media` | A song, a film, a live stream, a call and two at once. The player goes when its tab is in view, the name in Control Center is the player's, and a private song's name is in neither | 35 |
| `codecs` | H.264, HEVC and AAC in files, HLS and Media Source, sound for scripts, recording, and a call with H.264 | 24 |
| `calls`, `video` | Devices that change in a call, sharing, floating, protected video in the Mac's engine | 40 |
| `warnings`, `proxy` | Dangerous sites and broken certificates, and that no name is looked up past the proxy | 32 |
| `forms`, `passkeys`, `passwords` | Addresses, cards, passkeys and logins on our own cards | 91 |
| `hands` | Clicks, keys, choosing and scrolling on pages that ignore scripts, in hidden tabs and frames of other sites, and the made-up tests for people | 56 |
| `offers` | Actions of a page: honest, slow, broken, endless and hostile ones | 20 |
| `solve` | Three tasks that wait at once, solved over the person's page by a click, by the keyboard alone and in a window of 620 points | 19 |

## What it found
- **Files that can change the Mac were not held back.** Switching off Google's check of downloads had switched off Chromium's own list of dangerous kinds too. The list works again, and nothing is sent.
- **Forms had no settings.** The part that joins both engines hid the addresses and cards of Chromium.
- **A site without encryption crashed the app,** because Chromium wanted to open a window of its own. That window is off. Our warning takes its place.
- **Plain AAC files had no length and no rate,** and calls could not send H.264. Both are small patches.
- **The Solve window cut off the button** of a page that is nothing but a test when it stood at the side. It now goes to what can be pressed.

## Real clicks
- **How:** through Chromium's own input for the page. The checks before a step are the same as before: the gate, blocked password and card fields, and nothing lying over the target.
- **The wheel** is only used when a script's scrolling did nothing. There is no tool that only rests the pointer, because no page needed one.
- **No disguise:** the pointer goes straight to its target. Nothing imitates a hand, changes the browser's name or tells a site something false.
- **After a person's turn in a test** AI stays out of the frames of other sites on that page.

### The pace on one site
Common firewalls stop at about 100 pages in five minutes from one address, and the person uses the same one. So AI stays below it, and all tasks together share it.

| | |
| --- | --- |
| Pages | 8 at once, then one every 4 seconds, which is at most 83 in five minutes. Two load together |
| Steps | 20 at once, then one a second |
| "Too many requests" | As long as the site says. Without a time 30 seconds, and twice as long each time, up to 10 minutes. Up to 45 seconds AI waits without a word |
| Turned away three times (401, 403) | The site rests for 10 minutes, and the person can open it |

### Tests for people
Recognised: reCAPTCHA, hCaptcha, Cloudflare's Turnstile and its whole page, Arkose, AWS, and letters in a picture beside a field. They were only seen on made-up copies of what their makers document. **The makers' own test pages were not opened.** Turnstile keeps its frame where no script can look, so it is found by the field for its answer.

## Actions of sites (WebMCP)
- **On for every page.** A site can see that this browser knows the standard. That is meant so.
- **Only from the page itself.** Frames have none, not even of the same site.
- The names of the standard are only in the bridge, `offers.cc` and the switch in `main.cc`, because it still changes. Look at them with each new Chromium.
- No port for developer tools is opened for it.
- A recorded macro does not keep such an action yet. It records the clicks around it.

## Should AI read pages with Chromium's own reader?
**No, ours stays.** Compared on 27 pages, and Chromium's reader was taken out of the bridge again.

| | Ours | Chromium's reader | Its accessibility tree |
| --- | --- | --- | --- |
| Time for a long article | 6.8 ms | 2.2 ms | 27 ms |
| Links and buttons | All | The same | The same, with states |
| A field inside its label | Its name | Only the name in the code | Its name |
| Entries of lists, and what only reacts to a click | Yes | Missing | Yes |
| Words nobody can see, as a trap for AI | Left out | More of them reach AI | They reach AI |
| Size | 1 | About the same | 2 to 9 times |

A few milliseconds do not matter beside the seconds of an answer, and words that nobody sees are where attacks come from. Our reader learned to leave out more of them: transparent, one point small, off the page, white on white, folded and shrunk. Three kinds remain on purpose: words for screen readers, words behind the page, and what a click unfolds.

## Not tried
- The real media keys, and full screen video, because the screen was locked
- VoiceOver by ear. The names are there
- What a closed player costs. It is measured in the last run, with the other numbers
