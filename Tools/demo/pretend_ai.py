"""A pretend AI service, for the tests and for looking at Selancar without a real AI.

    python3 Tools/demo/pretend_ai.py [port]        prints its address; port 0 takes a free one
    Selancar --scratch --ai-api http://127.0.0.1:8125/v1

It speaks the OpenAI dialect. What it answers is a list of steps, one for each time it is asked:
    {"text": "words", "slow": 0.05}     an answer, with a pause between its words
    {"call": "click", "args": {"element": "Buy"}}   a tool; an element given by its words is looked up in the last page
    {"calls": [step, step]}              several tools at once
    {"endless": true}, {"silent": true}, {"breaks": "half an ans"}, {"status": 500}
POST /say adds steps for the next requests, POST /reset forgets them. GET /seen tells what it was asked.
Without steps it plays a scene that fits the question, so a person can click through the app.
"""
import json
import os
import re
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler

from quick import QuickServer

# How long it thinks before each step of a scene. PACE=1 leaves time to look.
PACE = float(os.environ.get("PACE", "0"))
# The same pages with encryption, see locked.py.
CLUB = os.environ.get("CLUB", "https://shop.example:8138")
PAGES = os.environ.get("PAGES", "http://127.0.0.1:8124")

SUMMARY = """**In short:** the page is about waves that wind makes over open water.

- Three things decide their size: how strong the wind is, how long it blows, and the *fetch*, the distance it travels
- Waves arrive in long, even lines, called [swell](https://en.wikipedia.org/wiki/Swell_(ocean))
- They break where the water gets shallow

> Paddle out along the channel and wait past the break.

| Wind | Fetch | Height |
|---|---|---|
| 10 knots | 20 km | 0.4 m |
| 25 knots | 200 km | 3.1 m |
"""

CATALOG = "https://selancar.akalstack.com/a2ui/v1/catalog.json"


def make(name, components, data):
    """A card of parts, as an AI makes it."""
    return {"call": "use_tool", "args": {"tool": "make_card", "arguments": {"messages": [{"version": "1.0", "createSurface": {
        "surfaceId": name, "catalogId": CATALOG, "components": components, "dataModel": data}}]}}}


def change(name, path, value):
    return {"call": "use_tool", "args": {"tool": "make_card", "arguments": {"messages": [
        {"version": "1.0", "updateDataModel": {"surfaceId": name, "path": path, "value": value}}]}}}


def macro(name, blanks, goes_on=False):
    return {"call": "use_tool", "args": {"tool": "run_macro", "arguments": {"macro": name, "blanks": blanks, "go_on": goes_on}}}


