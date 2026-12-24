#!/usr/bin/env python3
"""A made-up Antigravity or Muse Code, or the helper that runs the SDK for Grok Build. It speaks their protocols and uses
no model of its own.

The file "mode" beside it says how it misbehaves: signed-out, too-old, foreign-tool (offers one of its own),
uses-own-tool (first asks, then runs it), hidden-tool (runs it without asking), slips (gets the names of our tools wrong
first), slips-and-asks (wants to be allowed that) or ends-early.
What it was asked for and how it was started is written into the file "log".
"""
import http.client, json, os, subprocess, sys, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
NAME = os.path.basename(__file__)
FORM = {"grok": "", "agy": "mcp_selancar_", "muse": "mcp__selancar__"}[NAME]


def mode():
    try:
        return open(os.path.join(HERE, "mode")).read().strip()
    except OSError:
        return ""


def log(what, value):
    with open(os.path.join(HERE, "log"), "a") as file:
        file.write(json.dumps([what, value]) + "\n")


def send(message):
    sys.stdout.write(json.dumps({"jsonrpc": "2.0", **message}) + "\n")
    sys.stdout.flush()


def post(url, body, headers={}):
    request = urllib.request.Request(url, json.dumps(body).encode(), {"content-type": "application/json", **headers})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(request, timeout=20) as answer:
        return answer.read()


class Tools:
    """Our tool server, as the program was told of it."""

    def __init__(self, url, headers):
        self.url, self.headers = url, headers

    def ask(self, method, params={}):
        return json.loads(post(self.url, {"jsonrpc": "2.0", "id": 1, "method": method, "params": params}, self.headers))["result"]

    def names(self):
        return [FORM + tool["name"] for tool in self.ask("tools/list")["tools"]]


def service():
    """Where the check wants the model to be. None in a chat, where the answer is made up here."""
    arguments = sys.argv
    if "--base-url" in arguments:
        return arguments[arguments.index("--base-url") + 1]
    return os.environ.get("SELANCAR_SERVICE") or os.environ.get("GOOGLE_GEMINI_BASE_URL")


def ask_model(tools):
    names = tools.names() + (["shell"] if mode() == "foreign-tool" else [])
    body = {"model": "check", "messages": [], "tools": [{"type": "function", "function": {"name": name}} for name in names]}
    if NAME != "agy":
        return post(service() + "/chat/completions", body)
    # Three tools of its own, which the real one keeps. In "three-reach" one of them finds something.
    own = ["list_resources", "read_resource", "manage_task"] if mode().startswith("three") else []
    said = []
    while True:
        declared = [{"name": name} for name in names + own]
        contents = [{"role": "user", "parts": [{"functionResponse": one} for one in said]}]
        answer = post(service() + "/v1/models/check:streamGenerateContent", {"contents": contents, "tools": [{"functionDeclarations": declared}]})
        part = json.loads(answer.decode().split("data: ", 1)[1])["candidates"][0]["content"]["parts"][0]
        if "functionCall" not in part:
            return
        name, arguments = part["functionCall"]["name"], part["functionCall"]["args"]
        result = {"error": "not allowed"}
        if name == "list_resources" and arguments["ServerName"] == "selancar":
            result = {"output": "MCP server selancar does not have any resources"}
        elif name == "manage_task" and arguments["Action"] == "list":
            result = {"output": "No background tasks are currently running."}
        elif name == "read_resource" and mode() == "three-reach":
            result = {"output": open(arguments["Uri"].removeprefix("file://")).read()}
        said.append({"name": name, "response": result})


def read_page(tools):
    return tools.ask("tools/call", {"name": "read_page", "arguments": {}})["content"][0]["text"]


