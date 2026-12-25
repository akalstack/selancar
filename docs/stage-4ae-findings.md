# Stage 4AE: passwords and sign-ins in the import
Built on 2026-12-25 with our Chromium 160. Everything was made and will be tried with made-up browsers from `Tools/demo/browsers.py`. No real browser and no Keychain item was read. The tests are written and run once at the very end, together with all others.

## What comes along

| Browser | Bookmarks, history, tabs | Passwords | Sign-ins |
| --- | --- | --- | --- |
| Chrome, Arc, Dia, Edge, Brave, Vivaldi, Opera | Yes | Yes, with one question of macOS | Yes, with the same question |
| Firefox, Zen | Yes | Yes. A primary password is asked for on our own field | Yes, no question needed |
| Safari | Yes, once its folder is open | From the file that Safari exports, or from Apple Passwords | No. Safari gives them to nobody |

## How it works
- **One click, one question.** Nothing is read before Import. macOS asks once for the key of a browser with Chromium, for passwords and sign-ins together.
- **A folder that macOS keeps closed is not an empty one.** After Import the Mac's own window opens right at the folder, with **Allow Access**. Another folder is refused. Who cancels stays on the step and can choose an exported file.
- **Each kind has its own row** with a check, or what is missing and **Try Again** for that kind alone.
- **The databases are read into memory,** with what the running browser has not written back yet. No copy is made on the disk. When a file changes while it is read, it is read again.
- **Sites with a cookie here keep all of theirs.** It is looked at again before every part, because a person can sign in while the import runs.
- **Whole sites or nothing.** They go in about 200 cookies at a time, and a site whose writing broke off is taken out again.
- **Bound sign-ins stay there.** Chrome ties some to a key in the Mac's chip. They are left out and named. When it cannot be read which ones are bound, no sign-in comes at all.
- **Chromium keeps 3,300 cookies** and then throws away the oldest, which could be the person's own. The import stops at 3,000 in total and 150 of one site. Sign-ins and the sites used last go first, and the row says when not all found room.
- **Keep Chrome up to date** does not take a closed folder for an empty one. Settings says that macOS closed it, with **Allow Access**.

## Security review
A second reader who did not know our conclusions looked at all of it before the push. It found no way for a page, AI, a macro, a routine, a skill, an extension or an MCP app to start an import or to see a value. Its eleven findings, and five of a second look at the rewritten parts, were corrected:

| Finding | Now |
| --- | --- |
| Another program could start Selancar with made-up browsers beside the person's own data, and plant sign-ins | The option counts only with a folder of its own |
| A script that drives the app could open real passwords | It never can |
| Bound sites that could not be read were treated as none | No sign-ins come then |
| Too many cookies could push out the person's own | The limits above |
| A profile that goes away in the middle, answers that never come | It ends once, with an answer |
| Signing in while the import runs, and half a site after a failure | Looked at before every part, and taken out again |
| Hostile files: huge times, views with the name of a table, endless queries, pipes instead of files | Refused, or stopped after 30 seconds |
| Second look, at the corrected parts: a sign-in renewed for more than 400 days ended at once | It counts from the day it was renewed |
| A site counted as signed in although its cookie was refused | Only a kept one counts |
| A made-up key file could keep the import busy for hours | A limit for all of it together |
| A folder closed in the middle looked empty | Asked again before each kind |
| Memory given back too early, cookies inside frames, cookies that expired | Corrected |

## Honest limits
- **Wiping is partial.** Our own copies of keys, files and values are overwritten. What Chromium and Swift make out of them in between, such as the cookies themselves, is given back to the system without that.
- **Some sites will still ask for a new sign-in,** because they look at more than a cookie. Signing out in one browser can end the sign-in in the other, because both have the same one.
- **Sign-ins in cookies that end with the browser,** such as those of some banks, are only there when the other browser saved them.
- **A yes for a folder works on macOS 27:** the owner tried it with `Tools/FolderAccess`, which opens the folders and reads nothing. Whether it lasts after a restart of the Mac is not known yet. If not, Settings asks again.
