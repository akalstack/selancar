"""Makes a folder with made-up browsers, to try importing without touching a real one.

    python3 Tools/demo/browsers.py /tmp/browsers
    .build/debug/Selancar --data /tmp/selancar --browsers /tmp/browsers --setup

It holds every browser Selancar can import from, in a copy of the folder "Library". Safari can be read there, as if Full Disk
Access was given. Zen has a primary password, "reef-made-up-secret", and the cookies of Opera say that they are of a much newer version. With "locked" at the end it cannot, and "Safari Export.zip" is what Safari saves for others.

Run it again with "more" at the end to add a bookmark and a visit, for "Keep up to date from Chrome", and to change one
password and add another, for "Import Again". The passwords are made up, locked with the key "made-up", and some are in the
file Chrome uses for a Google account.
"""
import base64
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


def passwords(file, logins, profile=profile):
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


def lock(text, key=b"made-up"):
    """As every browser like Chrome does it on a Mac."""
    made = hashlib.pbkdf2_hmac("sha1", key, b"saltysalt", 1003, 16).hex()
    return b"v10" + aes(text, made, "20" * 16, "-aes-128-cbc")


def aes(data, key, start, kind="-aes-256-cbc"):
    return subprocess.run(["/usr/bin/openssl", "enc", kind, "-K", key, "-iv", start],
                          input=data, stdout=subprocess.PIPE, check=True).stdout


def cookies(folder, more=0, version=24, bound=("https://bound.example",), place="Cookies"):
    """What keeps somebody signed in. Each site has its own way of being special."""
    file = folder / place
    file.parent.mkdir(parents=True, exist_ok=True)
    file.unlink(missing_ok=True)
    data = sqlite3.connect(file)
    data.executescript(f"""
        CREATE TABLE meta (key LONGVARCHAR NOT NULL UNIQUE PRIMARY KEY, value LONGVARCHAR);
        INSERT INTO meta VALUES ('version', '{version}'), ('last_compatible_version', '{version}');
        CREATE TABLE cookies (creation_utc INTEGER NOT NULL, host_key TEXT NOT NULL, top_frame_site_key TEXT NOT NULL,
            name TEXT NOT NULL, value TEXT NOT NULL, encrypted_value BLOB NOT NULL, path TEXT NOT NULL, expires_utc INTEGER NOT NULL,
            is_secure INTEGER NOT NULL, is_httponly INTEGER NOT NULL, last_access_utc INTEGER NOT NULL, has_expires INTEGER NOT NULL,
            is_persistent INTEGER NOT NULL, priority INTEGER NOT NULL, samesite INTEGER NOT NULL, source_scheme INTEGER NOT NULL,
            source_port INTEGER NOT NULL, last_update_utc INTEGER NOT NULL, source_type INTEGER NOT NULL,
            has_cross_site_ancestor INTEGER NOT NULL);""")

    def add(host, name, value, days=30, top="", http_only=1, key=b"made-up", mark=None, port=443):
        locked = lock(hashlib.sha256((mark or host).encode()).digest() + value.encode(), key)
        when, end = chrome_time(now - 3_600), chrome_time(now + days * 86_400) if days else 0
        data.execute("INSERT INTO cookies VALUES (?,?,?,?,'',?,'/',?,1,?,?,?,?,1,0,2,?,?,1,?)",
                     (when, host, top, name, locked, end, http_only, when, bool(days), bool(days), port, when, bool(top)))

    add(".shop.example", "session", "tide-made-up-secret")
    add("shop.example", "theme", "dark", http_only=0)
    add("kept.example", "session", "theirs-made-up-secret")
    add("old.example", "session", "over-made-up-secret", days=-1)
    add("bound.example", "session", "bound-made-up-secret")
    add("only-now.example", "sid", "now-made-up-secret", days=0)
    add("inside.example", "session", "part-made-up-secret", top="https://harbour.example")
    add("moved.example", "session", "moved-made-up-secret", mark="other.example")
    add("strange.example", "session", "strange-made-up-secret", key=b"another")
    if more:
        locked = {n: lock(hashlib.sha256(f"many{n}.example".encode()).digest() + b"x" * 200) for n in range(100)}
        when, end = chrome_time(now), chrome_time(now + 86_400 * 30)
        data.executemany("INSERT INTO cookies VALUES (?,?,'',?,'',?,'/',?,1,1,?,1,1,1,0,2,443,?,1,0)", (
            (when + n, f"many{n % 100}.example", f"n{n}", locked[n % 100], end, when, when) for n in range(more)))
    data.commit()
    if bound:
        file = folder / "Device Bound Sessions"
        file.unlink(missing_ok=True)
        data = sqlite3.connect(file)
        data.execute("CREATE TABLE dbsc_session_tbl (key TEXT PRIMARY KEY, proto BLOB)")
        data.executemany("INSERT INTO dbsc_session_tbl VALUES (?, x'00')", [(site,) for site in bound])
        data.commit()


def der(kind, *parts):
    body = b"".join(parts)
    size = bytes([len(body)]) if len(body) < 128 else b"\x81" + bytes([len(body)]) if len(body) < 256 else b"\x82" + struct.pack(">H", len(body))
    return bytes([kind]) + size + body


