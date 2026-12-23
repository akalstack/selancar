# Stage 4L: passwords and extensions

## The signed app

| | |
|---|---|
| Bundle identifier | `com.akalstack.selancar` |
| Signing identifier | `com.akalstack.selancar` |
| Team identifier | `CZ63H443SZ` |

These are final. Apple's list of browsers will name them, and with another name or team the Keychain would not give out the key any more.

- **Extensions of the first profile** are in `Application Support/Selancar/Chromium/Default/Extensions`, relative to `~/Library`. Apple's list has a field for it, so this folder is final too. The first profile keeps `Default` forever, and no other one ever gets it. Before 2026-12-23 it had a random name.
- **A browser for macOS:** `Info.plist` registers `http` and `https`. In the version with Chromium a link of another app opened nothing before, because Chromium's own app delegate got it. `LinksFromOutside` takes links and files from macOS now. Tried with `open -a`, with Selancar closed and running: each address loaded in a tab of its own. A new window begins with the field for addresses.
- Chromium's framework and helpers carry our name too, such as `com.akalstack.selancar.helper.renderer`. `scripts/chromium/bundle.sh` changes them before signing.
- The key for cookies and passwords is in the login keychain as "Selancar Safe Storage". `scripts/check-keychain.sh` starts the signed app twice and looks whether a cookie is still readable.
- The app has `LSUIElement` in its Info.plist since Stage 4C. Chromium took it for a helper because of that, did not find its files and ended at once. A small patch in `base/apple/foundation_util.mm` tells them apart.

## Profiles and windows
- Each profile of Selancar is a profile of Chromium, in a folder of its own. Cookies, passwords and extensions of one never reach another.
- Private windows of a profile share one private part, as in Chrome. It is destroyed with the last of them.
- Each window has its own row of tabs in Chromium, so extensions see several windows. A tab keeps its page and what was typed when it moves.

## Selancar's own passwords
Chromium's store and its way to find fields stay. What people see is ours: the list under a field, the card that asks to save, and Settings > Passwords.

- **Exact site only.** Chromium would also offer passwords of other parts of a site and of related apps. Selancar takes only the same scheme, host and port, over https (or this Mac itself), and never in a frame inside another site.
- **Nothing on page load.** A name or password reaches the page only after the person chose it. Fields nobody can see get nothing: smaller than 4 points, outside the page, or almost transparent.
- **Not for AI.** While AI works in a page, there is no list, no question and no filling in.
- Switched off in Chromium: signing in by itself, asking Google about leaked passwords, sending hints about forms to Google, the password chooser for scripts, and passwords of other sites in the right-click menu.
- An extension that sets `chrome.privacy.services.passwordSavingEnabled` to false turns ours off, and Settings says who did it.
- **Looking them up** needs Touch ID or the password of the Mac, locks again after five minutes or when the page closes, and the window stays out of recordings. A copied password leaves the clipboard after a minute, and clipboard managers are told to skip it.
- **Import** reads files of Chrome, Google, Firefox, Apple and Bitwarden, and Chrome's own store on this Mac. Selancar explains the question of macOS for Chrome's key before it comes. After a file it offers to move it to the Trash.
- **Chrome has two files:** `Login Data` for the passwords of this Mac, and `Login Data For Account` for the ones of a Google account it is signed in to. Both are read, and for the same site and name the newest counts.
- **Import Again** runs only on a click, for each profile of Chrome by itself, and never writes to Chrome:

| Since the last time | What happens |
|---|---|
| New in Chrome | Added |
| Changed only in Chrome | Updated |
| Changed only here | Stays |
| Changed on both sides, or not known | The person is asked. Without an answer the next time asks again |
| Deleted here, unchanged in Chrome | Stays deleted |

