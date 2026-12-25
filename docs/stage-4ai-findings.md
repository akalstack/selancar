# Stage 4AI: passkeys of this Mac, and passwords that can move
Written on 2026-12-25, and written anew the same day.

**What changed.** Selancar first got its own way to keep passkeys, so they could be moved to another app. The owner then decided to use the passkey feature of Chromium, and no moving. So our own keeping was taken out before it ever reached main, and nobody has a passkey in it. Moving passkeys directly to another app, with the transfer of macOS 26, was decided against on 2026-12-25.

## Passkeys

**Chromium keeps them,** as in Chrome (`device/fido/mac`): the key is made in the chip of the Mac and never leaves it, and the entry lies in a part of the Keychain that macOS opens only to Selancar (`<team>.com.akalstack.selancar.webauthn`, given by our signature and Apple's profile). A build without our signature has no such part and offers no passkeys of this Mac. Each profile has a secret of its own, so profiles never see each other's. Google's own passkey service stays off. A phone, a security key and the person's password extension work as before.

**Our part** is small: the sheet, the list in Settings, and one rule in Chromium.

**The rule** (`Passkeys::MayUse`, asked in `ChromeAuthenticatorRequestDelegate::ConfigureDiscoveries`). Chromium would say yes to all of these, so they needed it:

| Who asks | What Chromium does | Selancar |
| --- | --- | --- |
| A page AI works in | Knows nothing of AI | No passkey of this Mac until the person takes over and the site asks again |
| A private window that wants a new one | Warns, and makes one that stays after the window | None is made. One that is there can be used, as in Chrome |
| An extension that names a site it may read | Lets it, as if it were that site | None. For itself it may only ask in a tab of its own |
| A payment (Secure Payment Confirmation) | Shows its own window with the price, which Selancar does not have | None |

A phone and a security key stay possible in all of them, as before. When a site asks a private window whether this Mac can keep passkeys, it still hears Chromium's yes. A no would tell the site that the window is private.

**When Touch ID can appear without a click.** Chromium skips its sheet when a site asks with a list of passkeys, one of them is on this Mac, and Touch ID or a check of the person is wanted. A page needs no click to ask. The page has to be in view, and it can only name passkeys of its own site. Touch ID then names that site. Without a list, Chromium always shows the sheet first. Selancar leaves this as Chrome has it.

**The sheet for a new one.** Chromium goes straight to this Mac. Ours shows all places first when there is more than one, so a phone or a security key is an equal choice. For this Mac it then says: "Kept on this Mac only. It cannot be moved. If you lose this Mac, you need another way to sign in." A password extension answers a site before the browser does, and offers to go on to our sheet. Chromium calls the place "Your Chrome profile", which would be wrong here, so it is "This Mac".

**The list in Settings** has passwords and passkeys together, by site, and comes from Chromium (`LocalCredentialManagement`). It opens with Touch ID or the password of the Mac. A passkey can get another name and be deleted. Chromium keeps no day when one was made or used, so the list has none. It leaves out those that a site can find only by their number, as Chrome does.

**Deleting a profile** deletes all its passkeys first, also those in no list. If the Keychain says no, the profile stays and Selancar says so. The question before names how many go.

**AI, macros, routines, skills and other apps** cannot reach the list, the sheet or the rule.

## Moving passwords
The person chooses all or some, and where to. Then Touch ID, each time, which says how many. Then the place for the file.

- **For Bitwarden:** its own JSON with a password the person chooses, twice typed and at least 12 characters. PBKDF2 with 600,000 rounds, AES-256-CBC and HMAC-SHA-256, as the format wants, all from CommonCrypto. There is no way to write it without a password.
- **CSV.** Before it: that everybody who opens it can read it. After it: **Delete the File**.
- **Writing:** everything is made in memory first. A new file with rights only for the person, next to the target, then renamed. If anything fails, that file is removed and the old one is untouched. If Selancar or the Mac goes down in the middle, the next start removes the unfinished file, when it is still the same one. Copies that a backup or a synced folder made meanwhile are out of reach, and the words for CSV say so.
- **What was moved stays** in Selancar until the person deletes it. Passkeys do not go along, and Settings says so.
- **No new way in.** The owner decided on 2026-12-25: "dont add password import since chrome passwords and other has it built in to save time". What was there before stays: other browsers on this Mac, and a CSV file.

## A build with our certificate takes no orders
A second reader found **a hole that was there before**: the options for trying the app worked in every build. Another program of the same person could start Selancar with their data, open a page and read it, or let Chromium open its port for a debugger.

- `scripts/sign.sh` takes the note `SelancarTakesOptions` out of each app that gets our certificate. Such a build knows four harmless words and addresses, and gives Chromium nothing of what it was started with. For trying things `make dev` with options makes an app without our certificate.
- The seal of the program that runs decides, and the note is read out of the seal. At first the name of the folder decided, and a link without ".app" got around it.
- Before Selancar opens its part of the Keychain for **Always Here**, it looks whether the whole app is still what was signed.

**What stays open:** a program that runs as the same person can change the files of a browser's profile, in every browser. The keys of passkeys are not among them.

## What was checked, and what was not
There are tests for the list, renaming, deleting, the profile, both files, the safe writing and the sheet. The signed app is checked by `scripts/check-keychain.sh`: it makes a passkey on a made-up page, signs in with it after a restart, lists it, sees that a page of AI and a private window get none, and deletes it. That page does not want to know who is there, so no finger is needed. `scripts/check-options.sh` looks that such a build takes no orders. **None of it was built or run yet.** That happens once, when all parts are written.
