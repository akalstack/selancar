#!/usr/bin/python3
"""A made-up helper program for extensions. It sends back what it hears, and who started it.

  helper.py --install <home>  puts it where apps put theirs for Chrome
"""
import json
import os
import shutil
import struct
import sys

EXTENSION = "iklkbockfjgkdkgophmofdnddbledbaf"


def install(home):
    folder = os.path.join(home, "Library/Application Support/Google/Chrome/NativeMessagingHosts")
    os.makedirs(folder)
    # macOS lets the program an app starts read nothing on another disk.
    program = shutil.copy(os.path.abspath(__file__), folder)
    # The second one is for another extension, so ours may not start it.
    for name, extension in (("helper", EXTENSION), ("others", "a" * 32)):
        manifest = {
            "name": "example.selancar." + name, "description": "Made up", "path": program, "type": "stdio",
            "allowed_origins": ["chrome-extension://%s/" % extension],
        }
        with open(os.path.join(folder, manifest["name"] + ".json"), "w") as file:
            json.dump(manifest, file)


def main():
    if sys.argv[1:2] == ["--install"]:
        return install(sys.argv[2])
    length = sys.stdin.buffer.read(4)
    if len(length) < 4:
        return
    message = json.loads(sys.stdin.buffer.read(struct.unpack("=I", length)[0]))
    answer = json.dumps({"heard": message, "from": sys.argv[1]}).encode()
    sys.stdout.buffer.write(struct.pack("=I", len(answer)) + answer)
    sys.stdout.buffer.flush()


main()
