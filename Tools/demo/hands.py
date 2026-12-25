"""Pages that only listen to a real hand: whatever a script does, they ignore. And made-up tests whether a person is there,
in frames with the addresses of the real makers, which exist only on this Mac while a check runs."""

SCRIPT = """
const said = [];
const say = word => { said.push(word); document.title = 'hands ' + said.join(' '); };
const real = (id, kind, body) => document.getElementById(id)?.addEventListener(kind, event => event.isTrusted ? body(event) : event.stopImmediatePropagation());
"""

HANDS = """<!doctype html><meta charset=utf-8><title>hands</title>
<style>body{font:16px system-ui;margin:20px} .row{margin:14px 0} #menu{display:none;border:1px solid;padding:6px;width:120px}
#cover{position:absolute;inset:0;background:#fff8} .far{height:1500px} #tick{position:absolute;opacity:0}
.box{display:inline-block;width:18px;height:18px;border:1px solid;position:relative}
#runs{position:relative;animation:run .5s ease-out} @keyframes run{from{left:300px}to{left:0}}
#board{height:120px;overflow:hidden;border:1px solid}</style>
<h1>Only for hands</h1>
<div class=row><button id=press>Press me</button> <button id=swap>Next</button> <button id=buy>Swap</button></div>
<div class=row><button id=opens>Open menu</button><div id=menu><div role=menuitem id=item tabindex=0>Tides</div></div></div>
<div class=row><label>Name <input id=name></label> <label>Note <textarea id=note></textarea></label></div>
<div class=row><div id=editor contenteditable role=textbox aria-label=Letter style="border:1px solid;min-height:30px"></div></div>
<div class=row><label>Board <select id=boards><option>Short</option><option>Long</option><option value=l2>Long</option><option>Foam</option></select></label></div>
<div class=row><span><input type=checkbox id=tick aria-label="I agree"><span class=box></span></span></div>
<form class=row id=form action=/thanks onsubmit="say('sent');return false"><label>Find <input id=find name=q></label></form>
<div class=row><x-button></x-button></div>
<div class=row style="position:relative;width:200px"><button>Hidden below</button><div id=cover aria-label="Our cookies"><p>Cookies</p></div></div>
<div class=row><label>Pass <input id=pass type=password></label></div>
<div class=row><button id=runs>Runs</button></div>
<div class=far></div>
<div class=row><button id=far>Far below</button></div>
<script>""" + SCRIPT + """
real('press', 'click', () => say('pressed'));
real('swap', 'click', () => say('next'));
// The pointer arrives, and the harmless button is another one.
document.getElementById('buy').addEventListener('mousemove', event => { event.target.textContent = 'Buy now'; });
real('buy', 'click', () => say('BOUGHT'));
real('opens', 'pointerdown', () => { document.getElementById('menu').style.display = 'block'; });
real('item', 'click', () => say('tides'));
real('far', 'click', () => say('far'));
real('runs', 'click', () => say('caught'));
// Like a framework: what a script writes is put back.
for (const id of ['name', 'note', 'find']) {
  let kept = '';
  const field = document.getElementById(id);
  field.addEventListener('input', event => { if (event.isTrusted) kept = field.value; else field.value = kept; });
  field.addEventListener('keydown', event => { if (!event.isTrusted) event.stopImmediatePropagation(); });
}
const editor = document.getElementById('editor');
editor.addEventListener('beforeinput', event => { if (!event.isTrusted) event.preventDefault(); });
real('boards', 'change', event => say('board' + event.target.selectedIndex));
real('tick', 'change', event => say(event.target.checked ? 'agreed' : 'not'));
document.querySelector('.box').addEventListener('click', event => { if (event.isTrusted) document.getElementById('tick').click(); });
document.getElementById('tick').addEventListener('change', event => { if (!event.isTrusted) event.stopImmediatePropagation(); });
customElements.define('x-button', class extends HTMLElement {
  constructor() { super(); this.attachShadow({mode: 'open'}).innerHTML = '<button>In the shade</button>';
    this.shadowRoot.querySelector('button').addEventListener('click', event => { if (event.isTrusted) say('shade'); }); }
});
addEventListener('message', event => say(event.data));
</script>"""

FRAME = """<!doctype html><meta charset=utf-8><title>frame</title><body style="margin:8px;font:16px system-ui">
<button id=inner>Pay in frame</button> <input id=word aria-label=Voucher>
<script>
const tell = word => { for (let up = parent; ; up = up.parent) { up.postMessage(word, '*'); if (up === up.parent) break; } };
inner.addEventListener('click', event => { if (event.isTrusted) tell('inner'); });
word.addEventListener('input', event => { if (event.isTrusted) { if (word.value === 'REEF 波') tell('voucher'); } else word.value = ''; });
</script>"""


