# Releasing Nua

`scripts/release.sh` prepares a release and never uploads one. Only akalstack publishes, and each time somebody has to say yes to it first. Everything here but the practice needs its accounts and keys.

- [What is out](#what-is-out)
- [Practice](#practice-without-any-account)
- [Every release](#every-release), with [the counter](#the-counter), [the Gallery's list](#the-gallerys-list) and [what to do when one is bad](#when-a-release-is-bad)
- [Following Chromium's security releases](#following-chromiums-security-releases)
- [How many people use it](#how-many-people-use-it)
- [What is in an app with Chromium](#what-is-in-an-app-with-chromium)
- [How updates work in the app](#how-updates-work-in-the-app)

## What is out

| Version | Day | Commit | Build | SHA-256 of the disk image |
| --- | --- | --- | --- | --- |
| [0.2.0](https://github.com/akalstack/nua/releases/tag/v0.2.0) | 2027-01-01 | `69e10857` | 885 | `a1ee47b7cc902ec8424102889443ca72e7f2785baaad23b2f176a1ce59559783` |
| [0.1.2](https://github.com/akalstack/nua/releases/tag/v0.1.2) | 2026-12-30 | `43666291` | 828 | `6ff0888d5f6f5a9a7bf95a7ff9393c3844cc629aa3e0554ab4eea2e5bf1701aa` |
| [0.1.1](https://github.com/akalstack/nua/releases/tag/v0.1.1) | 2026-12-30 | `7606782b` | 822 | `c8bfbb27a4239c5222952214648c2f807ad9eea45ba8eb48358baa8f4eda25b0` |
| [0.1.0](https://github.com/akalstack/nua/releases/tag/v0.1.0) | 2026-12-30 | `ef33bd0b` | 805 | `9a54541f0a80980761cc233f1a7470fead9171b87c15e50160ed826e6df636e6` |

All of them have Chromium 160.0.8195.88. The way back from 0.2.0 is in [name.md](name.md#the-way-back).

## Practice, without any account

```sh
make release                                        # the same as scripts/release.sh --dry-run
NUA_APP=build/Nua.app make release        # quicker: uses the app that is built already
scripts/try-update.sh                               # version A becomes B on this Mac, and refuses wrong files
```

Both work with a signing key that exists only while they run. The result of a dry run lies in `build/release/`. Do not give it to anyone.

## Once, before the first release

1. **Apple Developer account.** Create a "Developer ID Application" certificate in it. `security find-identity -v -p codesigning` then shows its name.
2. **Notarization.** Either a key of App Store Connect in a file, as below, or `xcrun notarytool store-credentials nua`, which asks for the account and keeps it in the Keychain under that name. Then `NUA_NOTARY_PROFILE=nua` takes the place of the three lines with `NOTARY`.
3. **The key for updates.** Every Nua only accepts updates signed with it.
   ```sh
   swift scripts/update-key.swift ~/somewhere-safe/nua-update-key   # prints the public key
   ```
   Keep the file outside the repository, with a copy in a second safe place. **If it is lost,** older versions can only be updated by hand. **If it is stolen,** somebody could sign an update, though they would also need a place in our feed.
   The public half of ours is `sWduOOWNJco5g/R8r7LZHvsDkICnP9Rdotwhc7ez8J4=`. It must stay the same, or no installed Nua can be updated.
4. **An address** for the feed and the files. It is `https://selancar-downloads.akalstack.com/`, a store on Cloudflare (R2) named `selancar-downloads`. It must never change, because every installed Nua asks there. The website is at `https://nua.akalstack.com`.

## Every release

```sh
export NUA_VERSION=0.2.0
export NUA_CHROMIUM=arm64                      # with our Chromium
export NUA_NOTARY_KEY=~/somewhere-safe/AuthKey.p8
export NUA_NOTARY_KEY_ID=...
export NUA_NOTARY_ISSUER=...
export NUA_KEY_FILE=~/somewhere-safe/nua-update-key
export NUA_UPDATE_KEY="sWduOOWNJco5g/R8r7LZHvsDkICnP9Rdotwhc7ez8J4="
export NUA_FEED_URL=https://selancar-downloads.akalstack.com/appcast.xml
export NUA_DOWNLOADS_URL=https://selancar-downloads.akalstack.com/
export NUA_SAFE_BROWSING_KEY="$(cat ~/somewhere-safe/safe-browsing-key)"    # never in the repository
export NUA_OLD_RELEASES=~/nua-releases    # the dmg files of the last three versions, not for the first one
scripts/with-signature.sh scripts/release.sh        # with the certificate, which is in a keychain only meanwhile
```

The commit has to be clean. The app and the dmg go to Apple's notary service and to nobody else. The result lies in `build/release/`.

### Checklist

- [ ] The app contains **no player of its own for H.264, AAC and HEVC**: `scripts/chromium/codecs.sh` passes for each built Chromium
- [ ] The newest **Chromium security release** is in it (see below)
- [ ] The build did **not** say that it cannot warn of dangerous sites, and Google's test pages are stopped: `make test ONLY=engine/dangerous` with a build for this Mac that has the key. The one that `scripts/release.sh` leaves in `build/` takes no orders from a check. A new folder needs about 100 seconds until it has the list
- [ ] `make build`, `make test-all FORCE=1`, the whole engine check and `make try-update` pass **on a Mac of ours**, on exactly the commit of the release. A green mark on GitHub does not count: nothing there runs on a Mac by itself
- [ ] CHANGELOG names the version and says what changed in plain words
- [ ] "What does not work yet" on the website and in the README, and [the roadmap](roadmap.md), are still true
- [ ] `website/privacy.html` still lists every connection the app makes, and says what `counter/` counts
- [ ] `scripts/release.sh` ends without an error
- [ ] The Gallery's list is signed again when `gallery/` changed, and is ready in `build/gallery/`
- [ ] The dmg opens on **another Mac**, downloaded with a browser, without a warning from macOS
- [ ] The version before updates to it, with its tabs back. Take both apps out of their dmg: `NUA_OLD_APP=<the old one> NUA_APP=<the new one> scripts/try-update.sh`
- [ ] A Mac with Apple silicon starts it. Intel may follow, and needs a real Intel Mac to try it on first
- [ ] Publish it, see below, and keep the dmg for the next release

### Publish

The files first and `appcast.xml` last, because the feed must not name a file that does not exist yet. One file can have up to 300 MB.

```sh
v=0.2.0
cd build/release
wrangler r2 object put selancar-downloads/Nua-$v-arm64.dmg --file Nua-$v-arm64.dmg --content-type application/x-apple-diskimage --remote
curl -sI "https://selancar-downloads.akalstack.com/Nua-$v-arm64.dmg?check" | head -1    # has to say 200
for f in *.delta; do                                  # small updates from older versions, which the feed names too
  wrangler r2 object put "selancar-downloads/$f" --file "$f" --content-type application/octet-stream --remote
done
wrangler r2 object put selancar-downloads/appcast.xml --file appcast.xml --content-type application/xml --remote
cd ../..

git tag -a v$v -m "Nua $v" <the commit the app was built from>
git push origin v$v
gh release create v$v build/release/Nua-$v-arm64.dmg --prerelease --title "Nua $v" --notes-file <its part of CHANGELOG.md>
```

Then put the link into the website and deploy it, see [its README](../website/README.md#the-download).

### The counter

Online since 2026-12-30. Deploy it again only when `counter/` changed. **The website goes online first**, because its privacy page says what is counted. People load files while it is changed: look at everything below right after the deploy, and take it back at once when anything differs.

```sh
node --test counter/*.test.js                                               # what is written down, pieces, and a counter that fails
cd counter
WRANGLER_SEND_METRICS=false wrangler deploy --dry-run                  # only checks
WRANGLER_SEND_METRICS=false wrangler deploy
cd ..
```

1. In Cloudflare's dashboard, look that **Fail open** is on for all routes of `selancar-counter`. **A deploy takes it away:** on 2027-01-01 it was off on all three afterwards. Without a paid plan a Worker runs 100,000 times a day. After that the files are then served without being counted, and not refused.
2. Look whether everything is still served. Cloudflare does not describe a Worker in front of an address that belongs to a bucket. It worked on 2026-12-30, and has to be looked at right away each time:

   ```sh
   at=https://selancar-downloads.akalstack.com
   curl -s "$at/appcast.xml?check" | cmp - build/release/appcast.xml                                      # has to say nothing
   curl -s "$at/Nua-$v-arm64.dmg?check" | cmp - build/release/Nua-$v-arm64.dmg                        # has to say nothing
   curl -s -r 1000-1999 -o /dev/null -w '%{http_code} %{size_download}\n' "$at/Nua-$v-arm64.dmg?check"  # 206 1000
   curl -s -o /dev/null -w '%{http_code}\n' "$at/Nua-0.0.0-arm64.dmg?check"                           # 404
   ```

3. Load it once without `?check`, wait a few minutes, and `scripts/counts.py` has to show one download more.

**If anything is wrong,** delete both routes in the dashboard, or run `wrangler delete` in `counter/`. The files are then served as before, and nothing is counted.

### The Gallery's list

It goes online whenever `gallery/` changed. No new Nua is needed for that.

```sh
python3 scripts/gallery.py --sign ~/somewhere-safe/gallery-key --out build/gallery    # prints the public key: it has to be the one in Info.plist
cd build/gallery
for f in $(find themes -type f 2>/dev/null) gallery.json gallery.json.sig; do                  # the list comes after the files it names
  wrangler r2 object put "selancar-downloads/gallery/$f" --file "$f" --remote
done
curl -s https://selancar-downloads.akalstack.com/gallery/gallery.json | cmp - gallery.json     # has to say nothing
cd ../..
```

Between the list and its signature an app that asks sees two that do not fit, and stays with what it has. Never upload a list with a lower number, no app would take it. A file of a theme is never changed: a new version has a new name.

### When a release is bad

Put the older `appcast.xml` back, so nobody else gets the bad version. Nua never goes back to an older version by itself, so people who have it need a new one with a higher number.

## Following Chromium's security releases

Chromium's fixes are public the day they come out, so a browser that is late is an easy target.

- **Watch** the "Stable Channel Update for Desktop" posts on [chromereleases.googleblog.com](https://chromereleases.googleblog.com). A new stable version usually comes every week.
- **Within 72 hours** for a fix that is already used in attacks. The post says "an exploit exists in the wild". Leave everything else out of that release.
- **Within a week** for the other security fixes.
- **How:** "Move to a newer Chromium" in [chromium.md](chromium.md), then `scripts/check-engine.sh`, then this checklist.

## How many people use it

`counter/` stands in front of the disk image and the update list and writes one entry for each: `download`, `update` (Nua loaded a newer one itself) or `check`, and the version. Cloudflare adds the time. Nothing else is kept: no address, not even a scrambled one, no country, no id and not the whole name of the program that asked. The app sends nothing for this. The version of a check is in the name that Sparkle always sent, `Nua/0.1.0 Sparkle/2.11.0`, and `make test ONLY=updates` looks that it stays so. A small update, a `.delta`, does not pass the counter and is not counted. The checks show which versions are in use.

Once: in Cloudflare's dashboard make an API token with **Account Analytics: Read** and nothing more. Save it in a file with the rights 0600, and name that in `NUA_COUNTS_TOKEN_FILE`. The number of the account is on the dashboard's first page.

```sh
export NUA_CLOUDFLARE_ACCOUNT=...
scripts/counts.py                             # downloads for each version, checks for each day and version, 30 days
scripts/counts.py --days 90 --json > counts-$(date +%F).jsonl     # to keep: Cloudflare forgets after three months
```

How to read them:

- **Update checks are not people.** One Mac asks up to four times a day, and more often when its owner clicks **Check for Updates**. Some never ask, because that is turned off, the Mac is asleep or somebody built the app from source.
- **For a rough number of Macs in use,** look at the checks of a usual weekday. The number lies between a quarter of them, if all Macs were on all day, and all of them, if each asked once.
- **The part of each version** says more than the total: it shows how quickly an update reaches people.
- **A download is not a person either.** Robots load files too, and one that was begun again counts again. Pieces and going on after a break do not count.
- The days are those of UTC. With very many requests Cloudflare counts a part and multiplies.

Why it is done this way: Cloudflare's own numbers go back about a month, can be estimates and do not know the version that asks. Analytics Engine costs nothing up to 100,000 entries a day, and writing one does not hold up the answer. A database would need an update for every request and could be the thing that breaks a download.

## What is in an app with Chromium

`NUA_CHROMIUM=arm64 scripts/release.sh` packs our build into the app.

The app takes 626 MB on the disk and about 175 MB as a download. Without Chromium it was 29 and 14 MB. A small update is about 2 MB when little changed, and about 16 MB from 0.1.2 to 0.2.0. How large one to a **new Chromium** is has not been measured.

- **Only for Apple silicon.** Intel may follow. It would then be an app of its own with its own feed address, such as `appcast-x64.xml`, because one app for both would be a download of about 300 MB.
- **Signing.** `scripts/sign.sh` signs everything nested by itself, helper apps too. The helpers that draw pages and graphics need the right to make machine code while they run. It is in `Resources/Entitlements/`, under the names of the helpers. If they are renamed, for example to "Nua Helper", rename those files too, or pages will probably stay blank. `scripts/with-signature.sh <command>` runs a command with the certificate in a keychain that exists only while it runs. `NUA_SIGN_TIME=none` leaves out Apple's time stamp, which is only for builds that stay on this Mac.
- **Its own part of the Keychain.** **Always Here** of Sign in for AI lies where only Nua can read and write. macOS starts an app with that right only when it carries a profile from Apple that fits its certificate. `scripts/sign.sh` takes it from the place that `NUA_PROFILE` names, and `scripts/rights.py` looks whether it fits: the certificate, the app, the date and the part of the Keychain. When something is missing or does not fit, the app is made without the right and starts as before, only without **Always Here**. A real release stops instead. The profile never goes into the repository.
- **Renewing the profile.** It belongs to one certificate. Before that one ends in December 2027, or when there is a new one: sign in to Apple's developer page, open **Certificates, Identifiers & Profiles**, choose **Profiles**, make a new one of the kind **Developer ID** for `com.akalstack.selancar` with the new certificate, and save it in that place with the rights 0600. The team has to stay the same, because the part of the Keychain has its name in it.
- **The Keychain.** Cookies and passwords are locked with a key named "Selancar Safe Storage". macOS gives it only to apps with our signature, so an app that is signed for this Mac only makes macOS ask. Tests use a pretend keychain. `scripts/check-keychain.sh` looks at the real one, and lets a second program try to get into the part that is only for Nua.
- **Room while updating.** Sparkle unpacks the new app beside the old one. For a moment that takes about 1.4 GB.
- **Memory of older versions.** `generate_appcast` unpacks every older dmg to make small updates. Three older versions, still for both kinds of Mac, needed about 5 GB in the temporary folder.
- **The list of dangerous sites and files.** The key of `NUA_SAFE_BROWSING_KEY` goes into the app's `Info.plist` and only to Google's service for this list. It can be read out of the app, so it is limited at Google to `safebrowsing.googleapis.com`. Chromium asks only that host, for its lists and for single entries (version 5, and version 4 for some), and both answer with this limit. Google's [terms](https://developers.google.com/safe-browsing/terms) allow **only what is not commercial**, so a paid plan needs Web Risk or an agreement first. They also ask that a warning only suspects, names Google and links to its advisory, and that Settings says that the list has gaps. The app does so. Without a key nothing is asked, nothing is warned of, and Settings says so. With one, Chromium keeps the list on this Mac and sends the first bytes of a scrambled address only when one looks like an entry. Chromium's other reports, which contain whole addresses, are off in our build: those about downloads, about passwords and of its own model for traps.
- **Rights for hardware.** Bluetooth and USB are for signing in with a phone or a security key. macOS asks before the first use of Bluetooth.

### Widevine, once there is a contract

Nothing of this is on today. The steps as castLabs and Chromium describe them, not tried:

1. The contract and the check by Google's partner, which also says how each build is signed.
2. `enable_widevine = true` in `chromium/args/common.gn`, and a new build. Chromium then fetches Google's module as a component of its own. It is never copied out of Chrome and never put into this repository.
3. Every release is signed by the partner's service, after the framework is in the app and before `scripts/sign.sh`. Any change afterwards makes the signature worthless.
4. Play a protected test video in a normal tab, then offer the sites with protected playback to go back to the normal engine.

## How updates work in the app

- Nua looks every six hours, and right after starting when the last time is longer ago. The question carries the version and nothing else about the Mac.
- A new version loads in the background and is checked against the key **before** it is unpacked. The feed is signed as well, so nobody on the way can change what it offers.
- One small button shows in the toolbar. The new version takes its place when the person restarts or quits, and all tabs come back even when Nua normally starts with a new tab.
- An app that was not opened from the Applications folder may not be able to replace itself. Nua then says to move it there.
- An app built from source has no feed address. It never looks for updates and says so in Settings.
- The code is in `Sources/Nua/Updates`. [Sparkle](https://sparkle-project.org) does the loading, checking and replacing. The interface is ours.
