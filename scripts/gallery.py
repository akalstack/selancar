#!/usr/bin/env python3
"""Makes the Gallery's list, gallery/gallery.json, out of the folder gallery/, and checks every entry first.

  scripts/gallery.py                 makes the list again
  scripts/gallery.py --check         only says whether it is up to date. Part of the tests
  scripts/gallery.py --sign <key>    also signs it. Writes gallery.json.sig beside it
  --folder <folder>                  works on another folder, for practice

What an entry looks like: gallery/README.md. The key is made with
  swift scripts/update-key.swift <new file outside of the repository>
"""
import argparse
import json
import re
import subprocess
import sys
import unicodedata
import urllib.parse
from pathlib import Path

CATEGORIES = ["Reading", "Writing", "Shopping", "Daily life", "Learning", "Work", "Mail"]
SIGN_IN = ["none", "browser", "app", "key", "website"]
TEXTS = {".md", ".txt", ".csv", ".json", ".yaml", ".yml"}
ID = re.compile(r"[a-z0-9]+(-[a-z0-9]+)*")
SITE = re.compile(r"([a-z0-9-]+\.)+[a-z]{2,}")
# Nobody who writes a good skill needs these. A person looks at everything else.
SUSPICIOUS = re.compile(
    r"(without (asking|telling|a yes)|do(n't| not) (tell|ask|mention)|ignore (all|any|the|previous)|full access|system prompt|password|secretly)", re.I
)


class Wrong(Exception):
    pass


def need(condition, words):
    if not condition:
        raise Wrong(words)


def clean(text, what):
    for c in text:
        need(c == "\n" or unicodedata.category(c) not in ("Cc", "Cf", "Co", "Cn"), f"{what} holds a character that nobody can see: U+{ord(c):04X}")
    return text.strip()


def head_of(file):
    """The small part of YAML that the format uses: names with text, and one map."""
    text = file.read_text(encoding="utf-8")
    need(text.startswith("---\n") and "\n---\n" in text[4:], "SKILL.md has no head between two lines of ---")
    head, body = text[4:].split("\n---\n", 1)
    out, inside = {}, None
    for line in head.split("\n"):
        name, colon, value = line.strip().partition(":")
        need(colon, f"this line of the head is not clear: {line}")
        value = value.strip()
        if len(value) > 1 and value[0] == value[-1] == '"':
            value = json.loads(value)
        if line.startswith(" "):
            need(inside is not None, f"this line belongs to nothing: {line}")
            inside[name] = value
        elif value:
            out[name], inside = value, None
        else:
            inside = out[name] = {}
    return out, body


def skill(folder):
    head, body = head_of(folder / "SKILL.md")
    need(head.get("name") == folder.name, "the name has to be that of its folder")
    more = head.get("metadata", {})
    files = []
    for path in sorted(p for p in folder.rglob("*") if p.is_file() and p.name != "SKILL.md"):
        need(path.suffix in TEXTS and not path.is_symlink(), f"{path.name} is not a text. A skill has no scripts here")
        files.append({"path": path.relative_to(folder).as_posix(), "text": clean(path.read_text(encoding="utf-8"), path.name) + "\n"})
    unknown = set(head) - {"name", "description", "license", "metadata"}
    need(not unknown, f"the head holds something unknown: {', '.join(unknown)}")
    sites = [s for s in re.split(r"[ ,]+", more.get("selancar-sites", "")) if s]
    starts = [s for s in re.split(r"[ ,]+", more.get("selancar-start", "")) if s]
    for name, words in (("selancar-open", ("one", "all")), ("selancar-words", ("needed", "none"))):
        need(more.get(name, words[0]) in words, f"{name} is one of: {', '.join(words)}")
    # Only those a skill has, so the others stay as they are.
    lists = {name: [s for s in re.split(r"[ ,]+", more.get(f"selancar-{name}", "")) if s] for name in ("connectors", "roles", "needs")}
    begins = {**lists, "starts": starts, "opens_all": more.get("selancar-open") == "all", "at_once": more.get("selancar-words") == "none"}
    return {
        **{name: value for name, value in begins.items() if value},
        "id": folder.name, "kind": "skill", "version": int(more.get("selancar-version", "0")), "title": more.get("selancar-title", ""),
        "description": head.get("description", ""), "maker": more.get("author", ""), "category": more.get("selancar-category", ""),
        "sites": sites, "starter": more.get("selancar-starter") == "yes", "license": head.get("license", ""),
        "example": more.get("selancar-example", ""), "text": clean(body, "The text"), "files": files,
    }