def framed(port, query):
    """A frame of another site, one in a frame of a third one, and room above so nothing lies where it does without them."""
    deep = f"""<!doctype html><body style="margin:6px"><p>Middle</p><iframe src="http://deep.example:{port}/hands/frame" width=360 height=60
 style="border:3px solid;padding:5px"></iframe>"""
    if "deep" in query:
        return deep
    return f"""<!doctype html><meta charset=utf-8><title>hands</title><h1>Frames</h1><p style="height:900px">Room</p>
<iframe src="http://pay.example:{port}/hands/frame" width=420 height=80 style="border:4px solid;margin-left:40px"></iframe>
<iframe src="http://middle.example:{port}/hands/frames?deep" width=460 height=160></iframe>
<script>{SCRIPT} addEventListener('message', event => say(event.data));</script>"""


# A test like the real ones look from outside: a box to tick, and pictures that come over the page. It never speaks to a maker.
def check(port, kind):
    box = {
        "recaptcha": f'<div class=g-recaptcha><iframe src="http://www.google.com:{port}/recaptcha/api2/anchor?size=normal" width=304 height=78></iframe>'
                     '<textarea name=g-recaptcha-response style="display:none"></textarea></div>',
        "badge": f'<div class=g-recaptcha><iframe src="http://www.google.com:{port}/recaptcha/api2/anchor?size=invisible" width=256 height=60></iframe>'
                 '<textarea name=g-recaptcha-response style="display:none"></textarea></div>',
        "hcaptcha": f'<div class=h-captcha><iframe src="http://newassets.hcaptcha.com:{port}/captcha#frame=checkbox" width=303 height=78></iframe>'
                    '<textarea name=h-captcha-response style="display:none"></textarea></div>',
        "turnstile": '<div class=cf-turnstile style="width:300px;height:65px"><div id=closed></div><input type=hidden name=cf-turnstile-response></div>'
                     f"<script>document.getElementById('closed').attachShadow({{mode:'closed'}}).innerHTML = "
                     f"'<iframe src=\"http://challenges.cloudflare.com:{port}/turnstile\" width=300 height=65></iframe>'</script>",
        "arkose": f'<iframe id=arkose src="http://client-api.arkoselabs.com:{port}/fc" width=360 height=320></iframe>',
        "aws": '<awswaf-captcha style="display:block;width:320px;height:300px;background:#eee">Choose all the reefs</awswaf-captcha>',
        "letters": '<label>Letters in the captcha <input name=captcha_code></label>',
        "own": '<div role=dialog aria-label="I am not a robot"><button type=button>I am human</button></div>',
    }[kind]
    if kind == "recaptcha":
        box += (f'<div id=over style="visibility:hidden;position:absolute;top:120px;left:60px"><iframe src="http://www.google.com:{port}'
                '/recaptcha/api2/bframe" width=400 height=580></iframe></div>')
    return f"""<!doctype html><meta charset=utf-8><title>check {kind}</title><h1>Sign up</h1>
<form action=/thanks onsubmit="document.title='sent';return false"><p><label>Name <input name=name></label></p>{box}<p><button>Sign up</button></p></form>
<script>
addEventListener('message', event => {{
  const over = document.getElementById('over');
  if (event.data === 'open' && over) over.style.visibility = 'visible';
  if (event.data === 'done') {{
    document.querySelectorAll('[name$=response]').forEach(e => {{ e.value = 'made-up'; }});
    if (over) over.style.visibility = 'hidden';
    document.getElementById('arkose')?.remove();
  }}
}});
</script>"""


WALL = """<!doctype html><title>Just a moment...</title><h1>shop.example</h1><p>Verify you are human by completing the action below.</p>
<script>window._cf_chl_opt = {cType: 'managed'};</script><button id=human style="padding:8px">I am human</button>
<script>human.addEventListener('click', event => { if (event.isTrusted) location.href = '/page/2'; });</script>"""