- To know this, Selancar keeps a hash of the site and name, the date Chrome has for the password, and when both sides last had the same. Nothing is made from the password itself, because a short one could be guessed from that. A file has no dates, so whatever differs in it is asked.
- **Google Password Manager is not built in.** Google keeps Chrome Sync for its own browser ([API Keys](https://www.chromium.org/developers/how-tos/api-keys/)). Selancar does not use Chrome's keys and does not read passwords.google.com.

## Extensions
Chromium's own extension system does the work. The buttons, the card before installing, the list, the keys and the side panel are ours.

- **Installing** from the Chrome Web Store is meant to show our card with what the extension may do. The same card asks when an extension wants more later on, and that was tested. Nothing is allowed by a click that is too early.
- **Settings > Extensions** turns each one on or off, allows it in private windows, shows its keys and removes it. Each profile has its own.
- Up to six buttons stand in the toolbar. The others are in a menu, and a person chooses which ones stand outside.
- **Keys** of extensions work, unless Selancar uses the same ones. Then Selancar wins, and Settings says so.
- **Side panels** open beside the page, which makes room.
- **Helper programs** are looked up where programs put them for Chrome and Chromium, in the person's own folders and those of the Mac. Being there only makes one eligible: its `allowed_origins` must still name the extension. Tested with one that is allowed and one that is not.
- Windows that an extension opens by itself, such as Bitwarden's question about a passkey, are Chromium's own windows.

## Bitwarden
Version 2026.11.2 as the store delivers it, with a made-up server and vault on this Mac (`Tools/demo/vault.py`). No real server is reached.

- **Seen in Selancar:** it loads, and Selancar offers once to turn its own passwords off.
- **Seen only in a plain Chromium without a window:** signing in, the list of the vault, its question to save, and making a passkey.
- **Not seen in Selancar yet:** all of those, filling in with its keys, and its line in the menu of a page. The check for it, `scripts/check-engine.sh bitwarden --parts bitwarden`, stopped at Bitwarden's welcome page. That was changed afterwards and not run again. It needs the extension unpacked in `CHROMIUM_ROOT/extensions/bitwarden`.

## Apple Passwords
macOS has a small program for browsers, `PasswordManagerBrowserExtensionHelper`. It only runs for browsers on a list that Apple signs, so for Selancar it ends at once. We do not work around that.

- Selancar looks once per start. When macOS refuses, the choice stays visible as **Not available yet**. After Apple's yes it works without an update of Selancar.
- **Our own code**, tested against `Tools/demo/apple_helper.py`, a second and separate implementation of the same messages. What they look like was learned from two open projects, [icloud-passwords-firefox](https://github.com/au2001/icloud-passwords-firefox) (Apache-2.0) and apwlib (MIT). Nothing comes from Apple's extension.
- macOS shows six digits, the person types them into a card, and both sides prove that they know them without sending them (SRP-6a, 3072 bits). After that everything is encrypted with AES-GCM. The key is only in memory, so this happens about once per start.
- Names come first. A password is asked for only after the person chose one, goes into the page and is not kept. Only the exact site counts.
- **Saving** hands the new password over, and Apple's window asks. What was filled in from there is not handed back.
- The checks never start Apple's real program.

## One place for passwords
Setup and Settings > Passwords offer Selancar, Apple Passwords or Off, for each profile. When a password extension is installed, Selancar offers once to turn its own passwords off. An extension is not a choice of its own: with Off, Selancar offers and saves nothing, and the extension does the work. Off deletes nothing: the saved ones can still be looked up, and work again when it is turned on.

## What AI gets
- Pages of extensions and of the browser itself are not there for AI: not in its list of tabs, not readable, and the one gate in the core refuses them. Skills, macros, routines and other AI apps go through the same gate.
- AI cannot install or remove an extension, also not with a yes. Before, a card could allow it.
- A field that was filled in from a store reads only as "filled in", and the same text is taken out of everything else the page tells, and covered in pictures. Frames of extensions are left out of the text and painted over in pictures.
- A file in Downloads that looks like an export of passwords is not read to AI, also not with a yes.

## Not tested, on 2026-12-23
The owner stopped the tests to bring everything to main first. The full run comes afterwards.

- The last run of the real engine passed 109 of 111 checks for passwords, Apple Passwords, extensions and Bitwarden. It was before the merge with main. **Failed:** Bitwarden's sign-in, see above, and "the person hears that it is installed" for the test extension when it runs after the other parts. The reason for the second one is not known. The same notice did appear for Bitwarden.
- After the merge only this was done: everything compiles, also the tests, the style is right, and the app opened a page with the new engine.
- **Later that day,** with the new import, the part `passwords` of the engine check passed on the merged code, also that AI reads a page without what was filled in. Import and Import Again were clicked through in the built app with a made-up Chrome.
- **Never run:** the refusal of password exports by the core, the new height of the card for extensions, the names of extensions in the address bar, and the signed app with the Keychain check since the first part.
- **Never looked at:** Settings > Extensions, the passwords step of setup, and in Settings > Passwords the list of saved ones and the question about one that differs.
- An extension without an icon of its own shows a broken letter in the toolbar.
- Nothing was installed from the real Chrome Web Store.
