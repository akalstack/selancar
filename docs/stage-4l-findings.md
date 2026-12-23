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
