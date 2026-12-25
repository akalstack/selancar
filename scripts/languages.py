#!/usr/bin/env python3
"""The texts of Selancar and their translations in Languages/, see docs/languages.md.

    scripts/languages.py --check       every text is in every language, with the same blanks, and none is left over
    scripts/languages.py --missing id  what a language does not have yet, ready to be filled in
    scripts/languages.py --new fr      a new language, with every text still in English
    scripts/languages.py --bundle DIR  what the app needs: the files, and what macOS asks the person
    scripts/languages.py --pretend     Languages for looking at the app: long, with accents, so that English stands out
"""
import json
import pathlib
import plistlib
import re
import sys

import gallery as gallery_list

ROOT = pathlib.Path(__file__).resolve().parent.parent
FOLDER = ROOT / "Languages"
NOTES = FOLDER / "notes.json"
KEPT = FOLDER / "not-texts.txt"
PLURALS = {"none": ["other"], "one": ["one", "other"], "zero-one": ["one", "other"], "few-many": ["one", "few", "many"]}

# Nothing in these is read by a person: pages, an AI, the log of a test, or answers of the pretend AI.
NOT_FOR_THE_PERSON = re.compile(
    r"/Development/|/Demo\w+\.swift|PageScript|ReaderScript|TranslateScript|BrowserHands|ThemeScene|DiagramPainter|"
    r"AppleMessages|/CodeReader|FormulaSigns|FormulaReader|PlaybackLists|WebKitTools|OwnPictures|SelancarLanguage/"
)
# What stands before a text that only the code reads.
CODE = re.compile(
    r"(fatalError|WorkCount\.\w+|precondition|preconditionFailure|assertionFailure|database\.\w+|hasPrefix|hasSuffix|contains|"
    r"charactersIn|forInfoDictionaryKey|components|separatedBy|NSRegularExpression|range|firstRange|replacing|family|"
    r"\.run|\.rows|NSLog|print|path|separator|meaning|forKey|identifier|named|systemName|systemImage)(\(|: ?)(\w+: ?)?$|"
    r"(==|!=|~=|case) ?$"
)


def swift_literals(source):
    """(start, end, pieces, is it over several lines) of each text in the code that is not inside another one. A piece is
    a string, or ("code", start) for what stands in a blank."""
    found, i, n = [], 0, len(source)

    def read(i):
        marks = 0
        while source[i] == "#":
            marks, i = marks + 1, i + 1
        long = source.startswith('"""', i)
        i += 3 if long else 1
        escape, end = "\\" + "#" * marks, ('"""' if long else '"') + "#" * marks
        pieces, text = [], ""
        while not source.startswith(end, i):
            if source.startswith(escape, i):
                j = i + len(escape)
                if source[j] == "(":
                    depth, k = 1, j + 1
                    while depth:
                        if source[k] == '"' or re.match(r'#+"', source[k : k + 4]):
                            k = read(k)[0]
                            continue
                        depth += {"(": 1, ")": -1}.get(source[k], 0)
                        k += 1
                    pieces += [text, (source[j + 1 : k - 1], j + 1)]
                    text, i = "", k
                    continue
                if source[j] == "u":
                    k = source.index("}", j)
                    text, i = text + chr(int(source[j + 2 : k], 16)), k + 1
                    continue
                if source[j] == "\n":
                    i = j + 1
                    continue
                text += {"n": "\n", "t": "\t", "r": "\r", "0": "\0"}.get(source[j], source[j])
                i = j + 1
                continue
            text, i = text + source[i], i + 1
        return i + len(end), pieces + [text], long

    while i < n:
        if source.startswith("//", i):
            i = source.find("\n", i)
            if i < 0:
                break
        elif source.startswith("/*", i):
            i = source.index("*/", i) + 2
        elif source[i] == "/" and re.search(r"[=(,:]\s*$", source[max(0, i - 20) : i]) and re.match(r"/[^/\s*]", source[i:]):
            pattern = re.match(r"/(?:\\.|[^/\n\\])+/", source[i:])
            i += pattern.end() if pattern else 1
        elif source[i] == '"' or re.match(r'#+"', source[i : i + 4]):
            end, pieces, long = read(i)
            found.append((i, end, pieces, long))
            i = end
        else:
            i += 1
    return found


