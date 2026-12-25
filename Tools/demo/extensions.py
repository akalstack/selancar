#!/usr/bin/env python3
"""Made-up extensions for the checks of the panel, the toolbar and of who controls a page. Nothing in them is from a real one.

  extensions.py <folder>

notes, sketch   a panel for every tab
single          a panel for the one tab it is pressed in
driver          controls the page in view with the debugger, and tries everything it must not reach
groups          puts tabs into a group, and changes it
many/00 to 29   nothing but a button
Each one says in the title of its button what it did last."""
import json, os, sys

SAY = "const say = text => chrome.action.setTitle({ title: text });\n"
KEEP = """
let loads = 0, last = '';
chrome.runtime.onMessage.addListener(message => {
  if (message === 'loaded') loads++; else last = message;
  say('loads ' + loads + ' ' + last);
});
"""
PANEL = """<!doctype html><title>%s</title><style>:root{color-scheme:light dark}body{font:14px system-ui;margin:16px}</style>
<h3>%s</h3><textarea id="text" rows="6" style="width:90%%"></textarea><script src="panel.js"></script>"""
# It types into itself, as nobody can press keys in a check behind a locked screen.
PANEL_JS = """const text = document.getElementById('text');
chrome.runtime.sendMessage('loaded');
text.value = 'typed once';
document.addEventListener('visibilitychange', () => chrome.runtime.sendMessage(document.visibilityState + ' ' + text.value));
"""


def panel(name):
    return {
        "manifest": {
            "name": name, "permissions": ["sidePanel"], "side_panel": {"default_path": "panel.html"},
        },
        "background.js": SAY + "chrome.sidePanel.setPanelBehavior({ openPanelOnActionClick: true });" + KEEP + "say('ready');",
        "panel.html": PANEL % (name, name),
        "panel.js": PANEL_JS,
    }


SINGLE = SAY + """
chrome.sidePanel.setOptions({ enabled: false });
chrome.action.onClicked.addListener(tab => {
  chrome.sidePanel.setOptions({ tabId: tab.id, path: 'panel.html', enabled: true });
  chrome.sidePanel.open({ tabId: tab.id }).catch(error => say(String(error)));
});
""" + KEEP + "say('ready');"

DRIVER = SAY + """
const send = (target, method, params) => chrome.debugger.sendCommand(target, method, params);
const attempt = async (name, work) => { try { return [name, await work()] } catch (error) { return [name, 'no: ' + error.message] } };
let ended = '';
chrome.debugger.onDetach.addListener((source, reason) => { ended = reason; say(JSON.stringify({ ended })) });
chrome.action.onClicked.addListener(async tab => {
  const target = { tabId: tab.id }, seen = {};
  const note = ([name, value]) => { seen[name] = value };
  note(await attempt('attach', async () => { await chrome.debugger.attach(target, '1.3'); return 'yes' }));
  if (seen.attach === 'yes') {
    note(await attempt('title', async () => (await send(target, 'Runtime.evaluate', { expression: 'document.title' })).result.value));
    // Nothing of the browser itself may be among what it can find or open.
    note(await attempt('targets', async () => (await chrome.debugger.getTargets()).map(one => one.url)));
    note(await attempt('all', async () => (await send(target, 'Target.getTargets')).targetInfos.map(one => one.url)));
    note(await attempt('file', async () => (await send(target, 'Page.navigate', { url: 'file:///etc/hosts' })).errorText || 'yes'));
    // The last one, because it ends the connection: a page that asks for it by its address.
    if (/#settings$/.test(tab.url)) {
      note(await attempt('settings', async () => { await send(target, 'Page.navigate', { url: 'chrome://password-manager/' }); return 'yes' }));
      note(await attempt('after', async () => (await send(target, 'Runtime.evaluate', { expression: 'document.title' })).result.value));
    }
  }
  const others = await chrome.tabs.query({});
  for (const other of others.filter(other => other.id !== tab.id)) {
    note(await attempt('other ' + new URL(other.url || 'about:blank').pathname, async () => {
      await chrome.debugger.attach({ tabId: other.id }, '1.3');
      await chrome.debugger.detach({ tabId: other.id });
      return 'yes';
    }));
  }
  say(JSON.stringify(seen));
});
say('ready');"""

GROUPS = SAY + """
const steps = [
  async tabs => { await chrome.tabs.group({ tabIds: tabs.slice(0, 2).map(tab => tab.id) }) },
  async tabs => { await chrome.tabGroups.update(tabs[0].groupId, { title: 'Tides', color: 'cyan', collapsed: false }) },
  async tabs => { await chrome.tabs.group({ groupId: tabs[0].groupId, tabIds: tabs[2].id }) },
  async tabs => { await chrome.tabs.ungroup(tabs[1].id) },
  async tabs => { await chrome.tabGroups.update(tabs[0].groupId, { collapsed: true }) },
];
let next = 0;
chrome.action.onClicked.addListener(async () => {
  const step = next++;
  let error = null;
  const list = async () => (await chrome.tabs.query({ currentWindow: true })).filter(tab => /^http/.test(tab.url || ''));
  try { await steps[step](await list()) } catch (reason) { error = String(reason) }
  await new Promise(done => setTimeout(done, 600));
  const groups = Object.fromEntries((await chrome.tabGroups.query({})).map(group => [group.id, group]));
  say(JSON.stringify({ step, error, tabs: (await list()).map(tab => {
    const group = groups[tab.groupId];
    return { path: new URL(tab.url).pathname, group: group ? group.title + ' ' + group.color + (group.collapsed ? ' folded' : '') : '' };
  }) }));
});
say('ready');"""

ALL = {
    "notes": panel("Notes test"),
    "sketch": panel("Sketch test"),
    "single": {**panel("Single test"), "manifest": {"name": "Single test", "permissions": ["sidePanel", "activeTab"]}, "background.js": SINGLE},
    "driver": {
        "manifest": {"name": "Driver test", "permissions": ["debugger", "tabs"], "host_permissions": ["<all_urls>"]},
        "background.js": DRIVER,
    },
    "groups": {
        "manifest": {"name": "Groups test", "permissions": ["tabs", "tabGroups"], "host_permissions": ["<all_urls>"]},
        "background.js": GROUPS,
    },
}
for number in range(30):
    ALL["many/%02d" % number] = {"manifest": {"name": "Small %02d" % number}, "background.js": SAY + "say('ready');"}


def write(folder):
    for name, files in ALL.items():
        place = os.path.join(folder, name)
        os.makedirs(place, exist_ok=True)
        manifest = {
            "manifest_version": 3, "version": "1.0", "description": "Made up for a check.", "action": {"default_title": "waiting"},
            "background": {"service_worker": "background.js"}, **files["manifest"],
        }
        for file, text in {**files, "manifest": json.dumps(manifest, indent=2)}.items():
            with open(os.path.join(place, "manifest.json" if file == "manifest" else file), "w", encoding="utf-8") as out:
                out.write(text)


if __name__ == "__main__":
    write(sys.argv[1])
