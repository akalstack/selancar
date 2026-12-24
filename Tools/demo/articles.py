"""Made-up articles of many kinds, and pages that only look like one. For the reader view.

ARTICLES and OTHERS are the names below /articles/. In an article every sentence with [k1], [k2] … has to be in the
reader, and nothing with [x]. Each picture that belongs to it is called keep-<n>.svg.
"""
ENGLISH = ("The bay fills twice a day, and each time the water brings a little more sand to the northern shore. "
           "People who grew up here read it like a clock, without ever thinking about the moon that sets it. "
           "On calm mornings the first line of foam shows where the bottom rises, long before a wave breaks there. ")
GERMAN = ("Die Bucht füllt sich zweimal am Tag, und jedes Mal bringt das Wasser etwas mehr Sand an das nördliche Ufer. "
          "Wer hier aufgewachsen ist, liest das wie eine Uhr, ohne an den Mond zu denken, der sie stellt. ")
ARABIC = ("يمتلئ الخليج مرتين في اليوم، وفي كل مرة يحمل الماء قليلا من الرمل إلى الشاطئ الشمالي. "
          "يقرأ الناس الذين كبروا هنا ذلك مثل ساعة، دون أن يفكروا في القمر الذي يضبطها. ")
HEBREW = ("המפרץ מתמלא פעמיים ביום, ובכל פעם המים מביאים עוד מעט חול אל החוף הצפוני. "
          "מי שגדל כאן קורא את זה כמו שעון, בלי לחשוב על הירח שמכוון אותו. ")
JAPANESE = ("湾は一日に二度満ち、そのたびに水は北の岸へ少しずつ砂を運んでくる。"
            "ここで育った人たちは、それを動かす月のことを考えもせずに、時計のように読み取る。"
            "穏やかな朝には、波が砕けるずっと前に、最初の泡の線が海底の浅くなる場所を教えてくれる。")
CHINESE = ("海湾每天涨满两次，每一次海水都会把少许沙子带到北岸。"
           "在这里长大的人像看钟一样看它，从不去想是月亮在拨动它。"
           "在平静的早晨，第一道泡沫会在海浪破碎之前很久就指出海底变浅的地方。")
RUSSIAN = ("Залив наполняется дважды в день, и каждый раз вода приносит немного песка к северному берегу. "
           "Те, кто здесь вырос, читают это как часы и не думают о луне, которая их заводит. ")

AROUND = ("""<nav><ul>""" + "".join(f'<li><a href="/page/{n}">Section {n} [x]</a></li>' for n in range(12)) + """</ul></nav>
<div class="cookie-banner" id="consent"><p>We value your privacy, says this box [x].</p><button>Accept</button></div>""")
BELOW = ("""<aside class="related sidebar"><h3>More to read [x]</h3><ul>"""
         + "".join(f'<li><a href="/page/{n}">Another story about the sea, number {n} [x]</a></li>' for n in range(9))
         + """</ul></aside><div class="advertisement ad-banner"><a href="/page/3">Buy a board now [x]</a></div>
<div class="comments" id="comments"><h3>Comments [x]</h3><p>First [x]</p></div><footer>About us, imprint [x]</footer>""")


class Text:
    """Counts the marks."""
    def __init__(self, language=ENGLISH):
        self.language, self.count, self.pictures = language, 0, 0

    def mark(self):
        self.count += 1
        return f"[k{self.count}]"

    def p(self, times=1):
        return "".join(f"<p>{self.language * 2}{self.mark()}</p>" for _ in range(times))

    def picture(self, more=""):
        self.pictures += 1
        return f'<img src="/articles/keep-{self.pictures}.svg" alt="The bay, {self.pictures}" width="640" height="360" {more}>'


def whole(title, body, lang="en", more="", around=True, head=""):
    return f"""<!doctype html><html lang="{lang}" {more}><head><meta charset="utf-8"><title>{title}</title>{head}
<style>body{{font:16px system-ui;margin:0 auto;max-width:900px}}nav,aside{{background:#eee}}img{{max-width:100%}}</style></head>
<body>{AROUND if around else ""}{body}{BELOW if around else ""}
<script>document.body.dataset.ran = Number(document.body.dataset.ran || 0) + 1; window.pageAlive = Math.random();</script></body></html>"""


def article(title, inner, **rest):
    return whole(title, f"<main><article><h1>{title}</h1>{inner}</article></main>", **rest)


