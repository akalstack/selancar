#!/usr/bin/env python3
"""The real Claude Code with a pretend model, for scripts/check-engine.sh: it works in Selancar as it would for a person,
and uses no plan, no key and nothing of the person's own settings.

    pretend_claude.py <folder> <port> <address of the demo pages>

The check writes <folder>/claude.json with the program and the home folder it connected. What Claude Code says goes to
<folder>/claude.log."""
import json, os, re, subprocess, sys, threading, time
from http.server import BaseHTTPRequestHandler

from quick import QuickServer

folder, port, pages = sys.argv[1], int(sys.argv[2]), sys.argv[3]
parent = os.getppid()


def results(messages):
    """What the tools answered so far, in their order."""
    found = []
    for message in messages:
        if message["role"] == "user" and isinstance(message["content"], list):
            for part in message["content"]:
                if part.get("type") == "tool_result":
                    said = part.get("content") or ""
                    found.append(said if isinstance(said, str) else " ".join(p.get("text", "") for p in said))
    return found


def number(text, label):
    found = re.search(r"\[(\d+)\][^\n]*" + label, text)
    return int(found[1]) if found else 0


def answer(asked):
    """The next step: open the form, read it, type a name, press Save, and say so."""
    names = [t["name"] for t in asked.get("tools", [])]
    if "mcp__selancar__open_page" not in names:
        return ("ToolSearch", {"query": "select:mcp__selancar__open_page,mcp__selancar__read_page,mcp__selancar__type_text,mcp__selancar__click"}) \
            if "ToolSearch" in names and len(results(asked["messages"])) < 2 else "Fine."
    said = [r for r in results(asked["messages"]) if "<functions>" not in r and "tool_reference" not in r and r.strip()]
    page = next((r for r in reversed(said) if "[1]" in r), "")
    steps = [("open_page", {"url": f"{pages}/replay/form"}), ("read_page", {}),
             ("type_text", {"element": number(page, "Name"), "text": "Made Up"}), ("click", {"element": number(page, "Save")})]
    if len(said) < len(steps):
        name, arguments = steps[len(said)]
        return "mcp__selancar__" + name, arguments
    return "The name is saved."


class Model(BaseHTTPRequestHandler):
    def log_message(self, *_): pass

    def do_GET(self):
        self.send_response(200); self.end_headers(); self.wfile.write(b"{}")

    do_HEAD = do_GET

    def do_POST(self):
        asked = json.loads(self.rfile.read(int(self.headers["Content-Length"] or 0)) or b"{}")
        if "messages" not in asked or "count_tokens" in self.path:
            return self.whole({"input_tokens": 10})
        next = answer(asked)
        block = {"type": "text", "text": ""} if isinstance(next, str) else {"type": "tool_use", "id": f"toolu_{time.time_ns()}", "name": next[0], "input": {}}
        reason = "end_turn" if isinstance(next, str) else "tool_use"
        message = {"id": f"msg_{time.time_ns()}", "type": "message", "role": "assistant", "model": asked["model"], "content": [],
                   "stop_reason": None, "stop_sequence": None, "usage": {"input_tokens": 10, "output_tokens": 1}}
        if not asked.get("stream"):
            block.update({"text": next} if isinstance(next, str) else {"input": next[1]})
            return self.whole({**message, "content": [block], "stop_reason": reason})
        delta = {"type": "text_delta", "text": next} if isinstance(next, str) else {"type": "input_json_delta", "partial_json": json.dumps(next[1])}
        self.send_response(200); self.send_header("Content-Type", "text/event-stream"); self.end_headers()
        for event in [{"type": "message_start", "message": message}, {"type": "content_block_start", "index": 0, "content_block": block},
                      {"type": "content_block_delta", "index": 0, "delta": delta}, {"type": "content_block_stop", "index": 0},
                      {"type": "message_delta", "delta": {"stop_reason": reason, "stop_sequence": None}, "usage": {"output_tokens": 5}},
                      {"type": "message_stop"}]:
            self.wfile.write(f"event: {event['type']}\ndata: {json.dumps(event)}\n\n".encode())

    def whole(self, said):
        data = json.dumps(said).encode()
        self.send_response(200); self.send_header("Content-Type", "application/json"); self.send_header("Content-Length", str(len(data))); self.end_headers()
        self.wfile.write(data)


threading.Thread(target=QuickServer(("127.0.0.1", port), Model).serve_forever, daemon=True).start()
place = os.path.join(folder, "claude.json")
while not os.path.exists(place):
    if os.getppid() != parent: sys.exit()
    time.sleep(0.1)
with open(place) as file:
    start = json.load(file)
# Nothing of the shell this runs in: it may belong to somebody's real Claude Code.
clean = {"HOME": start["home"], "CLAUDE_CONFIG_DIR": start["home"], "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "TMPDIR": os.environ.get("TMPDIR", "/tmp"), "TERM": "dumb",
         "ANTHROPIC_BASE_URL": f"http://127.0.0.1:{port}", "ANTHROPIC_API_KEY": "made-up", "DISABLE_AUTOUPDATER": "1",
         "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1", "DISABLE_TELEMETRY": "1", "DISABLE_ERROR_REPORTING": "1"}
done = subprocess.run([start["program"], "-p", "Save the name Made Up in the form in Selancar.", "--allowedTools", "mcp__selancar"],
                      env=clean, cwd=start["home"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=150)
with open(os.path.join(folder, "claude.tmp"), "w") as log:
    log.write(done.stdout)
os.rename(os.path.join(folder, "claude.tmp"), os.path.join(folder, "claude.log"))
while os.getppid() == parent:
    time.sleep(0.5)