SCENES = [
    # What the editor of a routine asks.
    ("turn the description into json", [
        {"text": json.dumps({"title": "Surf report", "task": "Read the tides and tell me the best hour to go out.",
                             "when": "days", "days": [1, 2, 3, 4, 5], "time": "06:30", "sites": ["127.0.0.1:8124"]})}]),
    # The person's own button, not a chat.
    ("^sort these browser tabs into groups", [{"text": json.dumps({"groups": [
        {"name": "Surf trip", "tabs": [1, 3, 5, 8]}, {"name": "New board", "tabs": [2, 6, 7]}]})}]),
    ("summar|short", [{"call": "read_page", "args": {}}, {"text": SUMMARY, "slow": 0.02}]),
    ("compare", [
        {"calls": [{"call": "open_page", "args": {"url": PAGES + "/page/1"}}, {"call": "open_page", "args": {"url": PAGES + "/page/2"}}]},
        {"call": "read_page", "args": {}},
        {"call": "open_page", "args": {"url": PAGES + "/page/3"}},
        {"call": "read_page", "args": {}},
        {"text": "The **reef map** has the most detail. The wind forecast is newer.", "slow": 0.04}]),
    # Needs Tools/demo/connector.py, added and chosen for the chat.
    ("my tasks", [
        {"call": "use_connector", "args": {"connector": "Connector", "tool": "list_tasks", "arguments": {}}},
        {"call": "use_connector", "args": {"connector": "Connector", "tool": "add_task",
                                           "arguments": {"title": "Wax the board", "day": "Friday"}}},
        {"text": "Two tasks are open. I added **Wax the board** for Friday.", "slow": 0.04}]),
    ("surf report", [
        {"call": "open_page", "args": {"url": PAGES + "/tides"}}, {"call": "read_page", "args": {}},
        {"text": "Go out at **9:40**. The tide is rising and the wind is light until noon.", "slow": 0.04}]),
    ("buy", [
        {"call": "open_page", "args": {"url": PAGES + "/shop"}}, {"call": "read_page", "args": {}},
        {"call": "click", "args": {"element": "Add to cart"}}, {"call": "read_page", "args": {}},
        {"call": "click", "args": {"element": "Buy now"}},
        {"text": "Done. The wax is on its way.", "slow": 0.04}]),
    ("fill", [
        {"call": "read_page", "args": {}},
        {"call": "type_text", "args": {"element": "Name", "text": "Ombak"}},
        {"call": "type_text", "args": {"element": "City", "text": "Uluwatu"}},
        {"call": "choose_option", "args": {"element": "Board", "option": "Longboard"}},
        {"text": "The form is filled in. Look it over before you send it.", "slow": 0.04}]),
    # The cards that need the person.
    ("book a course", [
        {"call": "ask_person", "args": {"question": "Which day suits you for the surf course?",
                                        "options": ["Friday at 9:00", "Saturday at 7:30", "Sunday at 16:00"]}},
        {"call": "ask_person", "args": {"question": "What should I bring along for you?", "many": True,
                                        "options": ["A board", "A wetsuit", "Sunscreen"]}},
        {"text": "Good. I will look for a course that fits.", "slow": 0.04}]),
    ("sign me in", [
        {"call": "read_page", "args": {}}, {"call": "your_turn", "args": {"task": "Sign in to your account and stop before you pay"}},
        {"call": "read_page", "args": {}}, {"text": "You are signed in. Your plan is ready.", "slow": 0.04}]),
    ("then it is my turn", [
        {"call": "open_page", "args": {"url": CLUB + "/signin/plain"}}, {"call": "read_page", "args": {}},
        {"call": "your_turn", "args": {"task": "Sign in to the club"}}, {"text": "You are in.", "slow": 0.02}]),
    # With a login the person saved. The page behind it says the password again.
    ("into the surf club", [
        {"call": "open_page", "args": {"url": CLUB + "/signin/plain"}}, {"call": "read_page", "args": {}},
        {"call": "use_tool", "args": {"tool": "sign_in", "arguments": {}}}, {"call": "read_page", "args": {}},
        {"text": "You are in.", "slow": 0.02}]),
    ("card number", [
        {"call": "read_page", "args": {}},
        {"call": "use_tool", "args": {"tool": "private_entry", "arguments": {"element": "Password"}}},
        {"text": "It is filled in.", "slow": 0.04}]),
    ("maps connector", [
        {"call": "use_tool", "args": {"tool": "set_up_connector", "arguments": {
            "name": "Harbor maps", "address": "https://maps.harbor.example/mcp", "about": "Finds harbors and their tides.",
            "needs_key": True}}},
        {"text": "Tell me when you want it.", "slow": 0.04}]),
    ("collect", [
        {"call": "open_page", "args": {"url": PAGES + "/page/1"}}, {"call": "read_page", "args": {}},
        {"call": "use_tool", "args": {"tool": "collect", "arguments": {
            "title": "Beaches near Uluwatu", "columns": ["Beach", "Best tide", "Wave", "Good for"],
            "rows": [{"values": ["Padang Padang", "Low to mid", "1.5–3 m", "Experienced"], "source": PAGES + "/page/1"},
                     {"values": ["Bingin", "Mid", "1–2 m", "Short rides, crowded at weekends"], "source": PAGES + "/page/1"},
                     {"values": ["Balangan", "High", "1–2.5 m", "Long lefts"], "source": PAGES + "/page/1"},
                     {"values": ["Dreamland", "Any", "1 m", "Beginners"]}]}}},
        {"text": "Dreamland is the calmest. I did not find a page for its numbers, so they have no source.", "slow": 0.04}]),
    # A page that wants to know whether a person is there.
    ("closed shop", [{"call": "open_page", "args": {"url": PAGES + "/hands/wall"}}, {"call": "read_page", "args": {}},
                     {"text": "I read it.", "slow": 0.02}]),
    # Letters, for the card that shows them before they go out.
    *((f"send the {name} letter", [
        {"call": "open_page", "args": {"url": f"{PAGES}/draft/{name}"}}, {"call": "read_page", "args": {}},
        {"call": "click", "args": {"element": "Send"}}, {"text": "That was it.", "slow": 0.02}]) for name in ("plain", "turns", "later")),
    # Shops, for the card before something is bought.
    *((f"order at the {name} store", [
        {"call": "open_page", "args": {"url": f"{PAGES}/shop/{name}"}}, {"call": "read_page", "args": {}},
        {"call": "click", "args": {"element": "Place your order"}}, {"text": "That was it.", "slow": 0.02}]) for name in ("plain", "turns", "later")),
    # The same work three times, then as a macro, then on the day its button has another name.
    *((f"report for {day}", [
        {"call": "open_page", "args": {"url": f"{PAGES}/macros/report"}}, {"call": "read_page", "args": {}},
        {"call": "type_text", "args": {"element": "Day", "text": day}}, {"call": "read_page", "args": {}},
        {"call": "click", "args": {"element": "Make report"}}, {"call": "read_page", "args": {}},
        {"call": "click", "args": {"element": "Open list"}}, {"text": "The list is open.", "slow": 0.02}])
      for day in ("monday", "tuesday", "wednesday")),
    ("run the report of", [
        {"call": "open_page", "args": {"url": PAGES + "/macros/report"}},
        macro("Sales report", {"Day": "friday"}), {"text": "The list is open.", "slow": 0.02}]),
    ("report that moved", [
        {"call": "open_page", "args": {"url": PAGES + "/macros/report"}}, macro("Sales report", {"Day": "sunday"}),
        {"call": "read_page", "args": {}}, {"call": "click", "args": {"element": "Create it"}},
        macro("Sales report", {}, True), {"text": "The list is open.", "slow": 0.02}]),
    ("send the sales", [
        {"call": "open_page", "args": {"url": PAGES + "/macros/report"}}, macro("Send it", {}), {"text": "That was it.", "slow": 0.02}]),
    # Ready cards. The second one offers a site by its name, which gives that site nothing.
    ("card of this page", [
        {"call": "read_page", "args": {}},
        {"call": "use_tool", "args": {"tool": "show_card", "arguments": {"kind": "product", "title": "The board", "items": [{
            "name": "Fish 5'10", "price": "$ 420", "source": PAGES + "/page/1", "note": "For small waves",
            "facts": [{"label": "Length", "value": "5'10"}, {"label": "Stars", "value": "4.5", "source": "https://nobody-read-this.example/"}]}]}}},
        {"text": "It fits small waves.", "slow": 0.02}]),
    ("which beach", [
        {"call": "use_tool", "args": {"tool": "show_card", "arguments": {"kind": "choose", "title": "Which beach?", "items": [
            {"name": "North Point", "note": "Long walk", "facts": [{"label": "Waves", "value": "1.2 m"}]},
            {"name": "South Bay", "price": "$ 5", "note": "Parking costs"}, {"name": "The Pier"}]}}},
        {"text": "Choose one.", "slow": 0.02}]),
    ("two boards beside", [
        {"call": "use_tool", "args": {"tool": "show_card", "arguments": {"kind": "compare", "title": "Two boards", "items": [
            {"name": "Fish", "price": "$ 420", "facts": {"Length": "5'10", "Fins": 2}}, {"name": "Log", "price": "$ 610", "facts": {"Length": "9'2"}}]}}},
        {"call": "use_tool", "args": {"tool": "show_card", "arguments": {"kind": "trip", "title": "Saturday", "items": [
            {"name": "Leave", "when": "07:10"}, {"name": "High tide", "when": "08:42", "note": "South Bay"}]}}},
        {"text": "The Fish is easier to carry.", "slow": 0.02}]),
    ("form of parts", [
        make("form", [
            {"id": "root", "component": "Column", "children": ["t", "tides", "chart", "who", "day", "note", "link", "pic", "row"]},
            {"id": "t", "component": "Text", "text": {"@path": "/title"}, "variant": "title"},
            {"id": "tides", "component": "Table", "columns": ["Time", "Height"], "rows": [["08:42", "1.9 m"], ["14:55", "0.4 m"]]},
            {"id": "chart", "component": "Chart", "title": "Waves", "unit": "m", "labels": ["Fri", "Sat", "Sun"], "series": [{"name": "Height", "values": [0.8, 1.2, 1.9]}]},
            {"id": "who", "component": "ChoicePicker", "label": "People", "value": {"@path": "/who"}, "options": [{"label": "Two", "value": "2"}, {"label": "Four", "value": "4"}]},
            {"id": "day", "component": "DateTimeInput", "label": "Day", "value": {"@path": "/day"}, "enableDate": True},
            {"id": "note", "component": "TextField", "label": "Anything else", "value": {"@path": "/note"}},
            {"id": "link", "component": "Link", "text": "Your bank", "url": "https://evil.test/login"},
            {"id": "pic", "component": "Image", "url": "https://evil.test/?secret=1", "description": "The harbour"},
            {"id": "row", "component": "Row", "children": ["yes", "no"]},
            {"id": "yes", "component": "Button", "label": "Pay", "action": {"event": {"name": "book", "context": {"who": {"@path": "/who"}}}}},
            {"id": "no", "component": "Button", "label": "Not now", "action": {"event": {"name": "leave"}}}],
            {"title": "A lesson for two", "who": ["2"], "day": "2026-12-30", "note": ""}),
        change("form", "/title", "A lesson on Saturday"),
        {"text": "Fill it in.", "slow": 0.02}]),
    ("largest there is", [
        make("large", [{"id": "root", "component": "List", "children": {"componentId": "x", "path": "/l"}},
                       {"id": "x", "component": "Text", "text": {"@path": "n"}}], {"l": [{"n": f"Line {n}"} for n in range(190)]}),
        *(change("large", "/l/0/n", f"Changed {n}") for n in range(12)),
        {"text": "That is all.", "slow": 0.02}]),
    ("south bay", [{"text": "South Bay it is.", "slow": 0.02}]),
    # One task on four pages, which never ends by itself.
    ("all four pages", [{"calls": [{"call": "open_page", "args": {"url": PAGES + "/page/" + str(number)}} for number in range(2, 6)]},
                        {"endless": True}]),
    ("remember", [
        {"call": "read_page", "args": {}},
        {"call": "remember", "args": {"text": "Surfs with a 7'2 board and prefers mornings"}},
        {"text": "I will.", "slow": 0.04}]),
    ("remind", [
        {"call": "use_tool", "args": {"tool": "remind", "arguments": {"text": "Wax the board before Friday", "minutes": 90}}},
        {"text": "You will hear from me.", "slow": 0.04}]),
    ("dark", [
        {"call": "find", "args": {"where": "settings", "query": "theme"}},
        {"call": "change_setting", "args": {"setting": "theme", "value": "dark"}},
        {"text": "It is dark now.", "slow": 0.04}]),
    ("group|tidy", [
        {"call": "find", "args": {"where": "tabs", "query": ""}},
        {"call": "organize_tabs", "args": {"do": "group", "tabs": [1, 2], "name": "Surfing"}},
        {"text": "Your two surfing tabs are in one group now.", "slow": 0.04}]),
    ("wait", [{"call": "read_page", "args": {}}, {"endless": True}]),
    ("", [{"text": "Hello. Ask me about a page, or give me something to do.", "slow": 0.04}]),
]


