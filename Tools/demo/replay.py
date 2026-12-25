"""Pages with something private on them, for the pictures that Replay keeps. Whatever nobody may read later is bright
magenta, so a check finds it in a saved picture by its color. "PORT" is where these pages are."""

HEAD = """<!doctype html><meta charset=utf-8><title>%s</title><style>body{font:16px system-ui;margin:24px}
.s{background:#f0f!important;color:#000;border:2px solid #f0f} input{font-size:16px;padding:6px} label{display:block;margin:10px 0}</style>"""
FIELD = '<label>Password <input class=s type=password value="harbour-7731"></label>'
SAYS = '<p>You wrote <span class=s>harbour-7731</span> before.</p>'


def secret(word):
    """In places that are as wide as the word, with something after them."""
    return (f'<label>Password <input class=s type=password value="{word}"></label><p>You wrote <span class=s>{word}</span> before.</p>'
            f'<div style="display:flex"><div><p><span class=s>{word}</span></p></div><a href="#">Copy</a></div>'
            f'<div style="display:inline-block"><p><span class=s>{word}</span></p></div> <button>Copy</button>'
            f'<label>Again <input class=s type=password value="{word}" style="width:{len(word)}ch"> <b>Fine</b></label><p>Welcome.</p>')


PAGES = {
    # Nothing private, in the same color: the check has to see it here, or it proves nothing.
    "open": '<p>A <span class=s>free day</span> at the beach.</p><button>Next</button>',
    "password": FIELD + "<button>Sign in</button>",
    "shown": FIELD + "<script>document.querySelector('input').type = 'text'</script>",
    "card": '<label>Card number <input class=s autocomplete=cc-number value="4111 1111 1111 1111"></label>'
            '<label>Security code <input class=s name=cvc value=737></label>'
            '<p>Paying with <span class=s>4111111111111111</span> or <span class=s>4111-1111-1111-1111</span></p>',
    # Only its words say what it is for.
    "words": '<label>Kode verifikasi <input class=s value=482913></label><p>Kode Anda <b class=s>482913</b></p>',
    "digits": "<p>Code</p>" + "".join(f'<input class=s maxlength=1 size=1 value={d}>' for d in "482913") + "<p>So <i class=s>482913</i></p>",
    "echo": FIELD + SAYS + '<p class=s style="display:inline-block">har<b>bour-</b><i>7731</i></p><input class=s value="harbour-7731">',
    # The next page of the same site says it again.
    "next": SAYS + "<p>Welcome back.</p>",
    "same": '<iframe src="/replay/password" width=420 height=160 style="margin:40px;border:9px solid #ddd"></iframe>',
    "other": '<p>Pay below.</p><iframe src="http://other.example:PORT/replay/card" width=520 height=260></iframe>',
    "nested": '<iframe src="http://other.example:PORT/replay/same" width=620 height=360></iframe>',
    "shadow": """<div id=host></div><script>host.attachShadow({mode:'open'}).innerHTML =
      '<style>.s{background:#f0f;border:2px solid #f0f}</style><input class=s type=password value="harbour-7731"><p class=s>harbour-7731</p>'</script>""",
    "closed": """<pay-box style="display:block;width:400px"></pay-box><script>document.querySelector('pay-box').attachShadow({mode:'closed'}).innerHTML =
      '<input style="background:#f0f;border:2px solid #f0f" type=password value="harbour-7731">'</script>""",
    "turned": '<div style="transform:rotate(12deg) scale(1.4);transform-origin:0 0;margin:80px 60px">' + FIELD + SAYS + "</div>",
    "long": "<p>Waves.</p>" * 60 + FIELD + SAYS + "<p>Waves.</p>" * 60 + "<script>scrollTo(0, 2000)</script>",
    # The same but for the length of the secret. Both pictures have to be the same too.
    "brief": secret("surf"),
    "lengthy": secret("surf-by-the-old-harbour-7731"),
    # A frame with nothing private beside one that has. Only the second may be covered.
    "beside": '<iframe src="http://third.example:PORT/replay/open" width=420 height=140></iframe>'
              '<iframe src="http://other.example:PORT/replay/card" width=520 height=260></iframe>',
    # What is typed in one frame stands in the next, once of the same site and once of another one.
    "preview": '<iframe src="http://other.example:PORT/replay/paid" width=420 height=140></iframe>'
               '<iframe src="http://other.example:PORT/replay/card" width=520 height=260></iframe>'
               '<iframe src="http://third.example:PORT/replay/paid" width=420 height=140></iframe>',
    "paid": '<p>Paying with <span class=s>4111 1111 1111 1111</span></p>',
    # It jumps to another place all the time, and may get no picture at all.
    "jumps": '<div id=box style="position:relative">' + FIELD + "</div><script>let n = 0; setInterval(() => { box.style.top = (n++ % 5) * 90 + 'px' }, 40)</script>",
    # Once, a moment after it was there.
    "moves": '<div id=box style="position:relative">' + FIELD + SAYS + "</div><script>setTimeout(() => { box.style.top = '260px' }, 60)</script>",
    "glides": '<div style="animation:g 1.2s linear infinite alternate;position:relative">' + FIELD + "</div><style>@keyframes g{to{transform:translateY(300px)}}</style>",
    "form": '<label>Name <input name=name></label><button onclick="document.title = \'pressed\'">Save</button>',
}


def answer(path, port):
    name = path.removeprefix("/replay/")
    if path.startswith("/replay/") and name in PAGES:
        return HEAD % f"replay {name}" + PAGES[name].replace("PORT", str(port))
