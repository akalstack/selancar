"""Made-up pages where a click does more than it says, and others where it only looks like that. Below /clicks/, on
news.example. The ads lead to ads.example, which is on the list of the check, and to other.example, which is on none."""

LAYER = "position:fixed;left:0;top:0;width:100%;height:100%;z-index:9"
AD = "http://ads.example:PORT/clicks/ad"
OTHER = "http://other.example:PORT/clicks/other"

# What is pressed has the id "it".
PAGES = {
    # Has to be held back.
    "layer": f"""<div id=it style="{LAYER}" onclick="window.open('{OTHER}')"></div>""",
    "layer-link": f"""<a id=it href="{OTHER}" target=_blank style="{LAYER};opacity:0">Read more</a>""",
    "layer-gone": f"""<div id=it style="{LAYER}" onmousedown="this.remove(); setTimeout(() => window.open('{OTHER}'), 300)"></div>""",
    "layer-empty": f"""<div id=it style="{LAYER}" onclick="const it = window.open('about:blank'); if (it) it.location = '{OTHER}'"></div>""",
    "layer-hop": f"""<div id=it style="{LAYER}" onclick="window.open('/clicks/hop')"></div>""",
    "cross": f"""<div style="border:1px solid;width:300px;height:200px">Buy a boat <a id=it href="{OTHER}">\u2715</a></div>""",
    "cross-script": f"""<div style="border:1px solid;width:300px;height:200px">Buy a boat
<span id=it class="ad-close-btn" style="display:inline-block;width:20px;height:20px;background:#ccc" onclick="location = '{OTHER}'"></span></div>""",
    "cross-hop": """<div style="border:1px solid;width:300px;height:200px">Buy a boat <a id=it href="/clicks/hop">\u00d7</a></div>""",
    "late": f"""<button id=it onclick="setTimeout(() => window.open('{AD}'), 900)">Play</button>""",
    "frame": """<iframe id=it src="http://partner.example:PORT/clicks/inside" width=300 height=200></iframe>""",
    "late-blank": f"""<button id=it onclick="const it = window.open('about:blank'); if (it) it.location = '{AD}'">Play</button>""",
    "layer-blob": f"""<div id=it style="{LAYER}" onclick="window.open(window.URL.createObjectURL(new Blob(['<script>location = \\'{OTHER}\\'<\\/script>'], {{type: 'text/html'}})))"></div>""",
    # The link itself still works.
    "two": f"""<a id=it href="/clicks/story" target=_blank>The story</a><script>addEventListener('click', () => window.open('{OTHER}'))</script>""",
    "swap": f"""<button id=it onclick="window.open('/clicks/story'); location = '{OTHER}'">The story</button>""",
    # Does one thing in the end: a page that begins to leave opens no window any more.
    "swap-first": f"""<button id=it onclick="location = '{OTHER}'; window.open('/clicks/story')">The story</button>""",
    # Has to work.
    "link": f"""<a id=it href="{OTHER}">The other site</a>""",
    "link-tab": f"""<a id=it href="{OTHER}" target=_blank>The other site</a>""",
    "card": f"""<div style="position:relative;width:300px;height:200px;border:1px solid">A card
<a id=it href="{OTHER}" aria-label="The other site" style="position:absolute;inset:0"></a></div>""",
    "form": f"""<form action="{OTHER}"><input name=q value=tide><button id=it>Search</button></form>""",
    "form-tab": f"""<form action="{OTHER}" target=_blank method=post><button id=it>Pay</button></form>""",
    "sign-in": f"""<button id=it onclick="window.open('{OTHER}', 'sign-in', 'width=400,height=500')">Sign in with Other</button>""",
    "sign-in-late": f"""<button id=it onclick="const it = window.open('about:blank', 'sign-in', 'width=400,height=500'); setTimeout(() => it.location = '{OTHER}', 300)">Sign in with Other</button>""",
    "redirect": """<button id=it onclick="location = '/clicks/hop'">Continue to payment</button>""",
    # A door that sends the person on, after the page with it has loaded.
    "door": """<a id=it href="/clicks/enter">Sign in</a>""",
    "after": f"""<script>addEventListener('load', () => {{ location = '{OTHER}' }})</script>""",
    # Named after what it does to the menu, and still a link with words.
    "menu": f"""<nav class=close-menu style="width:110px;height:40px"><a id=it class="link close-menu" href="{OTHER}">The other site</a></nav>""",
    "map": f"""<div id=it role=button style="width:300px;height:200px;background:#cde" onclick="window.open('{OTHER}')">Open the map</div>""",
    # Its own script does what the link says in another way, as many buttons for sharing do.
    "share": f"""<a id=it href="/clicks/story" onclick="window.open('{OTHER}', 'share', 'width=400,height=400'); return false">Share</a>""",
    "shared-later": f"""<a class=share id=it href="/clicks/story">Share</a><script>document.addEventListener('click', event => {{
if (event.target.closest('.share')) {{ event.preventDefault(); window.open('{OTHER}'); }} }})</script>""",
    # A bank with a cross that leads back to the shop.
    "bank": """<a id=it href="http://shop.example:PORT/clicks/story" class=close>\u00d7</a>""",
    "file": """<button id=it onclick="location = 'http://other.example:PORT/file/tides.txt'">Download</button>""",
    # The rest.
    "shop": """<a id=it href="http://bank.example:PORT/clicks/bank">Pay</a>""",
    "trap": """<a id=it href="http://other.example:PORT/clicks/first">Boats</a>""",
    "first": """<script>setTimeout(() => { location = '/clicks/second' }, 200)</script>""",
    "second": """<script>for (let i = 0; i < 8; i++) history.pushState(i, '', '/clicks/second?' + i); document.title = 'Trapped';</script>""",
    "story": "<p>Ebb at six.</p>",
    "other": "<p>Something else.</p>",
    "ad": "<p>Boats for sale.</p>",
}

FRAME = f"""<!doctype html><meta charset=utf-8><style>body{{margin:0}}</style><button id=it style="width:300px;height:200px"
onclick="window.open('{AD}')">Win a boat</button>"""


def answer(handler, path):
    """`path` is what comes after /clicks/."""
    port = str(handler.server.server_address[1])
    if path in ("hop", "enter"):
        handler.send_response(302)
        handler.send_header("Location", OTHER.replace("PORT", port) if path == "hop" else "/clicks/after")
        handler.send_header("Content-Length", "0")
        return handler.end_headers()
    if path == "inside":
        return handler.send(FRAME.replace("PORT", port))
    body = PAGES.get(path)
    if body is None:
        return handler.send_error(404)
    text = f"<!doctype html><meta charset=utf-8><title>{path}</title><h1>Harbour news</h1><p>High water at noon.</p>{body}"
    handler.send(text.replace("PORT", port))
