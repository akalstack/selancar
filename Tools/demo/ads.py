"""A page with made-up ads and trackers, and what of them was really asked for. The hosts exist only on this Mac:
news.localhost is the site, partner.localhost another one that is on no list, ads.localhost the one that is on it."""

import json
import threading

ASKED = []
LOCK = threading.Lock()

# Every name says who asks and how. "own" and "partner" have to arrive, "ad" never.
PAGE = """<!doctype html><meta charset=utf-8><title>Ads|waiting</title><h1>Harbour news</h1>
<script>
const at = (host, name) => `http://${host}.localhost:${location.port}/ads/file/${name}`;
const add = (tag, address, id) => { const it = document.createElement(tag); it.src = address; if (id) it.id = id; document.body.append(it); return it; };
onload = async () => {
  const quiet = promise => promise.catch(() => {});
  add('script', '/ads/file/own-script'); add('img', '/ads/file/own-picture');
  add('script', at('partner', 'partner-script')); add('script', at('ads', 'ad-script'));
  add('img', at('ads', 'ad-picture'), 'picture').width = 300;
  add('iframe', at('ads', 'ad-frame'), 'frame');
  add('iframe', `http://partner.localhost:${location.port}/ads/frame`);
  add('script', `http://partner.localhost:${location.port}/ads/hop/ad-redirect`);
  quiet(fetch(at('ads', 'ad-fetch'), { mode: 'no-cors' }));
  navigator.sendBeacon(at('ads', 'ad-beacon'));
  try { new WebSocket(`ws://ads.localhost:${location.port}/ads/file/ad-socket`); } catch {}
  new Worker('/ads/worker');
  await new Promise(done => setTimeout(done, 1500));
  const height = id => document.getElementById(id).getBoundingClientRect().height;
  document.title = `Ads|${height('picture')}|${height('frame')}`;
};
</script>"""

FRAME = """<!doctype html><meta charset=utf-8><script>
fetch(`http://ads.localhost:${location.port}/ads/file/ad-in-frame`, { mode: 'no-cors' }).catch(() => {});
fetch('/ads/file/partner-in-frame');</script>"""

WORKER = """fetch(`http://ads.localhost:${location.port}/ads/file/ad-in-worker`, { mode: 'no-cors' }).catch(() => {});
fetch('/ads/file/own-in-worker');"""


def answer(handler, path):
    """`path` is what comes after /ads/."""
    if path.startswith("hop/"):
        port = handler.server.server_address[1]
        handler.send_response(302)
        handler.send_header("Location", f"http://ads.localhost:{port}/ads/file/{path[4:]}")
        handler.send_header("Content-Length", "0")
        return handler.end_headers()
    kind, body = "text/html", ""
    if path == "page":
        body = PAGE
    elif path == "frame":
        body = FRAME
    elif path == "worker":
        kind, body = "text/javascript", WORKER
    elif path == "asked":
        # Tells it once, and begins again.
        with LOCK:
            body = "<!doctype html><title>" + json.dumps(sorted(set(ASKED))).replace('"', "&quot;") + "</title>"
            ASKED.clear()
    elif path.startswith("file/"):
        with LOCK:
            ASKED.append(path[5:])
        kind = "text/html" if path.endswith("frame") else "image/gif" if path.endswith("picture") else "text/javascript"
    data = body.encode()
    handler.send_response(200)
    handler.send_header("Content-Type", kind + "; charset=utf-8")
    handler.send_header("Cache-Control", "no-store")
    handler.send_header("Content-Length", str(len(data)))
    handler.end_headers()
    handler.wfile.write(data)
