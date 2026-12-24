# Everyday sites
What was really tried, and what only looks right on test pages. Signing in, a call with others and a payment need the owner's accounts, and nothing here signs in anywhere. "By you" means that it waits for the owner. Update the line when somebody tried it.

| Site | What it needs | Tried with test pages on this Mac | The site itself |
| --- | --- | --- | --- |
| Google Meet | Camera, microphone, sharing the screen | Pretended devices, changing them in a call, sharing a tab | Not tried. By you |
| Zoom in the browser | The same, and its own video code | As above | Not tried. By you |
| WhatsApp Web | Pairing with a phone, notifications, voice messages | Recording, notifications while the site is open | Not tried. By you |
| YouTube | H.264 or VP9, Media Source, full screen, the media player | MP4, HLS and Media Source | Not tried |
| Spotify | Protected sound (Widevine) | Does not play in our Chromium. The Mac's own engine plays FairPlay only | Not tried. By you |
| Netflix | Protected video | A tab with the Mac's own engine, with made-up protected video | Not tried. By you |
| Google Docs | Typing, the clipboard, printing | Typing, copying and printing on test pages | Not tried. By you |
| A bank | Passkeys, one-time codes, a strict check of the browser | Passkeys with a pretended key, codes from Apple Passwords | Not tried. By you |
| A shop | Addresses, cards, Apple Pay | Addresses and cards in made-up forms. Apple Pay is only in the Mac's own engine | Not tried. By you |

## What only a person can try
macOS asks for some of this in windows of its own, or it needs a thing that is plugged in.

- The preview with a real camera, a headset that is taken off in a call, and AirPods
- The questions of macOS for the camera, the microphone, the screen and Bluetooth
- Sharing a real window and the whole screen with somebody who sees it
- A passkey on a phone (the code is on our card), one on a security key, and one from Bitwarden
- A device with USB, Bluetooth, HID or a serial port
- Filling in a real card, which asks for Touch ID each time
- A proxy of a company, and one of a VPN provider
