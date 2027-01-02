# Website

Online at https://nua.akalstack.com. Plain files, without tracking or anything from another server. What we count is described on the privacy page and done by `counter/`, outside this folder. Open `index.html`, or run `python3 -m http.server -d website 8130`.

- **Host:** Cloudflare, as static files without a Worker script. `wrangler.jsonc` holds the address, `_headers` the headers, and `.assetsignore` what is not served.
- **Deploy,** with [wrangler](https://developers.cloudflare.com/workers/wrangler/) installed and signed in. A push to GitHub does not deploy.

  ```sh
  cd website
  WRANGLER_SEND_METRICS=false wrangler deploy --dry-run   # only checks
  WRANGLER_SEND_METRICS=false wrangler deploy
  ```

- **The words have to be true.** When the app changes, check the list of what does not work yet and every connection on the privacy page, then deploy. The privacy page has to name every connection of the app.
- **Pictures** come from the real app with `scripts/site-pictures.sh`. Take new ones when the interface changes. Nothing in them is drawn; some are cut to a part of the window. Each large one is there twice, `-2x` with 2400 by 1536 pixels and the other with half of that, and the browser takes the one that fits. Phones get their own: `-small` is a small window, so its words can be read, and `-close` a part of the window, taken with four pixels for each point. The pages in them are made up, in `Tools/demo`.
- **Sharp on every screen.** `node scripts/site-sharp.mjs` opens the page at the sizes of phones, tablets and Macs, and fails when a picture has fewer pixels than its place shows. Run it before each deploy, and afterwards with `https://nua.akalstack.com`. A new picture under an old name gets the next number in `index.html`, as in `task-card-light.webp?2`, or phones show the old one for up to a day.
- **Movement** follows the scrolling and is CSS. Only the sea needs `page.js`, which draws the waves and lets the window float on them. Where a browser cannot do that, with reduced motion and on a small window, everything stands still and is complete. Look at both after a change.
- **Colors** are those of the app. The font is Plus Jakarta Sans under the [SIL Open Font License](fonts/PlusJakartaSans-OFL.txt).
- **The download** is linked since 2026-12-30, see below.

## The download

For a new version, when its disk image is online, change these places and deploy:

1. In `index.html`, the address and the number in both buttons `Download 0.2.0 for Mac`, the sentence under the lower one, and the one under "What does not work yet".
2. The version at the top of `privacy.html`, and the link in the [README](../README.md) of the repository.
3. The list under "What does not work yet", with what is true by then.

Open the address once before, it has to answer with the file:

```sh
curl -sI https://selancar-downloads.akalstack.com/Nua-0.2.0-arm64.dmg | head -1
```
