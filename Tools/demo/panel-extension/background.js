// Tells in its tooltip what happened last, and how often.
let count = 0;
const tell = text => chrome.action.setTitle({ title: `${++count} ${text}` });
chrome.commands.onCommand.addListener((name, tab) => tell(`command ${name} ${new URL(tab?.url ?? 'about:none').pathname}`));
chrome.action.onClicked.addListener(() => tell('button'));
chrome.contextMenus.onClicked.addListener(info => tell(`menu ${info.menuItemId}`));
chrome.contextMenus.removeAll(() =>
  chrome.contextMenus.create({ id: 'keep', title: 'Keep this in Panel test', contexts: ['page'] }, () => tell('ready')));
