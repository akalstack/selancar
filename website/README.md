# Website

Online at https://selancar.akalstack.com. Plain files, without scripts, tracking or anything from another server. Open `index.html`, or run `python3 -m http.server -d website 8130`.

- **Host:** Cloudflare, as static files without a Worker script. `wrangler.jsonc` holds the address, `_headers` the headers, and `.assetsignore` what is not served.
- **Deploy,** with [wrangler](https://developers.cloudflare.com/workers/wrangler/) installed and signed in. A push to GitHub does not deploy.

  ```sh
  cd website
  WRANGLER_SEND_METRICS=false wrangler deploy --dry-run   # only checks
  WRANGLER_SEND_METRICS=false wrangler deploy
  ```

- **The words have to be true.** When the app changes, check the list of what does not work yet and every connection on the privacy page, then deploy. The privacy page stays marked as a draft until a lawyer has checked it.
- **Pictures** come from the real app with `scripts/site-pictures.sh`. Take new ones when the interface changes. Nothing in them is drawn or edited, and the pages in them are the local test pages from `Tools/demo`.
- **Colors** are those of the app. The font is Plus Jakarta Sans under the [SIL Open Font License](fonts/PlusJakartaSans-OFL.txt).
- **There is no download yet.** The owner approves it first, see [DEFERRED.md](../docs/DEFERRED.md). Then replace the download button.
