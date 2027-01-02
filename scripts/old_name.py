#!/usr/bin/env python3
"""Nua was called Selancar until 0.1.2. Finds the old name wherever it has no reason to be, in files and in their names.

  scripts/old_name.py            fails with every place that is not allowed
  scripts/old_name.py --list     every kind of place that is, with why and how often

Runs with make check. What is allowed is saved on people's Macs, known to others, or speaks of the past: docs/name.md says
what somebody would lose. In code such names belong into one of the files that gather them:

  Sources/NuaCore/OldName.swift, core/src/old_name.rs, chromium/nua/old_name.h

So a new place is nearly always a mistake. When it is not, it gets a line here with its reason."""
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SAID = re.compile("selancar", re.I)

# Files that are about the old name, or tell what was. Every line of them may say it.
WHOLE = {
    "The names themselves, each with its reason": r"scripts/old_name\.py|Sources/NuaCore/OldName\.swift|core/src/old_name\.rs|chromium/nua/old_name\.h|docs/name\.md",
    "The logo of before": r"design/logo/(README\.md|final/.*|directions/.*|animation/selancar-settle\.svg)",
    "The address of before, which leads to the new one": r"website-old/.*",
}

# What may be said, where, and why. The place is a pattern for the whole path, and without one it is anywhere.
RULES = [
    ("The app for macOS, its Keychain, its file types and its log", r"com\.akalstack\.selancar(?![A-Za-z])", None),
    ("The key of cookies and passwords", r"Selancar Safe Storage", None),
    ("Its account in the Keychain", r'kDefaultAccountName\[\] = "Selancar"', r"chromium/patches/components-os_crypt.*"),
    ("Sites installed as apps", r"Selancar Apps(\.localized)?", r"chromium/patches/chrome-browser-web_applications.*|Sources/Nua/Development/EngineCheck\+Apps\.swift|docs/.*"),
    ("Where Chromium has its data, inside the folder of ours", r"CrProductDirName -string Selancar\b", r"scripts/chromium/bundle\.sh"),
    ("The address of the feed, the downloads and the Gallery, and the store behind it", r"selancar-downloads\b", None),
    ("The counter in front of it, and what it counted so far", r"selancar[-_]count(er|s)\b", r"counter/wrangler\.jsonc|scripts/counts\.py|docs/.*"),
    ("Downloads and updates of versions that are out", r"/Selancar-|\(\?:Nua\|Selancar\)|Selancar/(0\.1\.0|192)", r"counter/.*|website/.*|docs/releasing\.md|README\.md"),
    ("The name of the parts for cards, which AI programs know", r"https://selancar\.akalstack\.com/a2ui/v1/catalog\.json", None),

    ("The program file, which the Dock, macOS and other apps lead to", r"MacOS/Selancar\b", None),
    ("The same", r"<string>Selancar</string>|\"Contents/MacOS\"\) / \"Selancar\"|the file name Selancar\.app", r"Resources/Info\.plist"),
    ("The same, when a test makes up such an app", r'inside\.appending\(path: "Selancar"\)', r"Tests/NuaTests/MoveToApplicationsTests\.swift"),
    ("The file of an app that was updated", r"(?<!build/)(?<!arm64/)\bSelancar\.app\b", r"Tests/.*|Tools/demo/try_update\.py|core/src/outside/bridge\.rs"),
    ("The program that other AI apps start", r"selancar-mcp\b", None),
    ("The command of before, which who has it keeps", r"Command/selancar\b|in \[\"selancar\", \"nua\"\]|links / \"selancar\"|path: \"selancar\"\)|\"selancar\" and \"Selancar\"", r"scripts/build\.sh|Tools/demo/try_update\.py|Tests/NuaTests/TerminalAccessTests\.swift"),
    ("Our entry in the settings of other AI apps", r'mcp_servers\.\\?"?selancar\b|"selancar"|\\"selancar\\"', r"Tests/NuaCoreTests/SettingsTextTests\.swift|Tests/NuaTests/OtherAppsTests\.swift"),

    ("Endings and heads of files that people have", r'Selancar App action|\.selancar(theme|action)\b|"selancar(theme|action)"|<string>selancaraction</string>|\\?"selancar(Theme|Macro)\\?"', None),
    ("What our skills say about themselves", r"\bselancar-(title|category|version|sites|connectors|roles|needs(-app)?|start|open|words|example|starter)\b|selancar-\{name\}", r"gallery/.*|core/.*|scripts/gallery\.py|docs/.*"),
    ("Who made what is ours. 0.1.x would take it for somebody else's", r'"maker": "Selancar"|author: Selancar|OURS = "Selancar"|\("selancar", "nua", "akalstack"\)|by Selancar\b', r"gallery/.*|scripts/gallery\.py|scripts/testing/test_gallery\.py"),
    ("The names of the themes that come with the app", r"\bselancar-(paper|night-city|\$theme)\b|wear:selancar-", r"Tests/.*|scripts/site-pictures\.sh|Sources/Nua/Development/Rehearsal\.swift"),
    ("Addresses of our own pages", r"(?<![\w.-])selancar:(//|settings|gallery|replay|`| addresses)", None),
    ("Saved with choices", r'case nua = "selancar"', r"Sources/(NuaCore/Look/(IconColors|ReadyTheme)|NuaEngine/PasswordEngine)\.swift"),
    ("Saved with every tab", r'"Selancar Chromium 1\\n"|Selancar Chromium 1', r"Sources/NuaChromium/ChromiumPage\.swift|Languages/not-texts\.txt"),
    ("Texts that are gathered here come from the code", r"^Selancar(\.app| API key| proxy| sign-in for AI)?$", r"Languages/not-texts\.txt"),

    ("How our tools and our agent are called inside an AI app, whose chats and permissions name them", r"mcp__selancar__|mcp_selancar_|\bselancar_(read_page|_shell|\{tool\}|\")|\"selancar_+\"|selancar__shell|name: selancar$|MCP server selancar|config/agents/selancar\.md|\"selancar\"|\{NAME\}|selancar_\"", r"core/(src/apps/(mod|acp|probe|antigravity_proof)\.rs|tests/.*)"),
    ("What a card may not speak for", r"SELANCAR(\\u\{200b\})?  ?ASKS", r"core/src/(cards|a2ui/tests)\.rs"),

    ("What an app from before the new name reads, when the test updates one", r'data\["Selancar(TakesOptions|TestAI)"\]', r"Tools/demo/try_update\.py"),
    ("The sentence that tells of the new name", r"Selancar is now Nua|Selancar, the older version of Nua|Selancar sekarang bernama Nua|Selancar, versi lama dari Nua|used it as Selancar|before the new name", r"Sources/Nua/App/.*|Tests/NuaTests/EverydayTests\.swift|Languages/id\.json|Tools/demo/try_update\.py"),
    ("Words about the name", r"was called Selancar|the old name, Selancar|its name from before, \"selancar\"|It was Selancar before", r"README\.md|AGENTS\.md|website/index\.html|Sources/NuaCore/(OurName|Command/RobotsRules)\.swift|scripts/.*"),
    ("What older versions brought", r".*", r"CHANGELOG\.md"),
    ("Who drew the pictures", r"<photoshop:Credit>Selancar</photoshop:Credit>", r"Resources/Themes/.*"),
    ("The Indonesian word for surfing, on a made-up page of a shop", r"Papan selancar", r"Tools/demo/shops\.py"),

    ("Folders on the owner's Mac. Another name would mean hours of building, or a key that nobody finds", r"DeveloperData/selancar-(chromium|rust|release)\b(-(\$v|[\d.]+))?|\.ramu-signing/selancar/(Selancar\.provisionprofile)?", None),
    ("What lies in the Chromium that all checkouts share, also older ones", r"selancar-made-from|\[ ! -d selancar \] \|\| ours=selancar|rm -rf selancar\b", r"scripts/chromium/.*|scripts/dev\.sh"),
]
# These have no words for people inside, and random bytes can look like anything.
PICTURES = re.compile(r"\.(png|webp|jpe?g|icns|car|woff2?|ttf|otf|ico|mp4|gif|pdf)$")