def key(pieces):
    out, blanks = "", 0
    for piece in pieces:
        if isinstance(piece, str):
            out += piece
        else:
            out, blanks = out + "{%d}" % blanks, blanks + 1
    return out


def arguments_before(source, at):
    """The name of the call a text is in, and what already stands in its brackets."""
    depth, i = 0, at - 1
    while i >= 0 and at - i < 1500:
        if source[i] in ")]}":
            depth += 1
        elif source[i] in "([{":
            if depth == 0:
                name = re.search(r"([\w.]*!?)$", source[max(0, i - 40) : i]).group(1)
                return name, source[i + 1 : at]
            depth -= 1
        i -= 1
    return "", ""


class Texts:
    def __init__(self):
        self.said = {}  # key: where
        self.counted = set()
        self.loose = []

    def add(self, text, where, counted=False):
        self.said.setdefault(text, where)
        if counted:
            self.counted.add(text)

    def swift(self, path):
        source, name = path.read_text(), str(path.relative_to(ROOT))
        if NOT_FOR_THE_PERSON.search("/" + name):
            return

        def look(source, offset):
            calls = []
            for start, end, pieces, long in swift_literals(source):
                for piece in pieces:
                    if not isinstance(piece, str):
                        look(piece[0], offset + piece[1])
                calls.append((start, end, pieces, long))
            for start, end, pieces, long in calls:
                call, before = arguments_before(blanked(source, calls, start), start)
                text, place = key(pieces), f"{name}:{whole.count(chr(10), 0, offset + start) + 1}"
                if call == "say":
                    label = re.search(r"(\w+): ?$", before)
                    if label and label.group(1) == "meaning":
                        continue
                    commas = before.count(",")
                    if not label and before.strip().endswith(",") and commas >= 1 and before.strip() != ",":
                        # say(n, "one", "many"): the second is what a language file has.
                        rest = source[end : end + 1]
                        if rest != ",":
                            self.add(text, place, counted=True)
                        continue
                    if not label or label.group(1) == "search":
                        meaning = re.match(r',\s*meaning:\s*"([^"]*)"', source[end:])
                        self.add(f"{text} ‹{meaning.group(1)}›" if meaning else text, place)
                        continue
                words = "".join(piece for piece in pieces if isinstance(piece, str))
                if long or text in KEPT_TEXTS or not looks_like_words(words, len(pieces) > 1):
                    continue
                before = re.sub(r"\s+", " ", source[max(0, start - 60) : start])
                if not CODE.search(before) and not re.search(r"^\s*case \w+ ?= ?$", before.split(";")[-1]):
                    self.loose.append((place, text))

        whole = source
        look(source, 0)

    def rust(self, path):
        source, name = path.read_text(), str(path.relative_to(ROOT))
        source = source.split("#[cfg(test)]")[0]
        for call in re.finditer(r"\b(say|count|step)!\(", source):
            place = f"{name}:{source.count(chr(10), 0, call.start()) + 1}"
            texts, i, depth = [], call.end(), 1
            while depth and len(texts) < {"say": 1, "count": 2, "step": 3}[call.group(1)]:
                literal = re.compile(r'"((?:[^"\\]|\\.|\\\n)*)"').match(source, i) if source[i] == '"' else None
                if literal:
                    texts.append(rust_text(literal.group(1)))
                    i = literal.end()
                    continue
                depth += {"(": 1, ")": -1}.get(source[i], 0)
                i += 1
            if call.group(1) == "count":
                self.add(texts[1], place, counted=True)
            else:
                for text in texts:
                    self.add(text, place)


