let made;
const steps = {
  list: async () => {},
  open: async tabs => { made = (await chrome.tabs.create({ url: new URL('/page/4', tabs[0].url).href, active: false })).id },
  first: async () => chrome.tabs.move(made, { index: 0 }),
  pin: async () => chrome.tabs.update(made, { pinned: true }),
  show: async () => chrome.tabs.update(made, { active: true }),
  close: async () => chrome.tabs.remove(made),
};
let next = 0;
const list = async () => (await chrome.tabs.query({ currentWindow: true })).filter(tab => tab.url.startsWith('http'));
chrome.action.onClicked.addListener(async () => {
  const name = Object.keys(steps)[next++];
  let error = null;
  try { await steps[name](await list()) } catch (reason) { error = String(reason) }
  await new Promise(done => setTimeout(done, 600));
  const tabs = (await list()).map(tab => ({ path: new URL(tab.url).pathname, pinned: tab.pinned, active: tab.active }));
  chrome.action.setTitle({ title: JSON.stringify({ name, error, tabs }) });
});
// Presses that come before this are lost: the browser does not know yet that somebody listens.
chrome.action.setTitle({ title: 'listening' });