def firefox_secrets(place, primary=""):
    """The cookies and passwords of Firefox, locked as NSS does it."""
    file = place / "cookies.sqlite"
    file.unlink(missing_ok=True)
    data = sqlite3.connect(file)
    data.execute("""CREATE TABLE moz_cookies (id INTEGER PRIMARY KEY, originAttributes TEXT NOT NULL DEFAULT '', name TEXT, value TEXT,
        host TEXT, path TEXT, expiry INTEGER, lastAccessed INTEGER, creationTime INTEGER, isSecure INTEGER, isHttpOnly INTEGER,
        inBrowserElement INTEGER DEFAULT 0, sameSite INTEGER DEFAULT 0, schemeMap INTEGER DEFAULT 0,
        isPartitionedAttributeSet INTEGER DEFAULT 0, updateTime INTEGER)""")
    end, when = int((now + 86_400 * 30) * 1000), int(now * 1e6)
    for host, name, value, attributes, partitioned in [
            (".shop.example", "session", "tide-made-up-secret", "", 0), ("kept.example", "session", "theirs-made-up-secret", "", 0),
            ("box.example", "session", "box-made-up-secret", "^userContextId=2", 0),
            ("inside.example", "session", "part-made-up-secret", "^partitionKey=%28https%2Charbour.example%29", 1),
            ("apart.example", "session", "apart-made-up-secret", "^partitionKey=%28https%2Charbour.example%29", 0)]:
        data.execute("INSERT INTO moz_cookies (originAttributes, name, value, host, path, expiry, lastAccessed, creationTime, isSecure, "
                     "isHttpOnly, sameSite, schemeMap, isPartitionedAttributeSet, updateTime) VALUES (?,?,?,?,'/',?,?,?,1,1,256,2,?,?)",
                     # Made long ago and renewed today, as in a browser that somebody uses for years.
                     (attributes, name, value, host, end, when, when - 500 * 86_400 * 1_000_000, partitioned, when))
    data.commit()

    salt, own, start = b"s" * 20, b"o" * 32, b"i" * 14
    first = hashlib.sha1(salt + primary.encode()).digest()

    def wrap(content):
        key = hashlib.pbkdf2_hmac("sha256", first, own, 1000, 32).hex()
        rules = der(0x30, der(0x30, der(6, bytes.fromhex("2a864886f70d01050c")), der(0x30, der(4, own), der(2, b"\x03\xe8"), der(2, b"\x20"),
                    der(0x30, der(6, bytes.fromhex("2a864886f70d0209"))))),
                    der(0x30, der(6, bytes.fromhex("60864801650304012a")), der(4, start)))
        return der(0x30, der(0x30, der(6, bytes.fromhex("2a864886f70d01050d")), rules), der(4, aes(content, key, "040e" + start.hex())))

    name, des, big = b"\xf8" + b"\0" * 14 + b"\x01", b"d" * 24, b"a" * 32
    file = place / "key4.db"
    file.unlink(missing_ok=True)
    data = sqlite3.connect(file)
    data.executescript("CREATE TABLE metaData (id PRIMARY KEY UNIQUE ON CONFLICT REPLACE, item1, item2);"
                       "CREATE TABLE nssPrivate (id PRIMARY KEY UNIQUE ON CONFLICT ABORT, a11, a102);")
    data.execute("INSERT INTO metaData VALUES ('password', ?, ?)", (salt, wrap(b"password-check")))
    data.executemany("INSERT INTO nssPrivate VALUES (?,?,?)", [(1, wrap(des), name), (2, wrap(big), name)])
    data.commit()

    def text(words, is_new):
        way, size, kind, key = (("60864801650304012a", 16, "-aes-256-cbc", big) if is_new else ("2a864886f70d0307", 8, "-des-ede3-cbc", des))
        locked = aes(words.encode(), key.hex(), (b"v" * size).hex(), kind)
        return base64.b64encode(der(0x30, der(4, name), der(0x30, der(6, bytes.fromhex(way)), der(4, b"v" * size)), der(4, locked))).decode()

    (place / "logins.json").write_text(json.dumps({"nextId": 3, "logins": [
        {"id": n, "hostname": f"https://{site}.example", "httpRealm": None, "encryptedUsername": text("ann", n > 0),
         "encryptedPassword": text(f"fox-{site}-made-up-secret", n > 0), "timePasswordChanged": int(now * 1000)}
        for n, site in enumerate(["tides", "wind"])]}))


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


def firefox(root="Firefox", primary=""):
    place = support / root / "Profiles/made.default-release"
    (place / "sessionstore-backups").mkdir(parents=True, exist_ok=True)
    (support / root / "profiles.ini").write_text(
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
    firefox_secrets(place, primary)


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
    firefox("zen", "reef-made-up-secret")
    safari()
    cookies(profile)
    for name in ["Arc/User Data", "Dia/User Data", "Microsoft Edge", "BraveSoftware/Brave-Browser", "Vivaldi"]:
        if not (support / name).exists():
            person(support / name, "Personal")
        # A newer version keeps them deeper down.
        cookies(support / name / "Default", place="Network/Cookies" if name == "Vivaldi" else "Cookies")
        passwords("Login Data", [("tides", "ann", "made-up-tides"), ("wind", "ann", "made-up-wind")], support / name / "Default")
    opera = support / "com.operasoftware.Opera"
    opera.mkdir(parents=True, exist_ok=True)
    cookies(opera, version=99)
    passwords("Login Data", [("tides", "ann", "made-up-tides")], opera)
    cookies(chrome / "Default", more=20_000, bound=())
    dia = support / "Dia/User Data/Default"
    (dia / "Bookmarks").write_text((profile / "Bookmarks").read_text())
    visits([(address(name), name, now) for name in PLACES], dia)
    tabs(dia)
print(root)
