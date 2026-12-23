# Stage 4L: passwords and extensions

## The signed app

| | |
|---|---|
| Bundle identifier | `com.akalstack.selancar` |
| Signing identifier | `com.akalstack.selancar` |
| Team identifier | `CZ63H443SZ` |

These are final. Apple's list of browsers will name them, and with another name or team the Keychain would not give out the key any more.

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
- **Import** reads files of Chrome, Google, Firefox, Apple and Bitwarden, and Chrome's own store on this Mac. macOS asks the person for the key of Chrome's store. When a password differs, Selancar always asks. It does not keep a copy to know which side changed.