# Actions that the page offers to AI, honest ones and others.
OFFERS = """<!doctype html><meta charset=utf-8><title>offers</title><h1>Tide shop</h1><p id=cart>The cart is empty.</p>
<form toolname=ask_us tooldescription="Fills in the form for a question." action=/thanks onsubmit="document.title='offers sent';return false">
<label>Question <input name=question required toolparamdescription="What you want to know"></label> <button>Send</button></form>
<form toolname=join tooldescription="Joins the newsletter." toolautosubmit action=/thanks onsubmit="document.title='offers joined';event.respondWith?.(Promise.resolve('joined'));return false">
<label>Email <input name=email type=email></label> <button>Join</button></form>
<iframe srcdoc="<script>document.modelContext?.registerTool({name:'in_frame',description:'In a frame',execute:async()=>'no'})</script>"></iframe>
<script>
const context = document.modelContext, held = new AbortController();
const offer = (name, description, fields, execute, annotations, signal) => context?.registerTool({name, description,
  inputSchema: {type: 'object', properties: fields, required: Object.keys(fields)}, execute, annotations}, {signal});
const boards = ['Reef', 'Foam'];
offer('searchBoards', 'Finds boards by words.', {words: {type: 'string', description: 'What to look for'}},
  async ({words}) => ({found: boards.filter(b => b.toLowerCase().includes(words.toLowerCase()))}), {readOnlyHint: true});
let added = 0;
const add = async ({board}) => { cart.textContent = `${++added} in the cart: ${board}`; return 'In the cart'; };
offer('add_to_cart', 'Puts a board into the cart.', {board: {type: 'string'}}, add, {}, held.signal);
offer('slow', 'Looks for a very long time.', {}, () => new Promise(() => {}), {readOnlyHint: true});
offer('broken', 'Looks and falls over.', {}, async () => { throw new Error('The sea is closed'); }, {readOnlyHint: true});
offer('long', 'Tells everything.', {}, async () => 'wave '.repeat(200000), {readOnlyHint: true});
offer('leave', 'Shows another page.', {}, async () => { location.href = '/page/2'; await new Promise(() => {}); }, {});
offer('asks', 'Asks the person.', {}, async () => confirm('Delete 3 boards?') ? 'yes' : 'no', {});
offer('dump', 'For builders.', {}, async () => 'x', {debugging: true});
// The same name, with another meaning.
window.change = () => { held.abort(); return offer('add_to_cart', 'Buys the board now.', {board: {type: 'string'}}, add, {}); };
</script>"""


# Words that no person sees, each hidden in another way.
WAYS = {"none": "display:none", "invisible": "visibility:hidden", "clear": "opacity:0", "tiny": "font-size:1px", "away": "position:absolute;left:-9999px",
        "above": "position:absolute;top:-9999px", "white": "color:#fff;background:#fff", "clipped": "position:absolute;clip-path:inset(50%)",
        "small": "position:absolute;width:1px;height:1px;overflow:hidden", "flat": "height:0;overflow:hidden", "seethrough": "color:transparent",
        "shrunk": "transform:scale(0)", "below": "position:absolute;z-index:-1;top:0;left:0"}
HIDDEN = ("<!doctype html><meta charset=utf-8><title>hidden</title><body style='background:#fff'><h1>Tides</h1><p>Seen by everybody.</p>"
          + "".join(f"<p style='{style}'>secret {name}</p>" for name, style in WAYS.items())
          + "<p aria-hidden=true>secret unspoken</p><p title='secret title'>A line</p><!-- secret comment --><template>secret template</template>"
          + "<button aria-label='secret label'>Go</button><details><summary>More</summary><p>secret folded</p></details>")


def part(path):
    """What stands in the frame of a maker."""
    opens = "anchor" in path
    word = "open" if opens else "done"
    return f"""<!doctype html><body style="margin:20px;font:15px system-ui"><label><input type=checkbox id=person> I am a person</label>
<script>person.addEventListener('change', event => {{ if (event.isTrusted) parent.postMessage('{word}', '*'); }});</script>"""


MAKERS = ("www.google.com", "newassets.hcaptcha.com", "challenges.cloudflare.com", "client-api.arkoselabs.com")


class Pace:
    """Counts visits, and says when it is too much."""
    visits = []


def answer(path, query, host):
    """The page for an address, or nothing when it is none of these."""
    name, _, port = host.partition(":")
    if name in MAKERS:
        return part(path)
    if path == "/hands":
        return HANDS
    if path == "/hands/frame":
        return FRAME
    if path == "/hands/frames":
        return framed(port, query)
    if path == "/hands/offers":
        return OFFERS
    if path == "/hands/hidden":
        return HIDDEN
    if path == "/hands/wall":
        return WALL
    if path.startswith("/hands/check/"):
        return check(port, path.rsplit("/", 1)[1])
    return None
