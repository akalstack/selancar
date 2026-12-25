#!/usr/bin/env python3
"""Fetches the lists of ads and trackers that come with the app, into Resources/Blocking/. Before a release.

Selancar fetches newer ones itself, see core/src/blocking.rs, which has the same addresses."""

import pathlib
import re
import sys
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent


def main():
    code = (ROOT / "core/src/blocking.rs").read_text()
    for name, address in re.findall(r'Source\s*{\s*file: "([^"]+)",\s*address:\s*"(https://[^"]+)"', code):
        with urllib.request.urlopen(urllib.request.Request(address, headers={"User-Agent": "Selancar"}), timeout=60) as answer:
            data = answer.read(10_000_001)
        file = ROOT / "Resources/Blocking" / name
        old = file.stat().st_size if file.exists() else 0
        if not data.startswith(b"[Adblock") or not data.endswith(b"\n") or len(data) > 10_000_000 or len(data) * 2 < old:
            sys.exit(f"{name}: this is not the list, or a broken one. Nothing was changed.")
        file.write_bytes(data)
        print(name, re.search(rb"! Version: (\d+)", data)[1].decode(), len(data) // 1000, "KB")


if __name__ == "__main__":
    main()