def plain(t):
    return article("How the bay moves its sand", '<p class="byline">By Nora Example</p>' + t.p(6))
def news(t):
    head = '<meta property="og:type" content="article"><meta property="og:site_name" content="The Example Tide">'
    return article("Harbour stays open", t.p(2) + f"<figure>{t.picture()}<figcaption>The harbour at noon {t.mark()}</figcaption></figure>"
                   + '<div class="ad-banner advertisement"><p>Sponsored: a watch [x]</p></div>' + t.p(4), head=head)
def long(t):
    return article("A year at the shore", "".join(f"<h2>Month {n} {t.mark()}</h2>" + t.p(6) for n in range(1, 13)))
def arabic(t): return article("كيف يحرك الخليج رماله", t.p(6), lang="ar", more='dir="rtl"')
def hebrew(t): return article("איך המפרץ מזיז את החול", t.p(6), lang="he", more='dir="rtl"')
def japanese(t): return article("湾が砂を動かす仕組み", t.p(6), lang="ja")
def chinese(t): return article("海湾如何搬运沙子", t.p(6), lang="zh")
def german(t): return article("Wie die Bucht ihren Sand bewegt", t.p(6), lang="de")
def russian(t): return article("Как залив двигает песок", t.p(6), lang="ru")
def table(t):
    rows = "".join(f"<tr><td>Day {n}</td><td>{n}.4 m {t.mark()}</td><td>0.{n} m</td></tr>" for n in range(1, 9))
    return article("High and low water", t.p(3) + f"<table><caption>Heights {t.mark()}</caption><thead><tr><th>Day</th><th>High</th>"
                   f"<th>Low</th></tr></thead><tbody>{rows}</tbody></table>" + t.p(3))
def code(t):
    return article("Reading a tide gauge", t.p(3) + f"<pre><code>def height(day):\n    # {t.mark()}\n    return table[day] &lt; 3\n</code></pre>"
                   + t.p(2) + f"<p>Call <code>height(4)</code> once, and keep the answer for the whole day. {t.mark()}</p>" + t.p(2))
def math(t):
    formula = "<math display='block'><mfrac><mi>h</mi><msup><mi>t</mi><mn>2</mn></msup></mfrac></math>"
    return article("The height of a wave", t.p(3) + formula + t.p(3))
def pictures(t):
    first = f"<figure>{t.picture()}<figcaption>From the north {t.mark()}</figcaption></figure>"
    lazy = f'<figure>{t.picture().replace("src=", "data-src=")}<figcaption>From the pier {t.mark()}</figcaption></figure>'
    wide = f"<figure><picture><source media='(max-width: 10px)' srcset='/articles/keep-9.svg'>{t.picture()}</picture></figure>"
    return article("The bay in three pictures", t.p(2) + first + t.p(2) + lazy + t.p(2) + wide + t.p(1))
def howto(t):
    steps = "".join(f"<li>Walk to the next post and write down where the water stands on it, in full metres. {t.mark()}</li>" for _ in range(8))
    return article("Measure a tide yourself", t.p(2) + f"<ol>{steps}</ol>" + t.p(2))
def quotes(t):
    return article("What the keepers say", t.p(2) + f"<blockquote><p>We never lock the door, the sea has its own key. {t.mark()}</p></blockquote>"
                   + t.p(2) + f"<blockquote><p>In winter you hear it before you see it. {t.mark()}</p></blockquote>" + t.p(2))
def notes(t):
    return article("Old maps of the shore", t.p(2) + f'<p>{ENGLISH * 2}<sup><a href="#note1">1</a></sup> {t.mark()}</p>' + t.p(2)
                   + f'<h2>Notes</h2><ol><li id="note1">The oldest one is from a made-up library. {t.mark()}</li></ol>')
def blog(t):
    # No article element and no main, as on many small sites.
    return whole("My first winter here", f"<div id=wrap><div class=post><h1>My first winter here</h1><div class=entry-content>{t.p(7)}</div></div></div>")
def breaks(t):
    # One block with line breaks instead of paragraphs.
    text = "<br><br>".join(f"{ENGLISH * 2}{t.mark()}" for _ in range(6))
    return whole("A letter from the pier", f"<div class=content><h1>A letter from the pier</h1><div>{text}</div></div>", around=False)
