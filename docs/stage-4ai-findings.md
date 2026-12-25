# Stage 4AI: passwords and passkeys that can move
Written on 2026-12-25.

## The design

**Where a passkey lies.** Not in a file. Each passkey is two entries in a part of the Keychain that macOS opens only to Selancar (`<team>.com.akalstack.selancar.passkeys`, given by our signature and Apple's profile). They stay on this Mac and never go to iCloud.
1. *About it*: site, account name, when it was made and used. Selancar can read it without asking, for the list and for the sheet.
2. *The private key*. macOS itself gives it out only after Touch ID or the password of the Mac (`userPresence`), so the question is no promise of our code but a rule of the Keychain.

Nothing is encrypted by us, there is no key beside a file, and there is no file that another program could change. A build without our signature has no such place and offers no passkeys of its own.

**Who does what.** Chromium keeps everything it does today: which site may ask, the address, the challenge and the other kinds of passkeys. Selancar adds one authenticator beside them (`bridge/passkeys.cc`), built with Chromium's own classes for the format. It asks the app three things:

| Question | Goes to the app | Comes back |
| --- | --- | --- |
| look | the site (rp ID, checked by Chromium), and the IDs the site allows | IDs, account names |
| make | the site, the account, the IDs that must not get a second one | ID and public key |
| use | the site, the chosen ID, the fingerprint of the request | what the site gets: the signed facts, the signature, the account |

With each comes who asks: the page, its own address and the kind of request.

The app makes keys and signs with CryptoKit of macOS. The private key never crosses the bridge, never reaches a renderer and is held only while it signs or is exported. An ID counts only for the site it was made for, and the app checks that itself as well.

**A click in Selancar's own sheet comes first, always.** Chromium goes straight to the passkey when it knows that only one fits, and a page needs no click for that. So a page could make Touch ID appear by itself. Our authenticator waits for the click, and shows the sheet itself when Chromium left it out. The sheet names the site, also the address of the page when the two differ, and every passkey that fits, with the day it was made and whether it was brought in.

**Touch ID** follows, for each making and each use, with the name of the site, in a new context every time. A yes for one thing is never a yes for the next. For using a passkey macOS itself wants it before it gives out the key. For making, deleting, bringing in and moving out it is Selancar that asks, and nobody else can, because no other program gets into that part of the Keychain.

**One question at a time** in the whole app. It ends when the page goes elsewhere, closes or is no longer in view.

**Attestation:** none, with an empty model number. Selancar does not claim to be another password app.

**Chromium's passkeys of the chip** stay off, because they can never be moved.

**Private windows** can use a passkey, never make one, and do not even note that it was used.

**AI, macros and routines** have no way to it. In a tab they work in, Selancar offers no passkeys of its own until the person takes over. Otherwise AI could press "Sign in with a passkey" at a bank and get around the rule that it signs in there only once at a time. **Extensions** and **payments** get none either: Chromium lets both name a site that is not their own.

**Deleting** happens only in Settings, by the person. A site can tell a browser that a passkey is unknown (`signalUnknownCredential`), and Selancar does nothing on it.

**A second passkey for the same account** does not replace the first, because nobody knows whether the site got the new one. Both are offered, with their dates. Selancar's own dates count, never those of a file, or a made-up file could put its passkey in front of the real one.

**Each profile has its own passkeys.** Deleting the profile deletes them, and the question before that says so.

**What the entry protects contains the site, the ID, the account and the public key** once more, and they are compared after it was opened.

**A counter** is only kept for passkeys that came with one. Some sites refuse a passkey whose number goes back.

### Moving out
The person chooses all or some, and where to. Then Touch ID, each time. Then the place for the file.

- **For Bitwarden:** its own JSON with a password the person chooses, twice typed and at least 12 characters. PBKDF2 with 600,000 rounds, AES-256-CBC and HMAC-SHA-256, as the format wants, all from CommonCrypto and CryptoKit. There is no way to write it without a password.
- One yes opens everything that was chosen, and the context ends with the export.
- **CSV, passwords only.** Before it: that everybody who opens it can read it, and the names of passkeys that stay. After it: **Delete the File**.
- **Writing:** everything is made in memory first. A new file with rights only for the person, next to the target, then renamed. If anything fails, that file is removed and the old one is untouched. If Selancar or the Mac goes down in the middle, the next start removes the unfinished file, when it is still the same one. Nothing goes to a temporary folder. Copies that a backup or a synced folder made meanwhile are out of reach, and the words for CSV say so.
- **What was moved stays** in Selancar until the person deletes it.
- **The transfer of macOS 26** needs an extension inside the app with a right and a profile of its own. It waits for the owner, see DEFERRED.

### Moving in
A Bitwarden file, open or with a password. It is read in memory, at most 50 MB. The count of rounds it names is limited, so a made-up file cannot keep the Mac busy, and kinds of locking we do not know are refused with plain words. Every passkey is checked: P-256, a private key that fits, an ID and a site of an allowed length, a site that can be one. One that does not fit is named and left out. One that is already there is not touched, and the same ID with another key is named. The list of sites is shown before anything comes in. What locks the file is checked before anything in it is read. Touch ID is asked before passkeys come in.

### What could go wrong

| Who or what | Could try to | What stops it |
| --- | --- | --- |
| Another program of the same person | Read, change or add a passkey | The Keychain group: macOS wants our signature and the right |
| The same, with the exported file | Read it | Bitwarden's is locked. CSV is open, and Selancar says so before |
| A page | Use a passkey of another site | Chromium checks the site before we hear of it, and the app compares again |
| A page in the background or a frame | Ask for it unseen | Chromium's rules: the page in view, a click where it wants one, and the right for frames |
| A page that asks again and again | Tire the person | One question at a time for each page, as with the others |
| AI, a macro, an extension | Export, delete, or say yes | No way in, and macOS asks |
| Someone at an open Mac | Export everything | Touch ID or the password, each time |
| A made-up file | Bring in a passkey for a site that is not its own, or crash the app | Checked one by one. It could only sign the person in to an account of somebody else, which the person has chosen to bring in |
| A crash or a full disk in the middle | Leave a readable rest | New file beside the target, only for the person, removed on failure or at the next start |
| Another program that starts Selancar with orders | Open sites with the person's sign-ins, attach a debugger to Chromium | A build with our certificate takes no such options, see below |
| The same, with a copy of the app that it changed | Get our rights with other contents | Selancar looks at its own signature before it opens its parts of the Keychain |
| Logs, Replay, crash reports | Keep a key | Types that cannot be printed. Nothing of it is logged |

## The first review, before building it
A second reader compared the design with the source of Chromium. The core held. What it found is in the text above: the click that Chromium does not always want, payments and extensions, tabs of AI, passkeys from a file in front of real ones, and the rest that a crash can leave.

It also found **a hole that was there before**: the options for trying the app worked in every build. Another program of the same person could start Selancar with their data, open a page and read it, or let Chromium open its port for a debugger. Now `scripts/sign.sh` takes the note `SelancarTakesOptions` out of each app that gets our certificate. Such a build knows five harmless words and addresses, and gives Chromium nothing of what it was started with. For trying things `make dev` with options makes an app without our certificate.

**What stays open:** a program that runs as the same person can change the files of a browser's profile, in every browser. It cannot use a passkey without the person.
