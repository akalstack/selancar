#!/usr/bin/env python3
"""Looks into a network log of Chromium for names that were looked up here instead of by the proxy.
Usage: leaks.py <log> <end of the names>. Fails when there is one.

Every page's name is also asked for in what Chromium remembers, to judge how quick the network is. That never leaves the
browser. Only a job goes to macOS or to a server."""
import json
import sys

text = open(sys.argv[1]).read().rstrip()
# Without its end, when the browser was stopped.
all = json.loads(text if text.endswith("}") and "]" in text[-20:] else text.rstrip(",") + "]}")
kinds = {number: name for name, number in all["constants"]["logEventTypes"].items()}
found = set()
for event in all["events"]:
    kind = kinds.get(event["type"], "")
    if kind.startswith(("HOST_RESOLVER_MANAGER_JOB", "HOST_RESOLVER_SYSTEM_TASK", "DNS_TRANSACTION")) and sys.argv[2] in json.dumps(event.get("params", {})):
        found.add(f"{kind} {json.dumps(event['params'])[:160]}")
print("\n".join(sorted(found)) or "No name was looked up around the proxy.")
sys.exit(bool(found))
