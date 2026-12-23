"""Makes a folder with made-up browsers, to try importing without touching a real one.

    python3 Tools/demo/browsers.py /tmp/browsers
    .build/debug/Selancar --data /tmp/selancar --browsers /tmp/browsers --setup

It holds Chrome, Safari, Firefox, Arc and Dia, in a copy of the folder "Library". Safari can be read there, as if Full Disk
Access was given. With "locked" at the end it cannot, and "Safari Export.zip" is what Safari saves for others.

Run it again with "more" at the end to add a bookmark and a visit, for "Keep up to date from Chrome", and to change one
password and add another, for "Import Again". The passwords are made up, locked with the key "made-up", and some are in the
file Chrome uses for a Google account.
"""
import hashlib
import json
import plistlib
import sqlite3
import struct
import subprocess
import sys
import time
import zipfile
from pathlib import Path

root = Path(sys.argv[1])
support = root / "Application Support"
chrome = support / "Google/Chrome"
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


def visits(pages, profile=profile):
    data = sqlite3.connect(profile / "History")
    data.execute("CREATE TABLE IF NOT EXISTS urls (id INTEGER PRIMARY KEY AUTOINCREMENT, url LONGVARCHAR UNIQUE, "
                 "title LONGVARCHAR, visit_count INTEGER, hidden INTEGER DEFAULT 0)")
    data.execute("CREATE TABLE IF NOT EXISTS visits (id INTEGER PRIMARY KEY AUTOINCREMENT, url INTEGER, visit_time INTEGER)")
    for url, title, when in pages:
        data.execute("INSERT OR IGNORE INTO urls (url, title) VALUES (?, ?)", (url, title))
        data.execute("INSERT INTO visits (url, visit_time) SELECT id, ? FROM urls WHERE url = ?", (chrome_time(when), url))
    data.commit()


def passwords(file, logins):
    """Locked as Chrome does it. `openssl` comes with macOS."""
    key = hashlib.pbkdf2_hmac("sha1", b"made-up", b"saltysalt", 1003, 16).hex()
    data = sqlite3.connect(profile / file)
    data.executescript("""
        CREATE TABLE IF NOT EXISTS logins (id INTEGER PRIMARY KEY, origin_url TEXT, username_value TEXT, password_value BLOB,
            blacklisted_by_user INTEGER, date_created INTEGER, date_password_modified INTEGER, UNIQUE (origin_url, username_value));
        CREATE TABLE IF NOT EXISTS password_notes (id INTEGER PRIMARY KEY, parent_id INTEGER, value BLOB);""")
    for site, name, password in logins:
        locked = b"v10" + subprocess.run(["/usr/bin/openssl", "enc", "-aes-128-cbc", "-K", key, "-iv", "20" * 16],
                                         input=password.encode(), stdout=subprocess.PIPE, check=True).stdout
        data.execute("INSERT OR REPLACE INTO logins VALUES (NULL,?,?,?,0,?,?)",
                     (f"https://{site}.example/", name, locked, chrome_time(now), chrome_time(now)))
    data.commit()


def tabs(profile=profile):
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


PLACES = ["Tide pools", "Kelp forest", "Lighthouse", "Harbour cams", "Dune walks", "Sea charts"]


def address(name):
    return f"https://{name.lower().replace(' ', '-')}.example/"


def person(folder, name):
    """The list of people of a browser like Chrome."""
    (folder / "Default").mkdir(parents=True, exist_ok=True)
    (folder / "Local State").write_text(json.dumps({"profile": {"last_used": "Default", "info_cache": {"Default": {"name": name}}}}))


def arc():
    person(support / "Arc/User Data", "Personal")
    visits([(address(name), name, now - n * 3_000) for n, name in enumerate(PLACES)], support / "Arc/User Data/Default")
    items = []

    def item(id, title=None, children=(), url=None, folder=False):
        data = {"tab": {"savedURL": url, "savedTitle": title}} if url else {"list": {}} if folder else {"itemContainer": {}}
        items.extend([id, {"id": id, "title": None if url else title, "childrenIds": list(children), "data": data}])
        return id

    def pages(names):
        return [item(f"tab {name}", name, url=address(name)) for name in names]

    item("top", children=pages(["Mail", "Calendar"]))
    item("pins", children=pages(["Sea charts", "Tide pools"]) + [item("plans", "Plans", pages(["Boat list", "Ferry times"]), folder=True)])
    item("today", children=pages(["Harbour cams"]))
    item("pins2", children=pages(["Kelp forest", "Dune walks"]))
    item("today2", children=pages(["Lighthouse"]))
    spaces = []
    for id, title, pins, today in [("s1", "Work", "pins", "today"), ("s2", "Weekend", "pins2", "today2")]:
        spaces += [id, {"id": id, "title": title, "profile": {"default": True}, "containerIDs": ["pinned", pins, "unpinned", today]}]
    (support / "Arc/StorableSidebar.json").write_text(json.dumps({"version": 1, "sidebar": {"containers": [
        {"global": {}}, {"topAppsContainerIDs": [{"default": True}, "top"], "items": items, "spaces": spaces}]}}))


