"""A made-up trip to the waves, for the pictures of the website: tides, a surf school and an article, each a site of its own.
scripts/site-pictures.sh gives them their names. Nothing here exists, and nothing is sent."""

# The arrow of a list. Chromium's own stands against the edge as soon as a page gives the list a look of its own.
# It fills its picture from side to side, so it is as far from the edge as the words are on the other side.
ARROW = ("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='12' height='8'%3E%3Cstyle%3Epath{fill:none;stroke:%235d6b80;"
         "stroke-width:1.5;stroke-linecap:round;stroke-linejoin:round}@media(prefers-color-scheme:dark){path{stroke:%2397a5bb}}%3C/style%3E"
         "%3Cpath d='M.75 1.25 6 6.5l5.25-5.25'/%3E%3C/svg%3E")
HEAD = """<!doctype html><html lang=en><meta charset=utf-8><meta name=viewport content="width=device-width"><title>%s</title>
<link rel=icon href="data:image/svg+xml,%s"><style>
:root{color-scheme:light dark;--ink:light-dark(#142033,#e9eff8);--soft:light-dark(#5d6b80,#97a5bb);--line:light-dark(#dfe5ee,#26303f);
--tint:%s;--wash:light-dark(#f2f6fb,#141b26)}
*{box-sizing:border-box}body{margin:0;background:light-dark(#fff,#0d121a);color:var(--ink);font:16px/1.6 -apple-system,system-ui}
main{max-width:760px;margin:auto;padding:44px 40px 80px}h1{font-size:38px;line-height:1.12;letter-spacing:-.025em;margin:0 0 10px}
h2{font-size:20px;letter-spacing:-.01em;margin:36px 0 10px}p{margin:0 0 14px}.soft{color:var(--soft)}a{color:var(--tint)}
button,.button{font:600 16px system-ui;padding:11px 20px;border:0;border-radius:10px;background:var(--tint);color:light-dark(#fff,#0b1119);text-decoration:none;display:inline-block}
input,select{font:16px system-ui;width:100%%;padding:10px 12px;border:1px solid var(--line);border-radius:10px;background:var(--wash);color:inherit}
select{appearance:none;padding-right:36px;background:var(--wash) url("ARROW") no-repeat right 12px center}
input:focus-visible,select:focus-visible,button:focus-visible,.button:focus-visible{outline:2px solid var(--tint);outline-offset:2px}
label{display:block;font-weight:600;margin:0 0 6px}
ul.rows{list-style:none;padding:0;margin:18px 0}ul.rows li{display:flex;gap:20px;align-items:center;padding:16px 0;border-top:1px solid var(--line)}
ul.rows div{flex:1}ul.rows b{display:block}td,th{text-align:left;padding:10px 0;border-top:1px solid var(--line)}th{color:var(--soft);font-weight:500}table{width:100%%;border-collapse:collapse}
</style>""".replace("ARROW", ARROW.replace("%", "%%"))


def icon(color, shape):
    return ("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'><rect width='32' height='32' rx='8' fill='%s'/>"
            "<path d='%s' fill='none' stroke='white' stroke-width='3' stroke-linecap='round'/></svg>" % (color, shape)
            ).replace("#", "%23").replace("<", "%3C").replace(">", "%3E")


TIDES = HEAD % ("Tides at Uluwatu", icon("#1c6fa8", "M5 19q5.5-8 11 0t11 0"), "light-dark(#1c6fa8,#7cc0f0)") + """<main>
<h1>Tides at Uluwatu</h1><p class=soft>Saturday, on the west coast of the Bukit</p>
<svg viewBox="0 0 680 230" style="width:100%;margin:22px 0 8px" role=img aria-label="The tide through the day">
<path d="M0 150C60 210 120 210 180 140S290 30 350 40 470 190 530 185 640 110 680 80V230H0Z" fill="var(--tint)" opacity=".16"/>
<path d="M0 150C60 210 120 210 180 140S290 30 350 40 470 190 530 185 640 110 680 80" fill="none" stroke="var(--tint)" stroke-width="3"/>
<g fill="var(--soft)" font-size="13" style="font-family:system-ui"><text x="0" y="226">00:00</text><text x="160" y="226">06:00</text><text x="325" y="226">12:00</text><text x="495" y="226">18:00</text></g>
<circle cx="225" cy="94" r="7" fill="var(--tint)"/><text x="238" y="82" font-size="15" font-weight="600" fill="var(--ink)" style="font-family:system-ui">8:00, rising</text></svg>
<table><tr><th>Hour<th>Tide<th>Wind<th>Waves</tr><tr><td>6:00<td>0.6 m, low<td>4 knots<td>0.7 m</tr><tr><td><b>8:00</b><td><b>1.2 m, rising</b><td><b>5 knots</b><td><b>0.9 m</b></tr>
<tr><td>12:00<td>2.1 m, high<td>12 knots<td>1.1 m</tr><tr><td>18:00<td>0.5 m, low<td>16 knots<td>1.3 m</tr></table>
<h2>Good to know</h2><p>The wind stays light until ten. After that it turns to the shore, and the waves lose their shape.</p></main>"""

