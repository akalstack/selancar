# Releasing Selancar

Nothing has been released yet. `scripts/release.sh` prepares a release and never uploads one. That last step is always done by a person.

## Practice, without any account

```sh
make release                                        # the same as scripts/release.sh --dry-run
SELANCAR_APP=build/Selancar.app make release        # quicker: uses the app that is built already
scripts/try-update.sh                               # version A becomes B on this Mac, and refuses wrong files
```

Both work with a signing key that exists only while they run. The result of a dry run lies in `build/release/`. Do not give it to anyone.

## Once, before the first release

These need the owner.

1. **Apple Developer account.** Create a "Developer ID Application" certificate in it. `security find-identity -v -p codesigning` then shows its name.
2. **Notarization.** `xcrun notarytool store-credentials selancar` asks for the account and keeps it in the Keychain under that name.
3. **The key for updates.** Every Selancar only accepts updates signed with it.
   ```sh
   swift scripts/update-key.swift ~/somewhere-safe/selancar-update-key   # prints the public key
   ```
   Keep the file outside the repository, with a copy in a second safe place. **If it is lost,** older versions can only be updated by hand. **If it is stolen,** somebody could sign an update, though they would also need a place in our feed.
   The real one was made on 2026-12-24. Its public half is `sWduOOWNJco5g/R8r7LZHvsDkICnP9Rdotwhc7ez8J4=`. Never make another one after the first release.
4. **An address** for the feed and the files. It is `https://selancar-downloads.akalstack.com/`, a store on Cloudflare (R2) named `selancar-downloads`. It must never change, because every installed Selancar asks there. The website is at `https://selancar.akalstack.com`.

## Every release

```sh
export SELANCAR_VERSION=0.2.0
export SELANCAR_SIGN_IDENTITY="Developer ID Application: Name (TEAM)"
export SELANCAR_NOTARY_PROFILE=selancar
export SELANCAR_KEY_FILE=~/somewhere-safe/selancar-update-key
export SELANCAR_UPDATE_KEY="sWduOOWNJco5g/R8r7LZHvsDkICnP9Rdotwhc7ez8J4="
export SELANCAR_FEED_URL=https://selancar-downloads.akalstack.com/appcast.xml
export SELANCAR_DOWNLOADS_URL=https://selancar-downloads.akalstack.com/
export SELANCAR_SAFE_BROWSING_KEY=...    # from Google, for its list of dangerous sites. Never in the repository
export SELANCAR_OLD_RELEASES=~/selancar-releases    # the dmg files of the last three versions
scripts/release.sh
```

### Checklist

- [ ] The app contains **no player of its own for H.264, AAC and HEVC**: `scripts/chromium/codecs.sh` passes for each built Chromium
- [ ] The newest **Chromium security release** is in it (see below), once Selancar runs on Chromium
- [ ] The build did **not** say that it cannot warn of dangerous sites, and Google's test pages at `testsafebrowsing.appspot.com` are stopped
- [ ] `make build`, `make test-all` and `make try-update` pass on the commit
- [ ] CHANGELOG names the version and says what changed in plain words
- [ ] `docs/DEFERRED.md` and "What does not work yet" on the website are still true
- [ ] `website/privacy.html` still lists every connection the app makes
- [ ] `scripts/release.sh` ends without an error
- [ ] The dmg opens on **another Mac**, downloaded with a browser, without a warning from macOS
- [ ] The version before updates to it, with its tabs back. Try it with the real feed at a test address first
- [ ] A Mac with Apple silicon starts it. Intel may follow, and needs a real Intel Mac to try it on first
- [ ] Upload the dmg and `.delta` files **first**, and `appcast.xml` last. Otherwise the feed names files that do not exist yet. `wrangler r2 object put selancar-downloads/<name> --file <file> --remote` uploads one, up to 300 MB
- [ ] Tag the commit, and keep the dmg for the next release

### When a release is bad

Put the older `appcast.xml` back, so nobody else gets the bad version. Selancar never goes back to an older version by itself, so people who have it need a new one with a higher number.

## Following Chromium's security releases

This starts as soon as Selancar ships with Chromium. Chromium's fixes are public the day they come out, so a browser that is late is an easy target.