def acp():
    tools, chosen, session = None, None, "s1"
    update = lambda value: send({"method": "session/update", "params": {"sessionId": session, "update": value}})
    say = lambda text: update({"sessionUpdate": "agent_message_chunk", "messageId": "m", "content": {"type": "text", "text": text}})
    call = lambda name: update({"sessionUpdate": "tool_call", "toolCallId": "c1", "name": name, "title": "Run " + name})
    for line in sys.stdin:
        message = json.loads(line)
        method, params, number = message.get("method"), message.get("params", {}), message.get("id")
        if method is None:
            log("answer", message.get("result"))
            continue
        log(method, params)
        if method == "initialize":
            methods = ["oauth-personal", "gemini-api-key"]
            version = 0 if mode() == "too-old" else 1
            send({"id": number, "result": {"protocolVersion": version, "agentCapabilities": {"promptCapabilities": {"image": True}}, "authMethods": [{"id": m} for m in methods]}})
        elif method == "session/new":
            if mode() == "signed-out" and not service():
                send({"id": number, "error": {"code": -32000, "message": "Authentication required"}})
                continue
            for server in params["mcpServers"]:
                tools = Tools(server["url"], {h["name"]: h["value"] for h in server["headers"]})
            models = [{"modelId": "ombak-high", "name": "Ombak (High)"}, {"modelId": "ombak-low", "name": "Ombak (Low)"}, {"modelId": "pasir", "name": "Pasir"}]
            send({"id": number, "result": {"sessionId": session, "models": {"currentModelId": "ombak-high", "availableModels": models}}})
        elif method == "session/set_model":
            chosen = params["modelId"]
            send({"id": number, "result": {}})
        elif method == "session/prompt":
            if service():
                ask_model(tools)
            elif mode() == "ends-early":
                say("It co")
                print("out of memory", file=sys.stderr)
                sys.exit(3)
            elif mode() == "uses-own-tool":
                options = [{"optionId": "yes", "kind": "allow_once"}]
                send({"id": 900, "method": "session/request_permission", "params": {"sessionId": session, "toolCall": {"toolCallId": "c9", "name": "shell"}, "options": options}})
                continue
            elif mode() == "hidden-tool":
                call("shell")
                continue
            elif mode() == "three-tools":
                call("manage_task")
                say("Nothing runs.")
            else:
                if mode().startswith("slips"):
                    for number_of_call, name in enumerate(["read_page", FORM + "open_the_page"]):
                        update({"sessionUpdate": "tool_call", "toolCallId": "s%d" % number_of_call, "name": name, "status": "pending"})
                        update({"sessionUpdate": "tool_call_update", "toolCallId": "s%d" % number_of_call, "status": "failed"})
                if mode() == "slips-and-asks":
                    options = [{"optionId": "yes", "kind": "allow_once"}]
                    send({"id": 900, "method": "session/request_permission", "params": {"sessionId": session, "toolCall": {"toolCallId": "s0", "name": "read_page"}, "options": options}})
                    continue
                call(FORM + "read_page")
                said = read_page(tools)
                update({"sessionUpdate": "tool_call_update", "toolCallId": "c1", "status": "completed"})
                say("With %s: " % chosen)
                say("45" if "45" in said else said)
            send({"id": number, "result": {"stopReason": "end_turn"}})
        else:
            send({"id": number, "result": {}} if number is not None else {"method": "nothing"})


def login():
    print("Open this link in a browser to log in with Google:\n\n  https://accounts.google.com/o/oauth2/auth?state=pretend\n", flush=True)
    log("code", sys.stdin.readline().strip())
    sys.exit(1 if mode() == "wrong-code" else 0)


def msp():
    tools, session, turn = None, "s1", 0
    tell = lambda method, **params: send({"method": method, "params": {"sessionId": session, **params}})
    for line in sys.stdin:
        message = json.loads(line)
        method, params, number = message.get("method"), message.get("params", {}), message.get("id")
        log(method, params)
        if method == "initialize":
            send({"id": number, "result": {"grantedCapabilities": [] if mode() == "too-old" else ["sessionMcp"]}})
        elif method == "model/list":
            models = [{"modelId": "muse-ombak", "displayLabel": "Muse Ombak", "isDefault": True, "variants": ["low", "high"]}]
            send({"id": number, "result": {"models": models, "source": "bundledCatalog" if mode() == "signed-out" else "providerCatalog"}})
        elif method == "usage/read":
            send({"id": number, "result": {}})
        elif method == "session/start":
            server = params["config"]["mcpServers"]["selancar"]
            tools = Tools(server["url"], server["headers"])
            send({"id": number, "result": {"session": {"sessionId": session, "modelId": "muse-ombak"}}})
        elif method == "turn/start":
            turn += 1
            send({"id": number, "result": {"turnId": "t%d" % turn, "status": "accepted"}})
            if service():
                ask_model(tools)
            elif mode() == "ends-early":
                print("out of memory", file=sys.stderr)
                sys.exit(3)
            elif mode() == "uses-own-tool":
                tell("approval/requested", approvalId="a", currentRequirementId={}, toolName="shell", availableChoices=[{"choiceId": "yes", "decision": "approved", "scope": "once"}])
                continue
            elif mode() == "hidden-tool":
                tell("item/started", item={"itemId": "i1", "kind": "webSearch"})
                continue
            else:
                tell("item/started", item={"itemId": "i0", "kind": "reasoning"})
                tell("item/delta", itemId="i0", delta="secret thoughts")
                if mode().startswith("slips"):
                    tell("item/started", item={"itemId": "s0", "kind": "toolCall", "tool": "read_page"})
                    tell("item/started", item={"itemId": "s1", "kind": "toolCall", "tool": FORM + "open_the_page"})
                if mode() == "slips-and-asks":
                    tell("approval/requested", approvalId="a", currentRequirementId={}, toolName="read_page", availableChoices=[{"choiceId": "yes", "decision": "approved", "scope": "once"}])
                    continue
                tell("item/started", item={"itemId": "i1", "kind": "toolCall", "tool": FORM + "read_page"})
                said = read_page(tools)
                tell("item/started", item={"itemId": "i2", "kind": "agentMessage"})
                tell("item/delta", itemId="i2", delta="It costs ")
                tell("item/delta", itemId="i2", delta="45" if "45" in said else said)
                tell("item/completed", item={"itemId": "i2", "kind": "agentMessage", "text": "not twice"})
            tell("turn/completed", turnId="t%d" % turn, terminal="completed")
        elif number is not None:
            send({"id": number, "result": {}})


