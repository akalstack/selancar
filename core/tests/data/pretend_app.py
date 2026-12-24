#!/usr/bin/env python3
"""A made-up Grok Build, Antigravity or Muse Code. It speaks their protocols and uses no model of its own.

The file "mode" beside it says how it misbehaves: signed-out, too-old, foreign-tool (offers one of its own),
uses-own-tool (first asks, then runs it), hidden-tool (runs it without asking), slips (gets the names of our tools wrong
first), slips-and-asks (wants to be allowed that) or ends-early.
What it was asked for and how it was started is written into the file "log".
"""
import json, os, sys, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
NAME = os.path.basename(__file__)
FORM = {"grok": "selancar__", "agy": "mcp_selancar_", "muse": "mcp__selancar__"}[NAME]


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
    return os.environ.get("GROK_MODELS_BASE_URL") or os.environ.get("GOOGLE_GEMINI_BASE_URL")


def ask_model(tools):
    names = tools.names() + (["shell"] if mode() == "foreign-tool" else [])
    body = {"model": "check", "messages": [], "tools": [{"type": "function", "function": {"name": name}} for name in names]}
    post(service() + "/chat/completions", body)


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
            methods = [] if mode() == "signed-out" else ["cached_token"]
            if "XAI_API_KEY" in os.environ:
                methods.append("xai.api_key")
            if NAME == "agy":
                methods = ["oauth-personal", "gemini-api-key"]
            version = 0 if mode() == "too-old" else 1
            send({"id": number, "result": {"protocolVersion": version, "agentCapabilities": {"promptCapabilities": {"image": True}}, "authMethods": [{"id": m} for m in methods]}})
        elif method == "session/new":
            if NAME == "agy" and mode() == "signed-out" and not service():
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


if "--version" in sys.argv:
    print(NAME, "9.9.9")
else:
    log("started", {"arguments": sys.argv[1:], "keys": sorted(k for k in os.environ if k.endswith("_KEY"))})
    msp() if NAME == "muse" else acp()