- **Watch** the "Stable Channel Update for Desktop" posts on [chromereleases.googleblog.com](https://chromereleases.googleblog.com). A new stable version usually comes every week.
- **Within 72 hours** for a fix that is already used in attacks. The post says "an exploit exists in the wild". Leave everything else out of that release.
- **Within a week** for the other security fixes.
- **How:** "Move to a newer Chromium" in [chromium.md](chromium.md), then `scripts/check-engine.sh`, then this checklist.
- **Who:** two people should be able to do it, so that a holiday does not stop it. Until then the owner decides who watches.

## What changes with Chromium

The release and update parts were built with it in mind. `SELANCAR_CHROMIUM=arm64 scripts/release.sh` packs our build into the app.

| | With WebKit | With Chromium |
| --- | --- | --- |
| App on disk | 29 MB, when it was for both kinds of Mac | 593 MB for Apple silicon |
| Download | 14 MB | 152 MB |
| Making the dmg | seconds | 1 min 20 s |
| Small update, only our own part changed a little | small | 6 KB, made in 4 s |

Measured on 23 December 2026 on an M4 with a build that is not the fully optimized one. How big the small update to a **new Chromium** is has not been measured.

- **Only for Apple silicon.** Intel may follow. It would then be an app of its own with its own feed address, such as `appcast-x64.xml`, because one app for both would be a download of about 300 MB.
- **Updating works.** An app with Chromium inside was updated by `scripts/try-update.sh` on this Mac, and came back with its tabs.
- **Signing.** `scripts/sign.sh` signs everything nested by itself, helper apps too. The helpers that draw pages and graphics need the right to make machine code while they run. It is in `Resources/Entitlements/`, under the names of the helpers. If they are renamed, for example to "Selancar Helper", rename those files too, or pages will probably stay blank. Tried with the real certificate on 23 December 2026, without sending it to Apple. `scripts/with-signature.sh <command>` runs a command with the certificate in a keychain that exists only while it runs. `SELANCAR_SIGN_TIME=none` leaves out Apple's time stamp, which is only for builds that stay on this Mac.
- **Its own part of the Keychain.** **Always Here** of Sign in for AI lies where only Selancar can read and write. macOS starts an app with that right only when it carries a profile from Apple that fits its certificate. `scripts/sign.sh` takes it from `~/.ramu-signing/selancar/Selancar.provisionprofile` (`SELANCAR_PROFILE` names another place), and `scripts/rights.py` looks whether it fits: the certificate, the app, the date and the part of the Keychain. When something is missing or does not fit, the app is made without the right and starts as before, only without **Always Here**. A real release stops instead. The profile never goes into the repository.
- **Renewing the profile.** It belongs to one certificate. Before that one ends in December 2027, or when there is a new one: sign in to Apple's developer page, open **Certificates, Identifiers & Profiles**, choose **Profiles**, make a new one of the kind **Developer ID** for `com.akalstack.selancar` with the new certificate, and save it in that place with the rights 0600. The team has to stay the same, because the part of the Keychain has its name in it.
- **The Keychain.** Cookies and passwords are locked with a key named "Selancar Safe Storage". macOS gives it only to apps with our signature, so an app that is signed for this Mac only makes macOS ask. Tests use a pretend keychain. `scripts/check-keychain.sh` looks at the real one, and lets a second program try to get into the part that is only for Selancar.
- **Room while updating.** Sparkle unpacks the new app beside the old one. For a moment that takes about 1.4 GB.
- **Memory of older versions.** `generate_appcast` unpacks every older dmg to make small updates. Three older versions, still for both kinds of Mac, needed about 5 GB in the temporary folder.
- **The list of dangerous sites and files.** The key of `SELANCAR_SAFE_BROWSING_KEY` goes into the app's `Info.plist` and only to Google's service for this list. It can be read out of the app, so limit it at Google to the Safe Browsing API. Without a key nothing is asked, nothing is warned of, and Settings says so. With one, Chromium keeps the list on this Mac and sends the first bytes of a scrambled address only when one looks like an entry. Chromium's other reports, which contain whole addresses, are off in our build: those about downloads, about passwords and of its own model for traps.
- **Rights for hardware.** Bluetooth and USB are for signing in with a phone or a security key. macOS asks before the first use of Bluetooth.

### Widevine, once there is a contract

Nothing of this is on today, and nobody has been asked. It waits for the owner, see [what is deferred](DEFERRED.md#stage-4x). The steps as castLabs and Chromium describe them, not tried:

1. The contract and the check by Google's partner, which also says how each build is signed.
2. `enable_widevine = true` in `chromium/args/common.gn`, and a new build. Chromium then fetches Google's module as a component of its own. It is never copied out of Chrome and never put into this repository.
3. Every release is signed by the partner's service, after the framework is in the app and before `scripts/sign.sh`. Any change afterwards makes the signature worthless.
4. Play a protected test video in a normal tab, then offer the sites with protected playback to go back to the normal engine.

## How updates work in the app

- Selancar looks every six hours, and right after starting when the last time is longer ago. The question carries the version and nothing else about the Mac.
- A new version loads in the background and is checked against the key **before** it is unpacked. The feed is signed as well, so nobody on the way can change what it offers.
- One small button shows in the toolbar. The new version takes its place when the person restarts or quits, and all tabs come back even when Selancar normally starts with a new tab.
- An app that was not opened from the Applications folder may not be able to replace itself. Selancar then says to move it there.
- An app built from source has no feed address. It never looks for updates and says so in Settings.
- The code is in `Sources/Selancar/Updates`. [Sparkle](https://sparkle-project.org) does the loading, checking and replacing. The interface is ours.