def firefox():
    place = support / "Firefox/Profiles/made.default-release"
    (place / "sessionstore-backups").mkdir(parents=True, exist_ok=True)
    (support / "Firefox/profiles.ini").write_text(
        "[Install1]\nDefault=Profiles/made.default-release\n\n[Profile0]\nName=default-release\nIsRelative=1\n"
        "Path=Profiles/made.default-release\n")
    data = sqlite3.connect(place / "places.sqlite")
    data.executescript("""
        CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url TEXT, title TEXT, hidden INTEGER DEFAULT 0);
        CREATE TABLE moz_historyvisits (id INTEGER PRIMARY KEY, place_id INTEGER, visit_date INTEGER, visit_type INTEGER);
        CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER, parent INTEGER, position INTEGER,
            title TEXT, dateAdded INTEGER, guid TEXT);
        INSERT INTO moz_bookmarks VALUES (1,2,NULL,0,0,'',0,'root________'),(2,2,NULL,1,0,'menu',0,'menu________'),
            (3,2,NULL,1,1,'toolbar',0,'toolbar_____');""")
    for n, name in enumerate(PLACES, start=1):
        data.execute("INSERT INTO moz_places VALUES (?,?,?,0)", (n, address(name), name))
        data.execute("INSERT INTO moz_historyvisits (place_id, visit_date, visit_type) VALUES (?,?,1)", (n, int((now - n * 900) * 1e6)))
        data.execute("INSERT INTO moz_bookmarks (type, fk, parent, position, title, dateAdded, guid) VALUES (1,?,?,?,?,?,?)",
                     (n, 2 + n % 2, n, name, int(now * 1e6), f"mark{n}"))
    data.commit()
    session = json.dumps({"selectedWindow": 1, "windows": [{"selected": 1, "groups": [{"id": "g", "name": "Coast", "color": "cyan"}], "tabs": [
        {"entries": [{"url": address(name), "title": name}], "index": 1, "pinned": n == 0, **({"groupId": "g"} if n > 2 else {})}
        for n, name in enumerate(PLACES)]}]}).encode()
    size, rest = len(session), len(session) - 15
    (place / "sessionstore-backups/recovery.jsonlz4").write_bytes(
        b"mozLz40\0" + struct.pack("<I", size) + b"\xf0" + b"\xff" * (rest // 255) + bytes([rest % 255]) + session)


def safari():
    if sys.argv[-1] != "locked":
        def leaf(name):
            return {"WebBookmarkType": "WebBookmarkTypeLeaf", "URLString": address(name), "URIDictionary": {"title": name}}
        (root / "Safari").mkdir(exist_ok=True)
        (root / "Safari/Bookmarks.plist").write_bytes(plistlib.dumps({"Children": [
            {"Title": "BookmarksBar", "Children": [leaf(name) for name in PLACES[:3]]},
            {"Title": "com.apple.ReadingList", "Children": [leaf(name) for name in PLACES[3:]]}]}, fmt=plistlib.FMT_BINARY))
    else:
        (root / "Safari").mkdir(exist_ok=True)
    with zipfile.ZipFile(root / "Safari Export.zip", "w", zipfile.ZIP_DEFLATED) as file:
        marks = "".join(f'<DT><A HREF="{address(name)}">{name}</A>\n' for name in PLACES)
        file.writestr("Bookmarks.html", f"<!DOCTYPE NETSCAPE-Bookmark-file-1>\n<DL><p>\n<DT><H3>Favorites</H3><DL><p>{marks}</DL><p></DL>")
        file.writestr("History.json", json.dumps({"metadata": {"browser_name": "Safari", "data_type": "history"}, "history": [
            {"url": address(name) + str(n), "title": name, "time_usec": int((now - n * 700) * 1e6), "visits_count": 2}
            for n, name in enumerate(PLACES * 8)]}))
        file.writestr("Passwords.csv", "Title,URL,Username,Password\nMade up,https://made-up.example,me,not-real\n")


if sys.argv[-1] == "more":
    bookmarks(True)
    visits([("https://new.example/", "New since last time", now)])
    passwords("Login Data For Account", [("reef", "ann", "changed-reef"), ("new", "ann", "made-up-new")])
else:
    for part in [profile, chrome / "Default"]:
        part.mkdir(parents=True, exist_ok=True)
    (chrome / "Local State").write_text(json.dumps({"profile": {"last_used": "Profile 1", "info_cache": {
        "Default": {"name": "Home"}, "Profile 1": {"name": "Work"}}}}))
    bookmarks(False)
    visits([(f"https://{site}.example/page/{n}", f"{site.capitalize()} {n}", now - n * 5_000)
            for n in range(60) for site in ["tides", "reef", "wind"]])
    tabs()
    passwords("Login Data", [("tides", "ann", "made-up-tides"), ("wind", "ann", "made-up-wind")])
    passwords("Login Data For Account", [("reef", "ann", "made-up-reef")])
    arc()
    firefox()
    safari()
    person(support / "Dia/User Data", "Personal")
    dia = support / "Dia/User Data/Default"
    (dia / "Bookmarks").write_text((profile / "Bookmarks").read_text())
    visits([(address(name), name, now) for name in PLACES], dia)
    tabs(dia)
print(root)