def rust_text(text):
    text = re.sub(r"\\\n\s*", "", text)
    return re.sub(r"\\(.)", lambda c: {"n": "\n", "t": "\t"}.get(c.group(1), c.group(1)), text)


def blanked(source, calls, until):
    """The code before a text, with the texts in it covered, so that their brackets and commas do not count."""
    out = list(source[max(0, until - 1500) : until])
    for start, end, *_ in calls:
        for i in range(max(start, until - 1500), min(end, until)):
            out[i - max(0, until - 1500)] = "_"
    return " " * max(0, until - 1500) + "".join(out) if until > 1500 else "".join(out)


def looks_like_words(text, has_blanks):
    text = text.strip()
    if not re.search(r"[A-Za-z]{2}", text):
        return False
    if " " in text or re.match(r"[A-Z][a-z]", text):
        return True
    return has_blanks and re.fullmatch(r"[a-z]{3,}[.!?…]?", text) is not None


def read_kept():
    return {line.replace("\\n", "\n") for line in KEPT.read_text().split("\n") if line and not line.startswith("#")}


def gallery(texts):
    """What the Gallery shows. The words of a skill are for an AI and stay English."""
    entries, wrong = gallery_list.collect(ROOT / "gallery")
    if wrong:
        sys.exit("\n".join(wrong))
    page = gallery_list.discover(ROOT / "gallery", entries)
    lists = [entries, page["services"], page["roles"], page["packages"], page["lists"]]
    for one in (one for all_of_them in lists for one in all_of_them):
        for part in ("title", "description", "example", "question", "line", "note"):
            if one.get(part):
                texts.add(one[part], f"gallery/: {one.get('id', one['title'])}")


def collect():
    texts = Texts()
    gallery(texts)
    for path in sorted((ROOT / "Sources").rglob("*.swift")):
        texts.swift(path)
    for path in sorted((ROOT / "core/src").rglob("*.rs")):
        if path.name != "tests.rs":
            texts.rust(path)
    return texts


def questions_of_macos():
    """What macOS says in our name: Info.plist, in English."""
    info = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())
    found = {name: text for name, text in info.items() if name.endswith("UsageDescription")}
    kinds = [kind.get("CFBundleTypeName") for kind in info.get("CFBundleDocumentTypes", [])]
    kinds += [kind.get("UTTypeDescription") for kind in info.get("UTExportedTypeDeclarations", [])]
    kinds += [kind.get("CFBundleURLName") for kind in info.get("CFBundleURLTypes", [])]
    return found | {kind: kind for kind in kinds if kind}


def blanks(text):
    return sorted(re.findall(r"\{\w+\}", text))


def languages():
    return {
        path.stem: json.loads(path.read_text())
        for path in sorted(FOLDER.glob("*.json"))
        if path != NOTES
    }


def check():
    texts, wrong = collect(), []
    for place, text in texts.loose:
        wrong.append(f'{place}: “{text[:90]}” is written into the code. Say it with say("…"), or add it to {KEPT.name}')
    asked = questions_of_macos()
    for code, language in languages().items():
        name = f"Languages/{code}.json"
        own = language["texts"]
        forms = PLURALS[language["plural"]]
        for text, place in texts.said.items():
            said = own.get(text)
            if said is None:
                wrong.append(f"{name}: nothing for “{text[:90]}” ({place})")
            elif isinstance(said, dict):
                if text not in texts.counted:
                    wrong.append(f"{name}: “{text[:90]}” is not about a number")
                elif sorted(said) != sorted(forms):
                    wrong.append(f"{name}: “{text[:90]}” needs the forms {', '.join(forms)}")
            elif text in texts.counted and len(forms) > 1:
                wrong.append(f"{name}: “{text[:90]}” needs the forms {', '.join(forms)}")
            for words in said.values() if isinstance(said, dict) else [said or ""]:
                english = re.sub(r" ‹[^‹]*›$", "", text)
                if said and blanks(words) != blanks(english) and not (isinstance(said, dict) and set(blanks(words)) < set(blanks(english))):
                    wrong.append(f"{name}: other blanks than “{text[:90]}”: “{words[:90]}”")
        wrong += [f"{name}: nobody says “{text[:90]}” any more" for text in own if text not in texts.said]
        wrong += [f"{name}: macOS has no words for {text}" for text in asked if text not in language["macos"]]
        wrong += [f"{name}: macOS does not ask for {text}" for text in language["macos"] if text not in asked]
    for text in json.loads(NOTES.read_text()):
        if text not in texts.said:
            wrong.append(f"Languages/notes.json: nobody says “{text[:90]}” any more")
    if wrong:
        print("\n".join(wrong[:60]) + (f"\nand {len(wrong) - 60} more" if len(wrong) > 60 else ""), file=sys.stderr)
        sys.exit(1)
    print(f"{len(texts.said)} texts, English and {', '.join(languages()) or 'nothing else'}")