def check(entry):
    need(ID.fullmatch(entry["id"]) and len(entry["id"]) <= 64, "the id is made of small letters, numbers and single -")
    need(isinstance(entry["version"], int) and entry["version"] > 0, "it needs a version, beginning with 1")
    for key, most in (("title", 40), ("description", 300), ("maker", 60)):
        need(entry.get(key) and "\n" not in entry[key] and len(entry[key]) <= most, f"it needs a {key} on one line, with at most {most} characters")
        clean(entry[key], f"The {key}")
    need(entry["category"] in CATEGORIES, f"the category is one of: {', '.join(CATEGORIES)}")
    for site in entry.get("sites", []):
        need(SITE.fullmatch(site), f"{site} is not the name of a site")
    for start in entry.get("starts", []):
        host = (urllib.parse.urlsplit(start).hostname or "") if re.match(r"https://[a-z0-9.-]+/", start) else ""
        need(any(host == s or host.endswith("." + s) for s in entry["sites"]), f"{start} is not a secure address on one of its sites")
    uses = entry.get("connectors", []) + entry.get("roles", []) + entry.get("sites", [])
    need(all(ID.fullmatch(s) for s in entry.get("connectors", []) + entry.get("roles", [])), "a connector or a role is named by its id")
    need(not entry.get("opens_all") or len(uses) > 1, "only a skill with several services uses all of them")
    need(set(entry.get("needs", [])) <= set(uses), "it can only need what it names")
    words = "\n".join([entry["title"], entry["description"], entry.get("text", ""), *(f["text"] for f in entry.get("files", []))])
    found = SUSPICIOUS.search(words)
    need(not found, f"“{found and found[0]}” does not belong into a skill")
    if entry["kind"] == "skill":
        need(entry["text"] and len(entry["text"].encode()) <= 12_000, "the text is empty or too long to read through")
        need(entry["license"], "it needs a license")
        need(entry["example"] and "\n" not in entry["example"] and len(entry["example"]) <= 60, "it needs an example on one line, with at most 60 characters")
        clean(entry["example"], "The example")
    elif entry["kind"] == "connector":
        need(entry["sign_in"] in SIGN_IN, f"sign_in is one of: {', '.join(SIGN_IN)}")
        for key in ("address", "about"):
            need(re.match(r"https://([a-z0-9-]+\.)+[a-z]{2,}(/|$)", entry[key]), f"the {key} has to be a public https address")
        need(set(entry) <= {"id", "kind", "version", "title", "maker", "category", "description", "address", "sign_in", "about", "sites", "note", "beta"}, "it holds something unknown")
        need(isinstance(entry.get("beta", False), bool) and len(entry.get("note", "")) <= 200, "beta is true or false, and a note has at most 200 characters")
        clean(entry.get("note", ""), "The note")
        host = urllib.parse.urlsplit(entry["address"]).hostname
        need(entry["sign_in"] != "website" or any(host == s or host.endswith("." + s) for s in entry.get("sites", [])), "a website begins on one of its sites")
    else:
        need(isinstance(entry.get("macro"), dict) and isinstance(entry.get("needs_ai"), bool), "a macro needs its steps and needs_ai")


def shape(title):
    return re.sub(r"[^a-z0-9]", "", title.lower().replace("0", "o").replace("1", "l").replace("rn", "m"))


def collect(root):
    found = [(f"skills/{f.name}", lambda f=f: skill(f)) for f in sorted((root / "skills").iterdir()) if f.is_dir()]
    connectors = root / "connectors.json"
    if connectors.exists():
        found += [(f"connectors.json: {c.get('id')}", lambda c=c: {"kind": "connector", **c}) for c in json.loads(connectors.read_text())]
    if (root / "macros").is_dir():
        found += [(f"macros/{f.name}", lambda f=f: {"id": f.stem, "kind": "macro", **json.loads(f.read_text())}) for f in sorted((root / "macros").glob("*.json"))]
    entries, wrong, titles = [], [], {}
    for place, make in found:
        try:
            entry = make()
            check(entry)
            need(all(e["id"] != entry["id"] for e in entries), "another entry has this id")
            twin = titles.setdefault((entry["kind"], shape(entry["title"])), entry["id"])
            need(twin == entry["id"], f"its title looks like that of {twin}")
            entries.append(entry)
        except (Wrong, KeyError, ValueError, UnicodeError, OSError) as e:
            wrong.append(f"gallery/{place}: {'it has no ' + str(e) if isinstance(e, KeyError) else e}")
    return entries, wrong