WAVE = """<svg viewBox="0 0 1200 250" preserveAspectRatio="xMidYMid slice" style="display:block;width:100%;height:210px;background:light-dark(#fbe3cf,#2c2438)" aria-hidden=true>
<circle cx="840" cy="120" r="52" fill="light-dark(#f6a06a,#e98a5c)"/><path d="M0 150q100-40 200 0t200 0 200 0 200 0 200 0 200 0v100H0Z" fill="light-dark(#8fc6c4,#28575f)"/>
<path d="M0 180q120-40 240 0t240 0 240 0 240 0 240 0v90H0Z" fill="light-dark(#3f9a9c,#1d434c)"/><path d="M0 214q100-26 200 0t200 0 200 0 200 0 200 0 200 0v50H0Z" fill="light-dark(#17686e,#122e36)"/></svg>"""
SCHOOL_HEAD = ("Ombak Surf School", icon("#17686e", "M6 21c3-11 16-13 18-4c-4-4-9-1-8 4"), "light-dark(#17686e,#74c9c8)")
SCHOOL = HEAD % SCHOOL_HEAD + WAVE + """<main><h1>Learn to surf where the waves are kind</h1>
<p class=soft>Small groups on Padang Padang beach, every morning.</p><ul class=rows>
<li><div><b>First waves</b><span class=soft>2 hours, board and shirt included</span></div><span>Rp 350.000</span><a class=button href="/first-waves" aria-label="Choose First waves">Choose</a>
<li><div><b>Find your line</b><span class=soft>For people who stand up already</span></div><span>Rp 420.000</span><a class=button href="/line" aria-label="Choose Find your line">Choose</a>
<li><div><b>A morning alone</b><span class=soft>One teacher, only you</span></div><span>Rp 800.000</span><a class=button href="/alone" aria-label="Choose A morning alone">Choose</a></ul></main>"""
BOOK = HEAD % (("First waves",) + SCHOOL_HEAD[1:]) + """<main><h1>First waves</h1><p class=soft>2 hours on Padang Padang beach. You pay at the beach.</p>
<form action="/thanks" style="margin-top:28px;display:grid;grid-template-columns:1fr 1fr;gap:18px 20px">
<div><label for=name>Name</label><input id=name name=name autocomplete=off></div>
<div><label for=people>People</label><select id=people name=people><option>1 person<option>2 people<option>3 people</select></div>
<div><label for=day>Day</label><select id=day name=day><option>Friday<option>Saturday<option>Sunday</select></div>
<div><label for=time>Time</label><select id=time name=time><option>6:00<option>8:00<option>10:00</select></div>
<div style="grid-column:1/-1"><b>Total: Rp 700.000</b></div>
<div style="grid-column:1/-1"><button>Send booking</button></div></form>
<h2>What is included</h2><p>A teacher for four people at most, a soft board, a shirt against the sun, and water.</p>
<h2>If the sea says no</h2><p>We call you the evening before and find another day.</p></main>"""
THANKS = HEAD % (("See you on Saturday",) + SCHOOL_HEAD[1:]) + WAVE + """<main><h1>See you on Saturday</h1>
<p>First waves, 2 people, 8:00. Meet us at the steps to the beach, ten minutes before.</p><p class=soft>You pay Rp 700.000 at the beach.</p></main>"""

SPOTS = [("Padang Padang", "A small bay with a soft left at half tide. In the morning it is quiet."),
         ("Dreamland", "Sand under the whole wave, so a fall does not hurt. Best with a rising tide."),
         ("Balangan", "Long and even, and a little further out. Go when your turns work.")]
GUIDE = HEAD % ("Three calm beaches to begin", icon("#b4532c", "M8 25V9l15 6-15 6"), "light-dark(#b4532c,#f0a07c)") + """<main>
<p class=soft>Coast Letters</p><h1>Three calm beaches to begin</h1><p class=soft>The Bukit is known for its hard waves. It also has places where nobody minds that you fall.</p>""" + "".join(
    f"<h2>{name}</h2><p>{text}</p>" for name, text in SPOTS) + "<h2>What to bring</h2><p>Water, a hat and zinc for the nose. The school brings the boards.</p></main>"

SITES = {
    "tides.example": {"/": TIDES},
    "surfschool.example": {"/": SCHOOL, "/first-waves": BOOK, "/thanks": THANKS},
    "coastletters.example": {"/": GUIDE},
}


def answer(host, path):
    return SITES.get(host.partition(":")[0], {}).get(path)
