# From Selancar to Nua

The browser was called Selancar until version 0.1.2. Since 0.2.0 it is Nua, which is Irish for "new" and said "NOO-ah". The website, the repository and all of the code have the new name. `git log --follow` still finds what a file was before.

**A name that is saved on somebody's Mac, or that others know, stays.** With another one people would lose something, and nothing would say so. Such names are gathered in one file for each language, and code uses them from there:

- `Sources/NuaCore/OldName.swift`
- `core/src/old_name.rs`
- `chromium/nua/old_name.h`

`make check` runs `scripts/old_name.py`. It fails when the old name stands anywhere else, and when a line of its list is no longer needed. `python3 scripts/old_name.py --list` shows every place with its reason. **When it fails, use Nua.** Only a name that is already out there gets a new line.

## What stays, and what would be lost

| Stays | Why |
| --- | --- |
| App ID `com.akalstack.selancar` and those under it | Permissions of macOS, the default browser, updates, sites installed as apps |
| Keychain names: "Selancar Safe Storage" with the account "Selancar", `com.akalstack.selancar.*`, their labels, the access groups | Cookies, passwords, passkeys, keys of AI services, passwords of proxies, Always Here |
| Data folder `~/Library/Application Support/Selancar` (also `CrProductDirName`), and the settings of the app ID | Tabs, history, chats, everything else |
| The program file `Contents/MacOS/Selancar` | The Dock, macOS and installed sites lead to it, and so do scripts of people |
| Folder `~/Applications/Selancar Apps.localized` | Sites installed as apps. Finder shows it as "Nua Apps" |
| The update key, the feed `selancar-downloads.akalstack.com/appcast.xml`, the Gallery's address and key | Every installed version asks there |
| `.selancartheme`, `.selancaraction` and its type, `selancarTheme`, `selancarMacro` and the line `Selancar App action` inside files, `selancar-…` in skills | Files that people have |
| `selancar:` addresses | Bookmarks, history and the tabs of the last time |
| `selancar` as the saved value of the standard theme, the standard icon, and of passwords that Nua keeps | The choice would fall back or not be read. In code it is `case nua = "selancar"` |
| `selancar-` before the names of our themes | The chosen theme is saved with it |
| `Selancar Chromium 1` before the saved state of a page | Every open tab would lose its way back and its place on the page |
| `selancar_off` in the preferences of an extension | An extension would run again on sites where it was turned off |
| "Selancar" as the maker in the Gallery's list and in themes | 0.1.x would take ours for one of somebody else. The app shows it as Nua, see `OurName.swift` |
| `https://selancar.akalstack.com/a2ui/v1/catalog.json` | The name of the parts for cards, which AI programs know. It is never loaded by the app |
| `selancar-mcp`, and the entry `selancar` in other AI apps | It is written in their settings. New entries are called `nua` |
| The greeting `selancar` at the door for those apps, and `selancar-…` in the temporary folder, where the door lies for a long home folder | A helper that runs during an update, and the passes that apps were given |
| `selancar` as the name of our tools, agent and provider inside an AI app (`mcp__selancar__…`) | Its saved chats and what was allowed there name them. As `nua` it would also be the same as our entry in the settings of that app |
| `Resources/Command/selancar` and the link `selancar` | The command for the terminal, for who had it before 0.2.0 |
| `selancar` in a site's rules for robots | Sites may have written it |
| `selancar-command-`, `selancar-private-`, `selancar-video-` and `selancar-opencode-` in the temporary folder | A start removes by these names what an older one left when it ended suddenly |
| `selancar-counter`, `selancar_counts`, and the Worker `selancar` of `website-old/` | They run at Cloudflare under these names, and the numbers so far are there |

Some scripts look for Chromium, Rust and keys in folders that still have the old name. Each can be told another one, such as with `CHROMIUM_ROOT`.

What tells of the past keeps its words: older entries of the changelog, and the old logo.

## The file of the app

- **The disk image has `Nua.app`.** Who is new gets this.
- **An update keeps the file name it finds, `Selancar.app`.** Sparkle puts the new version in the place of the old one. That is on purpose: the Dock, the command for the terminal and other AI apps lead to this path.
- **macOS shows it as Nua all the same,** in the Finder, the Dock and its questions. For that, `CFBundleDisplayName` in Info.plist is the old file name, and the name in `InfoPlist.strings` is the new one. A Terminal still shows the real file name.
- **Never two.** Opened from the disk image, Nua takes the place of a `Selancar.app` in Applications. Dragged beside it by hand, it offers once to keep only the new one.

## Where the old name can still be seen

- The file name in a Terminal, for who updated, and the program file in both
- "Selancar Safe Storage" and the other entries in Keychain Access, and in a question of macOS about them
- The entry in the settings of AI apps that were connected before 0.2.0
- `selancar-downloads.akalstack.com`, under a download and on the privacy page, and links to `akalstack/selancar` on GitHub, which lead to `akalstack/nua`
- Endings of files, and `selancar:` in the address of Settings
- The one line after the update, the changelog of older versions

## The website

It is at nua.akalstack.com, a Worker named `nua` from `website/`. The Worker `selancar` from `website-old/` leads every page of selancar.akalstack.com there, with its path and what comes after `?`.

- **The app loads nothing from selancar.akalstack.com.** Versions 0.1.x name it in links and in a header that says who asks. The list for protected video comes from GitHub, updates and the Gallery from selancar-downloads.akalstack.com. So nothing needs an exception.

## The way back

How to take back 0.2.0 or the new name. It needs the accounts of akalstack.

- **The old address:** `wrangler rollback f4c1a307-77f4-49b7-8c38-3d1c48e64617 --name selancar` brings the old website back there (its version of 2026-12-30). The new one can stay or be deleted with `wrangler delete --name nua`. Browsers remember the redirect for an hour.
- **The counter:** `wrangler rollback f94771da-9d6e-476f-a714-7e282524974f --name selancar-counter`. That one does not count files called `Nua-…`. Look at **Fail open** afterwards.
- **The website:** `wrangler rollback f09923ad-d33b-4b4c-89c7-79757993f1b9 --name nua` gives 0.1.2 again.
- **The Gallery:** a list with the number 12 or higher and the old words. Apps take no lower number.
- **The repository** is `akalstack/nua` since 2026-12-31. GitHub leads old links, clones and the list for protected video there, as long as **nobody makes a new `akalstack/selancar`**. Renamed back, it leads the other way.
- **The code:** `git revert` the commits "Move the code to folders and files called nua" and those right after it, the newest first. Nothing on people's Macs has to change for that, in either direction, because what is saved has the same names before and after.
- **A checkout from before the rename** still builds. It puts its code into the shared Chromium as `selancar/`, and `patch.sh --renew` of a newer one takes that away again. Rust in another folder is found with `git config nua.rust`, which was `selancar.rust`.
- **The update, for people who do not have it yet:** put the `appcast.xml` of 0.1.2 back. It lies beside the files of the 0.2.0 release, in `before`, with the Gallery's list 10.
- **For who has it already:** the app never goes back by itself. By hand: quit Nua, put it in the Trash, load [0.1.2](https://selancar-downloads.akalstack.com/Selancar-0.1.2-arm64.dmg), and turn off automatic updates in it, or it gets 0.2.0 again.