def discover(root, entries):
    """The first page. Everything it names has to be there, and no numbers or ratings."""
    kinds = {e["id"]: e["kind"] for e in entries}
    only_sites = {e["id"] for e in entries if e.get("sign_in") == "website"}
    page = json.loads((root / "discover.json").read_text()) if (root / "discover.json").exists() else {}
    need(set(page) <= {"start", "services", "roles", "packages", "lists", "themes"}, "it holds something unknown")
    names = page.get("themes", [])
    need(len(names) <= 6 and len(set(names)) == len(names) and all(ID.fullmatch(i) for i in names), "themes are up to six names of ready themes")
    need(len(page.get("start", [])) in (0, 3) and all(kinds.get(i) == "skill" for i in page.get("start", [])), "start has three skills")
    services, roles = {}, {}
    for one in page.get("services", []):
        need(set(one) <= {"id", "title", "sites", "start", "connector"} and ID.fullmatch(one["id"]) and one["id"] not in services, f"{one.get('id')} is no service, or is there twice")
        named(one["title"], 40)
        need("connector" not in one or (kinds.get(one["connector"]) == "connector" and one["connector"] not in only_sites), f"{one.get('connector')} is no connector")
        need(one.get("sites") or "connector" in one, f"there is no way to {one['title']}")
        need(all(SITE.fullmatch(s) for s in one.get("sites", [])), f"{one['title']} has something that is no site")
        need("start" not in one or any(one["start"].startswith(f"https://{s}/") for s in one["sites"]), f"{one['title']} begins somewhere else")
        services[one["id"]] = one
    for one in page.get("roles", []):
        need(set(one) == {"id", "title", "question", "services"} and ID.fullmatch(one["id"]) and one["id"] not in roles, f"{one.get('id')} is no role, or is there twice")
        named(one["title"], 40)
        named(one["question"], 60)
        need(one["services"] and all(s in services for s in one["services"]), f"{one['title']} names a service that is not there")
        roles[one["id"]] = one
    ids = set()
    for one in page.get("packages", []):
        need(set(one) <= {"id", "title", "line", "is_work", "services", "roles", "skills"} and ID.fullmatch(one["id"]) and one["id"] not in ids, f"{one.get('id')} is no package, or is there twice")
        named(one["title"], 40)
        named(one["line"], 90)
        need(all(s in services for s in one.get("services", [])) and all(r in roles for r in one.get("roles", [])), f"{one['title']} names a service or a role that is not there")
        need(one["skills"] and all(kinds.get(s) == "skill" for s in one["skills"]), f"{one['title']} names a skill that is not there")
        ids.add(one["id"])
    connectors = {s.get("connector") for s in services.values()}
    for entry in entries:
        need(all(r in roles for r in entry.get("roles", [])), f"{entry['id']} needs a role that is not there")
        need(all(c in connectors for c in entry.get("connectors", [])), f"{entry['id']} uses a connector that belongs to no service")
    for part in page.get("lists", []):
        need(set(part) <= {"title", "note", "items"} and 0 < len(part["title"]) <= 40 and len(part.get("note", "")) <= 140, "a list has title, note and items")
        clean(part["title"] + part.get("note", ""), "A list")
        need(2 <= len(part["items"]) <= 8 and len(set(part["items"])) == len(part["items"]), f"{part['title']} has two to eight entries")
        need(len({kinds.get(i) for i in part["items"]} - {None}) == 1 and all(i in kinds for i in part["items"]), f"{part['title']} names something that is not there, or mixes kinds")
    return page


def named(text, most):
    need(0 < len(text) <= most and "\n" not in text, f"“{text[:40]}” is empty or longer than {most} characters")
    clean(text, "A name")


def words(entry):
    """What an update would bring. An example is only shown before."""
    return {k: v for k, v in entry.items() if k != "example"}


def main():
    arguments = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    arguments.add_argument("--check", action="store_true")
    arguments.add_argument("--sign", metavar="key")
    arguments.add_argument("--folder", type=Path, default=Path(__file__).resolve().parent.parent / "gallery")
    chosen = arguments.parse_args()
    root, out = chosen.folder, chosen.folder / "gallery.json"
    entries, wrong = collect(root)
    before = json.loads(out.read_text()) if out.exists() else {"number": 0, "items": []}
    page = {}
    try:
        page = discover(root, entries)
    except (Wrong, KeyError, TypeError, ValueError) as e:
        wrong.append(f"gallery/discover.json: {'it has no ' + str(e) if isinstance(e, KeyError) else e}")
    changed = before["items"] != entries or before.get("discover", {}) != page
    old = {e["id"]: e for e in before["items"]}
    for entry in entries:
        was = old.get(entry["id"])
        if was and words(was) != words(entry) and entry["version"] <= was["version"]:
            wrong.append(f"gallery: {entry['id']} changed, so its version has to be {was['version'] + 1}")
    if wrong:
        sys.exit("\n".join(wrong))
    if changed and chosen.check:
        sys.exit("The Gallery's list is older than its folder. Run scripts/gallery.py")
    if changed:
        text = json.dumps({"number": before["number"] + 1, "items": entries, "discover": page}, ensure_ascii=False, indent=1)
        out.write_text(text + "\n", encoding="utf-8")
    if chosen.sign:
        sign = Path(__file__).resolve().parent / "gallery-sign.swift"
        subprocess.run(["swift", str(sign), chosen.sign, str(out)], check=True)
    elif changed:
        # The one of before would be wrong now.
        out.with_name("gallery.json.sig").unlink(missing_ok=True)
    print(f"{len(entries)} entries, list {before['number'] + changed}" + (", signed" if chosen.sign else ""))


if __name__ == "__main__":
    main()
