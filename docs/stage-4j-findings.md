# Stage 4J: Sign in for AI

Written on 2026-12-25. When a task meets a sign-in page, Selancar itself fills in a login the person saved. AI only learns whether it worked.

## How it works
1. AI uses the tool `sign_in` for a tab of its task. It names no site, no username and no password, and gets none back.
2. The core checks what it can: the tab belongs to the chat, the task may go there, the chat may do more than read, and it is Selancar's own AI and not another app.
3. The app looks at the page and at the saved logins. Without a permission that counts, a card opens. It names the site as the app sees it, and the person chooses the login and **Once**, **For This Task** or **Always Here**. Then macOS asks for Touch ID or the Mac's password.
4. The app closes the tab for every AI, writes into the page's own form and sends it. It waits until the page went on. What it wrote is hidden from every look from then on, and only then the tab opens again.

## Review of the design, before building it

| Who or what | Could try to | What stops it |
| --- | --- | --- |
| A page, a skill, a connector or a letter with orders for AI | Get a password filled in somewhere | The tool takes no address, name or text. The login has to be saved for exactly this address: scheme, name and port |
| A lookalike address | Get the password of the real one | Nothing is saved for it, so nothing is filled in. When it is close to a saved one, the chat gets a clear warning |
| A page without a secure connection, or one the person let through in spite of a warning | Listen in | Only `https`, and never when the certificate has a problem |
| A frame, also one of the same site | Show a form of its own | Only the page itself, never a frame |
| The page, after the check | Go to another address before the password arrives | The script lives in a world of its own that the page cannot see into. It compares the address itself, in the same moment in which it writes |
| A form that sends to somebody else | Get the password through the right page | The form has to send to the same site over `https`. It is compared again when it is sent |
| A field nobody sees | Get it without anybody noticing | The field has to be in view, large enough, not see-through and not covered |
| A form for a new account or a new password | Get the old password as the new one | Two password fields, or one that says it wants a new password, get nothing |
| AI | Read the password from the page | The tab is closed for every AI from before it is written until it is hidden. Then it stays covered in texts, addresses, pictures and Replay, on all later pages of the tab and in every other tab of that site |
| A page that says it again in other ways | Show it to AI backwards, in base64 or in a link | These forms are hidden too. As a last net, the app takes them out of everything that goes back to the core, whatever tab it came from |
| A short password | Be hidden badly | One with fewer than 6 characters is only for the person |
| AI in a circle | Lock the account with a wrong password | Two tries for each site and task. After one that failed, the card comes again |
| Full access, Auto | Skip the question | No mode is asked. Only a permission of the person counts, and it was given with Touch ID |
| A routine | Sign in at night | Only where the person chose **Always Here** |
| An order that leads AI to a site with **Always Here** | Use an account the task has nothing to do with | A site the person did not bring into the chat asks again |
| Another program on this Mac | Read a password, or write itself a permission | The Keychain gives a login of Selancar to no other program without a question of macOS. **Always Here** lies in a part that only Selancar can read or write, see below |
| Another AI app, a private window, Apple Passwords or an extension | Use it | Not in this version. There the person signs in |
| Logs, chats, crash reports | Keep it | The password is a `Secret` that cannot be printed. The core never gets it, and chats and Replay know only that somebody signed in |

**What stays open:** a site that is itself taken over can send its own password anywhere, as it can when a person types it. A page can show a changed form nobody thinks of, such as every second letter. If a site itself puts a password into its address, Selancar keeps that address out of the history and away from AI, but macOS may still have it in the saved state of the open tab.

## Second review, of what was built

Somebody who had not built it read the code and looked for ways around the rules. It found 12 gaps. Eleven are closed, and each has a hostile page or a test of its own. The one about the Keychain is described in the table above.

| Found | Now |
| --- | --- |
| Any form with one password counted as a sign-in, also "Delete account" and "Confirm your address" | The button has to be one that signs in or goes on, judged by the same words as the gate of the core. What stands around the form counts too |
| A form that sends with the address would have put the password into the address and the history | Such a form is sent the other way, and the history takes no address or title that has a password in it |
| Stop opened the tab again in the middle, and left the card and the permission | Stop ends all three. The tab opens only after nothing is left in it |
| A sign-in that failed could count as one that worked, and be tried again | The page has to be past the form. If it does not say, AI hears that it is unclear. Two tries for each site, four sign-ins for each task, and **Always Here** rests after a refusal until the person confirms it again |
| The username was visible in other tabs, in capital letters and after a late change of page | It is hidden on its site in all of these |
| Searching the page or the history could guess a hidden word letter by letter | Both search only what AI may see |
| A step that already ran in another chat could look into the tab | It is checked again when it brings its result back |
| The wrong button of two could be pressed | It takes the button of the form, and none when it is not sure |
| A routine that only looks, and AI with browsing turned off, could sign in | Both are refused in the core |
| Some texts, such as errors and names of tabs, went to the core without the last net | All go through it |
| A form that sends to a site whose warning the person skipped | Nothing goes there for nine days |

## Added on 2026-12-25: where most is at stake, and a place nobody else can write into

- **Banks, payment, mail, and accounts that open others or run a company** get **Once** only, with a line that it is better to sign in yourself. `DelicateSites` has the well-known ones, about 300. It is asked on this Mac, by the domain with everything below it. A permission from before does not count there, and a routine cannot sign in. A site that is missing on the list is treated like every other one, which Settings says.
- **Always Here has a part of the Keychain of its own**, given by the signature of the app and a profile from Apple. Old permissions move there once, and each old one goes only after the new one was read back. Then a mark in the new place says that it is done. Without that mark another program could put an entry into the old place and have it moved.
- **What stays open:** a program that put an entry into the old place before the very first start of the new version has it moved too. Nobody but the owner used the versions before, and the list in Settings shows every entry.
- **A build without our signature** has no such place, so it offers only **Once** and **For This Task**, and Settings says why.
- Passkeys that Chrome keeps on this Mac are left out: they are locked into its part of the Keychain and can never be moved, see Stage 4AI.

Not built or tried yet. `scripts/check-keychain.sh` lets a second program try to get in.

## Tried

With made-up pages and logins in the built app on Chromium: 106 of 106 checks (`signin`). They sign in on nine kinds of forms, refuse 16 hostile pages, a lookalike, a neighbour and the same site without encryption, and at the end look for the password in chats, logs and every file of Selancar. A trap that takes whatever is sent to it caught nothing. The neighbouring checks still pass: other AI apps 35, Replay 23, saved passwords 61.

Not tried: a real Touch ID, a real site, and a real AI. A script has no finger, and tests use no real account.
