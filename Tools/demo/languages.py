"""Pages in other languages, all made up, to try the translation of pages on."""

STYLE = "<style>body{font:17px/1.6 -apple-system;max-width:680px;margin:0 auto;padding:30px}pre,.lines{white-space:pre-wrap}</style>"
GERMAN = [
    'Der Fischer brachte seine <a href="/page/1">frischen Makrelen</a> noch vor dem <b>Sonnenaufgang</b> zum Hafen, weil der <a href="/page/2">Markt am Freitag</a> früher öffnet.',
    'Für den Teig braucht man <b>500 Gramm Mehl</b>, eine Prise Salz und <a href="/page/3">lauwarmes Wasser</a>.',
    'Im Winter fährt die Fähre nur zweimal am Tag, und bei starkem Wind bleibt sie im Hafen.',
    'Der alte Leuchtturm wurde 1912 aus Stein <a href="/page/4">neu gebaut</a>, nachdem ein Sturm den Turm aus Holz zerstört hatte.',
    'Wer auf der Insel übernachten möchte, sollte das Zimmer schon im Frühling bestellen.',
    'Mit dem Befehl <code>tide --today</code> zeigt das kleine Programm die Zeiten von heute.',
]
INDONESIAN = [
    'Nelayan itu membawa <a href="/page/1">ikan segar</a> ke pelabuhan sebelum <b>matahari terbit</b> karena pasar hari Jumat buka lebih awal.',
    'Dengan mendaftar Anda menyetujui <a href="/page/2">ketentuan layanan</a> dan <a href="/page/3">kebijakan privasi</a> kami.',
    'Pada musim hujan kapal hanya berangkat dua kali sehari, dan tetap di pelabuhan kalau angin kencang.',
]


def page(name):
    """None when there is no page of this name."""
    texts, title, language = {
        "german": (GERMAN, "Die Insel im Winter", "de"), "german-2": (GERMAN[2:], "Die Fähre", "de"),
        "indonesian": (INDONESIAN, "Pelabuhan", "id"),
    }.get(name, (None, "", ""))
    if not texts:
        return None
    body = "".join(f"<h2 id=h{i}>{'Abschnitt' if language == 'de' else 'Bagian'} {i}</h2><p id=p{i}>{texts[i % len(texts)]}</p>" for i in range(24))
    return f"""<!doctype html><html lang={language}><meta charset=utf-8><title>{title}</title>{STYLE}<h1>{title}</h1>
<p><input id=field value="Mein eigener Text"> <button id=more>Mehr lesen</button> <span translate=no id=name>Haus am Meer</span></p>
<div class=lines id=lines>Morgens kommt die Fähre.
Abends fährt sie wieder zurück.</div>
<p id=odd>Hier steht &lt;a1&gt;ein Zeichen&lt;/a1&gt; und &lt;img src=x onerror=alert(1)&gt; als gewöhnlicher Text im Satz.</p>
{body}<div id=end></div><script>
more.onclick = () => {{ const p = document.createElement('p'); p.id = 'late'; p.textContent = 'Dieser Absatz kam erst nach dem Klick dazu und stand vorher nicht da.'; more.parentNode.after(p) }}
</script>"""
