// The title is the answer.
const say = text => { document.title = text };
const saving = chrome.privacy.services.passwordSavingEnabled;
const ask = (host, name) => chrome.runtime.sendNativeMessage(host, { hello: 'Selancar' }).then(
  reply => say(`${name} ${JSON.stringify(reply)}`), error => say(`${name} failed: ${error.message}`));
const steps = {
  // Needs the click itself, so nothing may be waited for before.
  panel: () => chrome.sidePanel.open({ windowId }).then(() => say('panel open'), error => say(`panel failed: ${error.message}`)),
  more: () => chrome.permissions.request({ permissions: ['history'] }).then(yes => say(`more ${yes}`), error => say(String(error))),
  take: () => saving.set({ value: false }).then(async () => say(`take ${(await saving.get({})).levelOfControl}`)),
  give: () => saving.clear({}).then(async () => say(`give ${(await saving.get({})).value}`)),
  native: () => ask('example.selancar.helper', 'native'),
  other: () => ask('example.selancar.others', 'other'),
};
let windowId;
chrome.windows.getCurrent().then(found => { windowId = found.id; say('ready') });
for (const [id, step] of Object.entries(steps)) document.getElementById(id).onclick = step;
