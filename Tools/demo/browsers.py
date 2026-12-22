"""Makes a folder with made-up browsers, to try importing without touching a real one.

    python3 Tools/demo/browsers.py /tmp/browsers
    .build/debug/Selancar --data /tmp/selancar --browsers /tmp/browsers --setup

Run it again with "more" at the end to add a bookmark and a visit, for "Keep up to date from Chrome".
"""
import json
import sqlite3
import struct
import sys
import time
from pathlib import Path

root = Path(sys.argv[1])
chrome = root / "Google/Chrome"
profile = chrome / "Profile 1"
now = time.time()


def chrome_time(seconds):
    return int((seconds + 11_644_473_600) * 1_000_000)


def mark(name, url):
    return {"type": "url", "guid": name, "name": name, "url": url, "date_added": str(chrome_time(now - 86_400))}


def folder(name, *children):
    return {"type": "folder", "name": name, "children": list(children)}


def bookmarks(extra):
    bar = [
        mark("Tide tables", "https://tides.example/"),
        mark("Wind forecast", "https://wind.example/today"),
        folder("Travel", mark("Reef map", "https://reef.example/map"), mark("Boats", "https://boats.example/")),
    ] + ([mark("New since last time", "https://new.example/")] if extra else [])
    (profile / "Bookmarks").write_text(json.dumps({"version": 1, "roots": {
        "bookmark_bar": folder("Bookmarks bar", *bar), "other": folder("Other", mark("Recipes", "https://recipes.example/"))}}))


def visits(pages):
    data = sqlite3.connect(profile / "History")
    data.execute("CREATE TABLE IF NOT EXISTS urls (id INTEGER PRIMARY KEY AUTOINCREMENT, url LONGVARCHAR UNIQUE, "
                 "title LONGVARCHAR, visit_count INTEGER, hidden INTEGER DEFAULT 0)")
    data.execute("CREATE TABLE IF NOT EXISTS visits (id INTEGER PRIMARY KEY AUTOINCREMENT, url INTEGER, visit_time INTEGER)")
    for url, title, when in pages:
        data.execute("INSERT OR IGNORE INTO urls (url, title) VALUES (?, ?)", (url, title))
        data.execute("INSERT INTO visits (url, visit_time) SELECT id, ? FROM urls WHERE url = ?", (chrome_time(when), url))
    data.commit()


def tabs():
    """The file Chrome keeps its open tabs in."""
    out = b"SNSS" + struct.pack("<i", 3)

    def fill(data):
        return data + b"\0" * (-len(data) % 4)

    def add(kind, body):
        return struct.pack("<HB", len(body) + 1, kind) + body

    for tab, (url, title, pinned) in enumerate([
            ("https://mail.example/", "Mail", True), ("https://tides.example/", "Tide tables", False),
            ("https://reef.example/map", "Reef map", False)], start=1):
        text = title.encode("utf-16-le")
        body = struct.pack("<iii", tab, 0, len(url)) + fill(url.encode()) + struct.pack("<i", len(title)) + fill(text) + b"\0" * 4
        out += add(0, struct.pack("<ii", 9, tab)) + add(2, struct.pack("<ii", tab, tab - 1))
        out += add(6, struct.pack("<i", len(body)) + body) + add(7, struct.pack("<ii", tab, 0))
        if pinned:
            out += add(12, struct.pack("<ii", tab, 1))
    (profile / "Sessions").mkdir(exist_ok=True)
    (profile / "Sessions/Session_13300000000000000").write_bytes(out)


if sys.argv[-1] == "more":
    bookmarks(True)
    visits([("https://new.example/", "New since last time", now)])
else:
    for part in [profile, chrome / "Default"]:
        part.mkdir(parents=True, exist_ok=True)
    (chrome / "Local State").write_text(json.dumps({"profile": {"last_used": "Profile 1", "info_cache": {
        "Default": {"name": "Home"}, "Profile 1": {"name": "Work"}}}}))
    bookmarks(False)
    visits([(f"https://{site}.example/page/{n}", f"{site.capitalize()} {n}", now - n * 5_000)
            for n in range(60) for site in ["tides", "reef", "wind"]])
    tabs()
print(root)