def tracked():
    said = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=ROOT, capture_output=True, check=True).stdout
    return sorted(p for p in said.decode().split("\0") if p and (ROOT / p).is_file())


def rules(path):
    """What this file may say, with the number of the rule."""
    return [(n, re.compile(what)) for n, (_, what, where) in enumerate(RULES) if where is None or re.fullmatch(where, path)]


def allowed(line, known):
    """The parts of a line that may say it, as (rule, begin, end)."""
    return [(n, found.start(), found.end()) for n, what in known for found in what.finditer(line) if SAID.search(found[0])]


def left(line, known, used=None):
    """Whether a line still says it where nothing allows it."""
    spans = allowed(line, known)
    for found in SAID.finditer(line):
        by = [n for n, begin, end in spans if begin <= found.start() and found.end() <= end]
        if not by:
            return True
        if used is not None:
            for n in by[:1]:
                used[n] = used.get(n, 0) + 1
    return False


# Names of files that stay, for the same reasons.
PATHS = re.compile(r"Resources/Command/selancar|design/logo/(final/Selancar\..*|animation/selancar-settle\.svg)")


def main(arguments):
    problems, used, whole = [], {}, {}
    for path in tracked():
        if SAID.search(path) and not PATHS.fullmatch(path):
            problems.append(f"{path}: the name of the file")
        why = next((why for why, where in WHOLE.items() if re.fullmatch(where, path)), None)
        if PICTURES.search(path):
            continue
        data = (ROOT / path).read_bytes()
        if not SAID.search(data.decode("latin-1")):
            continue
        if why:
            whole[why] = whole.get(why, 0) + 1
            continue
        known = rules(path)
        for number, line in enumerate(data.decode("utf-8", "replace").split("\n"), 1):
            if SAID.search(line) and left(line, known, used):
                problems.append(f"{path}:{number}: {line.strip()[:160]}")
    unused = [f"{why}: {what}" for n, (why, what, _) in enumerate(RULES) if n not in used]
    if "--list" in arguments:
        for why, count in whole.items():
            print(f"{count:5} files  {why}")
        for n, (why, what, where) in enumerate(RULES):
            print(f"{used.get(n, 0):5}  {why}\n         {what}{'   in ' + where if where else ''}")
    for problem in problems:
        print(f"error: the old name has no reason to be here: {problem}")
    for rule in unused:
        print(f"error: nothing needs this line of scripts/old_name.py any more: {rule}")
    if problems or unused:
        print("The browser is called Nua. What has to keep the old name, and why: docs/name.md")
        return 1
    print(f"ok: the old name stands only where it has to ({sum(used.values())} places for {len(RULES)} reasons)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