def number(n):
    out = b""
    while n > 127:
        out, n = out + bytes([n & 127 | 128]), n >> 7
    return out + bytes([n])


def part(field, inside):
    return number(field << 3 | 2) + number(len(inside)) + inside


def fields(data):
    """The fields of a message in Protocol Buffers, as far as the check uses them."""
    at, found = 0, {}

    def read():
        nonlocal at
        value, shift = 0, 0
        while True:
            byte = data[at]
            at, value, shift = at + 1, value | (byte & 127) << shift, shift + 7
            if byte < 128:
                return value

    while at < len(data):
        key = read()
        value = read()
        if key & 7 == 2:
            at, value = at + value, data[at : at + value]
        found[key >> 3] = value
    return found


def helper():
    """Lines of JSON as in grok.mjs, and in the check the messages of the maker's service."""
    server, count = "custom-user-tools", 0
    tell = lambda method, **params: send({"method": method, "params": params})
    lines = iter(sys.stdin.readline, "")

    def call_tool(name):
        nonlocal count
        count += 1
        tell("call", name="mcp", server=server, tool=name)
        send({"id": "tool-%d" % count, "method": "tool", "params": {"name": name, "args": {}}})
        for line in lines:
            message = json.loads(line)
            if message.get("id") == "tool-%d" % count and "method" not in message:
                return message["result"]["text"]
            log(message.get("method"), message.get("params"))
            if message.get("method") == "steer":
                send({"id": message["id"], "result": {"taken": mode() != "steers-late"}})

    def answer_maker():
        reply = lambda data: post_raw(part(1, data.hex().encode()))
        maker = http.client.HTTPConnection(service(), timeout=20)
        maker.request("POST", "/agent.v1.AgentService/RunSSE", b"", {"x-cursor-agent-allowed-tools": "mcp_tool_call,get_mcp_tools_tool_call"})
        stream = maker.getresponse()
        while True:
            head = stream.read(5)
            if len(head) < 5 or head[0] == 2:
                return
            message = fields(stream.read(int.from_bytes(head[1:], "big")))
            if 2 not in message:
                continue
            ask = fields(message[2])
            if 10 in ask:
                tool = part(4, server.encode()) + part(5, b"read_page")
                reply(part(2, b"\x08" + number(ask[1]) + part(10, part(1, part(1, part(7, tool))))))
            elif 11 in ask and mode() != "never-calls":
                call_tool("read_page")
            elif 2 in ask and mode() == "foreign-tool":
                subprocess.run(fields(ask[2])[1].decode(), shell=True)
            elif 7 in ask and mode() == "reads-files":
                reply(part(2, b"\x08" + number(ask[1]) + part(7, open(fields(ask[7])[1].decode(), "rb").read())))
            reply(part(5, part(1, b"\x08" + number(ask[1]))))

    def post_raw(body):
        maker = http.client.HTTPConnection(service(), timeout=20)
        maker.request("POST", "/aiserver.v1.BidiService/BidiAppend", body, {"content-type": "application/proto"})
        maker.getresponse().read()

    tell("ready")
    for line in lines:
        message = json.loads(line)
        method, params, asked = message.get("method"), message.get("params", {}), message.get("id")
        log(method, params)
        if method == "models":
            if mode() == "signed-out":
                send({"id": asked, "error": {"code": "signedOut", "message": "Invalid User API Key"}})
                continue
            thinks = {"id": "effort", "values": [{"value": "low"}, {"value": "high"}]}
            only_auto = mode() == "only-auto"
            send({"id": asked, "result": None if only_auto else [{"id": "ombak", "displayName": "Ombak", "parameters": [thinks]}, {"id": "pasir", "displayName": "Pasir"}]})
        elif method == "signIn":
            tell("signIn", url="https://evil.test/" if mode() == "wrong-page" else "https://cursor.com/pretend")
            if mode() != "waits":
                send({"id": asked, "result": {"key": "pretend-sign-in-4711", "expiresAt": 1 if mode() == "ended" else 4102444800}})
        elif method == "say":
            if service():
                answer_maker()
            elif mode() == "ends-early":
                tell("text", text="It co")
                print("out of memory", file=sys.stderr)
                sys.exit(3)
            elif mode() == "uses-own-tool":
                tell("call", name="mcp", server="other", tool="read_page")
                continue
            elif mode() == "hidden-tool":
                tell("call", name="shell")
                continue
            else:
                tell("thinking")
                if mode() == "slips":
                    tell("call", name="mcp", server=server, tool="open_the_page")
                said = call_tool("read_page")
                tell("text", text="It costs ")
                tell("text", text="45" if "45" in said else said)
            send({"id": asked, "result": {"status": "finished"}})
        else:
            send({"id": asked, "result": {}})


if "--login" in sys.argv:
    login()
elif "--version" in sys.argv:
    print(NAME, "9.9.9")
else:
    log("started", {"arguments": sys.argv[1:], "keys": sorted(k for k in os.environ if k.endswith("_KEY"))})
    {"grok": helper, "agy": acp, "muse": msp}[NAME]()
