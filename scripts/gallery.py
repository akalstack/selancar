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
from pathlib import Path

CATEGORIES = ["Reading", "Writing", "Shopping", "Daily life", "Learning", "Work", "Mail"]
SIGN_IN = ["none", "browser", "app", "key"]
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
    return {
        "id": folder.name, "kind": "skill", "version": int(more.get("selancar-version", "0")), "title": more.get("selancar-title", ""),
        "description": head.get("description", ""), "maker": more.get("author", ""), "category": more.get("selancar-category", ""),
        "sites": sites, "starter": more.get("selancar-starter") == "yes", "license": head.get("license", ""),
        "text": clean(body, "The text"), "files": files,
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
    words = "\n".join([entry["title"], entry["description"], entry.get("text", ""), *(f["text"] for f in entry.get("files", []))])
    found = SUSPICIOUS.search(words)
    need(not found, f"“{found and found[0]}” does not belong into a skill")
    if entry["kind"] == "skill":
        need(entry["text"] and len(entry["text"].encode()) <= 12_000, "the text is empty or too long to read through")
        need(entry["license"], "it needs a license")
    elif entry["kind"] == "connector":
        need(entry["sign_in"] in SIGN_IN, f"sign_in is one of: {', '.join(SIGN_IN)}")
        for key in ("address", "about"):
            need(re.match(r"https://([a-z0-9-]+\.)+[a-z]{2,}(/|$)", entry[key]), f"the {key} has to be a public https address")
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


def main():
    arguments = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    arguments.add_argument("--check", action="store_true")
    arguments.add_argument("--sign", metavar="key")
    arguments.add_argument("--folder", type=Path, default=Path(__file__).resolve().parent.parent / "gallery")
    chosen = arguments.parse_args()
    root, out = chosen.folder, chosen.folder / "gallery.json"
    entries, wrong = collect(root)
    before = json.loads(out.read_text()) if out.exists() else {"number": 0, "items": []}
    changed = before["items"] != entries
    old = {e["id"]: e for e in before["items"]}
    for entry in entries:
        was = old.get(entry["id"])
        if was and was != entry and entry["version"] <= was["version"]:
            wrong.append(f"gallery: {entry['id']} changed, so its version has to be {was['version'] + 1}")
    if wrong:
        sys.exit("\n".join(wrong))
    if changed and chosen.check:
        sys.exit("The Gallery's list is older than its folder. Run scripts/gallery.py")
    if changed:
        text = json.dumps({"number": before["number"] + 1, "items": entries}, ensure_ascii=False, indent=1)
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
