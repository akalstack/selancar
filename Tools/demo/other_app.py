#!/usr/bin/env python3
"""A pretend AI app that works in Selancar, for scripts/check-engine.sh. It thinks nothing: it takes a fixed way over the
demo pages through the small program in the bundle, as Claude Code would.

    other_app.py <folder> <address of the demo pages>

The check writes the command into <folder>/outside.json once the app was connected, and reads what came of each step from
<folder>/outside.log."""
import json, os, re, subprocess, sys, time

folder, pages = sys.argv[1:]
parent = os.getppid()


def wait_for(name):
    while not os.path.exists(os.path.join(folder, name)):
        if os.getppid() != parent:
            sys.exit()
        time.sleep(0.1)


class App:
    def __init__(self, command):
        self.program = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        self.last = 0

    def ask(self, method, **params):
        self.last += 1
        print(json.dumps({"jsonrpc": "2.0", "id": self.last, "method": method, "params": params}), file=self.program.stdin, flush=True)
        for line in self.program.stdout:
            said = json.loads(line)
            if said.get("id") == self.last:
                return said.get("result") or said.get("error")
        return {"content": [{"type": "text", "text": "the program ended"}], "isError": True}

    def use(self, step, tool, **arguments):
        start = time.time()
        result = self.ask("tools/call", name=tool, arguments=arguments)
        parts = result.get("content", [{}])
        text = " ".join(p.get("text", f"[{p.get('type')} {len(p.get('data', ''))}]") for p in parts)
        note(step=step, text=text, failed=bool(result.get("isError")), seconds=round(time.time() - start, 2))
        return text


def note(**what):
    with open(os.path.join(folder, "outside.log"), "a") as log:
        print(json.dumps(what), file=log)


def number(text, label):
    """Of the part of the page with these words."""
    line = next((l for l in text.splitlines() if label in l and re.search(r"\[\d+\]", l)), "")
    found = re.search(r"\[(\d+)\]", line)
    return int(found[1]) if found else 0


wait_for("outside.json")
with open(os.path.join(folder, "outside.json")) as file:
    command = json.load(file)
app = App(command)
note(step="hello", text=app.ask("initialize", protocolVersion="2025-06-18")["serverInfo"]["name"], failed=False)
tools = app.ask("tools/list")
note(step="tools", text=" ".join(t["name"] for t in tools["tools"]), failed=False, size=len(json.dumps(tools)))
app.use("open", "open_page", url=f"{pages}/form")
page = app.use("read", "read_page")
app.use("fill", "type_text", element=number(page, "Name"), text="Made Up")
app.use("password", "type_text", element=number(page, "Password"), text="guess")
app.use("tabs", "list_tabs")
app.use("no", "click", element=number(page, "Send"))
app.use("yes", "click", element=number(page, "Send"))
app.use("picture", "take_picture")
app.use("mail", "open_page", url=f"{pages}/mail")
app.use("stopped", "click", element=number(app.use("letter", "read_page"), "Delete all"))
app.use("held", "read_page")
wait_for("outside.go")
app.use("again", "read_page")
note(step="end", text="", failed=False)
app.program.stdin.close()
wait_for("never")
