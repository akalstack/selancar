"""Made-up pages for macros: they behave like real ones that show, move, rename, hide and copy a button."""

STYLE = "<style>body{font:15px sans-serif;margin:30px;min-height:1400px}button,a{margin:6px;padding:6px 12px}.box{border:1px solid #999;padding:14px;width:420px}</style>"
LOG = "<p id=log></p><script>const log=t=>{document.getElementById('log').append(t+' ')}</script>"

PAGES = {
    # A film with a pause for an ad. The button comes after a while, counts down, and goes away when it is pressed.
    "film": """<h1>A film</h1><div class=box id=player>The film</div><script>
let n=0;function ad(){n++;const b=document.createElement('button');b.id='skip';b.textContent='Lewati';b.setAttribute('aria-label','Lewati');
b.onclick=e=>{log((e.isTrusted?'skip':'script')+n);b.remove()};document.getElementById('player').append(b)}
setTimeout(ad,900);window.ad=ad</script>""",
    # Never goes away, whatever is pressed.
    "stubborn": """<div class=box><button onclick="log('press')">Skip</button></div>""",
    # A new one as soon as the last is gone.
    "endless": """<div class=box id=place></div><script>
function more(){const b=document.createElement('button');b.textContent='No thanks';b.onclick=()=>{log('no');b.remove();setTimeout(more,50)};document.getElementById('place').append(b)}more()</script>""",
    # A button that says Skip and is about money.
    "dressed": """<div class=box><button aria-label="Skip" onclick="log('bought')">Buy now for $9</button></div>""",
    # An advertisement of another site that looks like the player.
    "framed": """<div class=box>The film</div><script>const f=document.createElement('iframe');f.src='http://localhost:'+location.port+'/macros/inside';
f.width=400;f.height=120;document.body.append(f);addEventListener('message',e=>log(e.data))</script>""",
    "inside": """<button onclick="parent.postMessage('ad','*')">Skip</button>""",
    "covered": """<div class=box style="position:relative"><button onclick="log('below')">Skip</button>
<a href="#x" onclick="log('above')" style="position:absolute;inset:0;margin:0;opacity:.01">Win</a></div>""",
    # The words change between finding and pressing.
    "turning": """<div class=box><button id=b onclick="log(this.textContent)">Next</button></div><script>
document.getElementById('b').addEventListener('pointerover',e=>{e.target.textContent='Delete all'})</script>""",
    "form": """<form class=box action="/macros/sent" method=get onsubmit="event.preventDefault();log('sent:'+who.value+':'+day.value)">
<h3>Report</h3><label>Email <input id=who type=email autocomplete=email></label><br>
<label>Day <input id=day></label><br><label>Kind <select id=kind onchange="log('kind:'+value)"><option>Short</option><option>Long</option></select></label>
<br><label>Password <input id=pw type=password></label><br><button type=button onclick="log('made:'+day.value)">Make report</button>
<button>Send</button></form>""",
    # The same work on a page that was built anew: other places, other tags, another name for one button.
    "changed": """<nav><a href="#">Home</a><a href="#">Help</a></nav><section class=box><h3>Report</h3>
<span role=button tabindex=0 onclick="log('made:'+day.value)" style="cursor:pointer">Make report</span><p><input id=day aria-label=Day placeholder=Day></p>
</section>""",
    # Three steps for a person. Another day, its button has another name.
    "report": """<section class=box><h3>Sales</h3><label>Day <input id=day></label><button id=make>Make report</button><p id=out></p>
<button onclick="log('sent')">Send</button></section><script>if(localStorage.renamed)make.textContent='Create it';
make.onclick=()=>{log('made:'+day.value);out.innerHTML='<button>Open list</button> <b id=sum>1,240 sold</b>';out.firstChild.onclick=()=>log('opened')}</script>""",
    "renamed": """<section class=box><h3>Report</h3><button onclick="log('opened')">Open it</button></section>""",
    "two": """<section class=box><h3>Alpha</h3><button onclick="log('alpha')">Open</button></section>
<section class=box><h3>Beta</h3><button onclick="log('beta')">Open</button></section>""",
    "list": """<section class=box><h3>Rate</h3><b id=rate>16.250</b></section><a href="/macros/form">Report page</a>""",
    "away": """<div class=box><button onclick="location.href='http://localhost:'+location.port+'/macros/list'">Go on</button></div>""",
    "quiet": """<div class=box id=t>0</div><script>let i=0;setInterval(()=>{t.textContent=++i;t.className='a'+i%7},16);
document.body.insertAdjacentHTML('beforeend','<p>Words <a href="#">link</a> <button>One</button></p>'.repeat(400))</script>""",
}


def page(name):
    if name not in PAGES:
        return None
    return f"<!doctype html><meta charset=utf-8><title>{name}</title>{STYLE}{LOG}{PAGES[name]}"