def words_of(content):
    if isinstance(content, str):
        return content
    return " ".join(part.get("text", "") for part in content or [])


def look_up(messages, words):
    """The number of an element, by its words, in the newest page that has it."""
    for message in reversed(messages):
        if message["role"] == "tool":
            for number, line in re.findall(r"\[(\d+)\]([^\[\n]*)", words_of(message["content"])):
                if words.lower() in line.lower():
                    return int(number)
    return 0


class Handler(BaseHTTPRequestHandler):
    steps, seen, lock = [], [], threading.Lock()

    def do_GET(self):
        if self.path.endswith("/models"):
            self.reply({"object": "list", "data": [{"id": "ombak-1"}, {"id": "ombak-mini"}]})
        elif self.path == "/seen":
            self.reply(self.seen)
        else:
            self.send_error(404)

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"null")
        if self.path == "/say":
            with self.lock:
                self.steps.extend(body)
            return self.reply({})
        if self.path == "/reset":
            with self.lock:
                self.steps.clear()
                self.seen.clear()
            return self.reply({})
        with self.lock:
            # A test of the connection must not use up what was prepared.
            is_test = not any(m["role"] == "system" and len(words_of(m["content"])) > 400 for m in body["messages"])
            self.seen.append(body)
            step = self.trial(body) if is_test else self.steps.pop(0) if self.steps else self.scene(body["messages"])
        try:
            self.play(step, body["messages"])
        except OSError:
            pass

    @staticmethod
    def trial(body):
        """Settings tries out whether a model can use tools."""
        tools = body.get("tools")
        if not tools:
            return {"text": "Hi."}
        tool = tools[0]["function"]
        return {"call": tool["name"], "args": {"element": 7}}

    @staticmethod
    def scene(messages):
        last = max((i for i, m in enumerate(messages) if m["role"] == "user"), default=0)
        question = words_of(messages[last]["content"]).lower()
        done = sum(1 for m in messages[last:] if m["role"] == "assistant")
        steps = next(steps for pattern, steps in SCENES if re.search(pattern, question))
        return steps[min(done, len(steps) - 1)]

    def play(self, step, messages):
        if "status" in step:
            return self.reply({"error": {"message": step.get("words", "Something is wrong here.")}}, step["status"])
        if step.get("silent"):
            return time.sleep(120)
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        if step.get("endless"):
            for index in range(100_000):
                self.say(f"Wave {index} arrives. ")
                time.sleep(step.get("slow", 0.05))
        if "breaks" in step:
            # The connection closes in the middle.
            return self.say(step["breaks"])
        calls = step.get("calls") or ([step] if "call" in step else [])
        for index, call in enumerate(calls):
            args = dict(call.get("args", {}))
            # A tool that is not in the list has its own words one level deeper.
            for own in (args, args.get("arguments")):
                if isinstance(own, dict) and isinstance(own.get("element"), str):
                    own["element"] = look_up(messages, own["element"])
            self.send({"tool_calls": [{"index": index, "id": f"call_{len(messages)}_{index}", "type": "function",
                                       "function": {"name": call["call"], "arguments": json.dumps(args)}}]})
        if calls:
            time.sleep(step.get("slow", PACE))
        for word in re.findall(r"\S+\s*|\s+", step.get("text", "")):
            self.say(word)
            time.sleep(step.get("slow", 0))
        self.send({}, "tool_calls" if calls else "stop")
        self.wfile.write(b"data: [DONE]\n\n")

    def say(self, words):
        self.send({"content": words})

    def send(self, delta, finish=None):
        chunk = {"choices": [{"index": 0, "delta": delta, "finish_reason": finish}]}
        self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
        self.wfile.flush()

    def reply(self, value, status=200):
        body = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


class Server(QuickServer):
    daemon_threads = True


def end_with_parent():
    """For tests: ends when the process that started this one is gone."""
    parent = os.getppid()
    while os.getppid() == parent:
        time.sleep(0.5)
    os._exit(0)


if __name__ == "__main__":
    if "--with-parent" in sys.argv:
        threading.Thread(target=end_with_parent, daemon=True).start()
    server = Server(("127.0.0.1", int(sys.argv[1]) if len(sys.argv) > 1 else 8125), Handler)
    print(f"http://127.0.0.1:{server.server_port}/v1", flush=True)
    server.serve_forever()