def recipe(t):
    head = '<script type="application/ld+json">{"@context":"https://schema.org","@type":"Recipe","name":"Soup of the harbour"}</script>'
    things = "".join(f"<li>{n} spoons of something from the garden {t.mark()}</li>" for n in range(1, 7))
    return article("Soup of the harbour", t.p(3) + f"<h2>What you need</h2><ul>{things}</ul>" + t.p(3), head=head)
def video(t):
    film = '<iframe src="https://www.youtube.com/embed/example" width="640" height="360"></iframe>'
    return article("Film of a storm", t.p(3) + film + t.p(3))
def parted(t):
    return article("The long way around, part one", t.p(6), head='<link rel="next" href="/articles/plain">')
def hostile(t):
    # Whoever writes the article may try to bring something that runs.
    bad = ('<p onclick="window.hit=1">A line with a trap in it, which has to lose the trap and keep its words. ' + t.mark() + '</p>'
           '<img src="x" onerror="window.hit=1"><a href="javascript:window.hit=1">A link that runs something</a>'
           '<svg width="200" height="90"><script>window.hit=1</script><text y="20">Drawing</text></svg>'
           '<form action="/account"><p>A sentence inside of a form that belongs to the text. ' + t.mark() + '</p><input name=a><button>Send [x]</button></form>')
    return article("A story with traps", t.p(3) + bad + t.p(3))


def shop(t):
    cards = "".join(f'<div class="card"><h3><a href="/page/{n}">Board {n}</a></h3><p>{ENGLISH}</p><b>${n}0</b><button>Add to cart</button></div>' for n in range(12))
    return whole("Boards for sale", f"<main>{cards}</main>")
def product(t):
    head = '<meta property="og:type" content="product">'
    return whole("Board 7", f"<main><h1>Board 7</h1><b>$70</b><button>Add to cart</button>{t.p(5)}</main>", head=head)
def overview(t):
    cards = "".join(f'<article><h2><a href="/page/{n}">Story {n}</a></h2><p>{ENGLISH * 2}</p></article>' for n in range(10))
    return whole("All stories", f"<main>{cards}</main>")
def links(t):
    rows = "".join(f'<li><a href="/page/{n}">{ENGLISH[:90]}</a> <span>{n} points</span></li>' for n in range(40))
    return whole("New links", f"<main><ol>{rows}</ol></main>")
def mail(t):
    body = f'<div role=grid>{"".join(f"<div role=row>Letter {n}</div>" for n in range(20))}</div><div class=message>{t.p(4)}</div>'
    return whole("Inbox", body + '<div role=textbox contenteditable>Answer</div>', around=False)
def app(t):
    return whole("Board", f"<div role=application><h1>Plan</h1>{t.p(5)}</div>", around=False)
def short(t):
    return whole("Notice", "<main><h1>Closed today</h1><p>We open again tomorrow at nine.</p></main>")


ARTICLES = {f.__name__: f for f in (plain, news, long, arabic, hebrew, japanese, chinese, german, russian, table, code, math, pictures,
                                    howto, quotes, notes, blog, breaks, recipe, video, parted, hostile)}
LANGUAGES = {"arabic": ARABIC, "hebrew": HEBREW, "japanese": JAPANESE, "chinese": CHINESE, "german": GERMAN, "russian": RUSSIAN}
OTHERS = {f.__name__: f for f in (shop, product, overview, links, mail, app, short)}


def answer(handler, name):
    """What stands at /articles/<name>. "names" lists them, with how many marks and pictures each one has."""
    kind, body = "text/html; charset=utf-8", None
    if name == "names":
        import json
        found = {}
        for one, make in ARTICLES.items():
            text = Text(LANGUAGES.get(one, ENGLISH))
            make(text)
            found[one] = [text.count, text.pictures]
        kind, body = "application/json", json.dumps({"articles": found, "others": list(OTHERS)})
    elif name.startswith("keep-"):
        kind = "image/svg+xml"
        body = ('<svg xmlns="http://www.w3.org/2000/svg" width="640" height="360"><rect width="640" height="360" fill="#7fb2d9"/>'
                f'<text x="20" y="60" font-size="40">{name}</text></svg>')
    elif name in ARTICLES or name in OTHERS:
        body = (ARTICLES.get(name) or OTHERS[name])(Text(LANGUAGES.get(name, ENGLISH)))
    if body is None:
        return handler.send_error(404)
    data = body.encode()
    handler.send_response(200)
    handler.send_header("Content-Type", kind)
    handler.send_header("Content-Length", str(len(data)))
    handler.end_headers()
    handler.wfile.write(data)