def missing(code):
    texts, own, notes = collect(), languages()[code]["texts"], json.loads(NOTES.read_text())
    for text, place in texts.said.items():
        if text not in own:
            print(json.dumps(text, ensure_ascii=False) + ": " + json.dumps(text, ensure_ascii=False) + f",   {place} {notes.get(text, '')}")


def new(code):
    texts, path = collect(), FOLDER / f"{code}.json"
    if path.exists():
        sys.exit(f"{path.relative_to(ROOT)} is there already")
    write(path, {"name": code, "plural": "one", "macos": questions_of_macos(), "texts": {
        text: {"one": text, "other": text} if text in texts.counted else text for text in texts.said
    }})
    print(f"{path.relative_to(ROOT)}: write its name, say how it counts ({', '.join(PLURALS)}), and translate what is right of each colon")


def write(path, language):
    language["texts"] = dict(sorted(language["texts"].items(), key=lambda pair: (pair[0].lower(), pair[0])))
    path.write_text(json.dumps(language, ensure_ascii=False, indent=2) + "\n")


def bundle(folder):
    """The folder of a language tells macOS that the app has it, so System Settings offers it."""
    english = questions_of_macos()
    (folder / "Languages").mkdir(parents=True, exist_ok=True)
    for code, language in {"en": {"macos": english}, **languages()}.items():
        place = folder / f"{code}.lproj"
        place.mkdir(exist_ok=True)
        (place / "InfoPlist.strings").write_bytes(plistlib.dumps(language["macos"]))
        if code != "en":
            (folder / "Languages" / f"{code}.json").write_text((FOLDER / f"{code}.json").read_text())


def pretend(text):
    """“Open {0}” becomes “[Öpéñ {0} one two]”: longer than most languages, and easy to tell from English."""
    parts = re.split(r"(\{\w+\})", text)
    accents = str.maketrans("aeiouncyAEIOUNCY", "áéíóúñçýÁÉÍÓÚÑÇÝ")
    words = "".join(part if part.startswith("{") else part.translate(accents) for part in parts)
    return f"[{words}{' ·' if len(text) < 4 else ' ' + '~' * max(2, len(text) * 3 // 10)}]"


def pretended():
    texts = collect()
    return {"name": "Pretend", "plural": "none", "macos": {k: pretend(v) for k, v in questions_of_macos().items()},
            "texts": {text: pretend(re.sub(r" ‹[^‹]*›$", "", text)) for text in texts.said}}


KEPT_TEXTS = read_kept()
if __name__ == "__main__":
    order, rest = (sys.argv + [""])[1], sys.argv[2:]
    if order == "--missing":
        missing(rest[0])
    elif order == "--new":
        new(rest[0])
    elif order == "--bundle":
        bundle(pathlib.Path(rest[0]))
    elif order == "--pretend":
        write(pathlib.Path(rest[0]), pretended())
    elif order == "--check":
        check()
    else:
        sys.exit(__doc__)
