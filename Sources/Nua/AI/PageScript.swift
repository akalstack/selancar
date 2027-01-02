/// How Nua reads and uses a page for AI, the same in every engine.
///
/// It runs in a world of its own, so a page can neither see nor change it. Everything about an element is read from
/// the page at the moment it is asked for. When something cannot be known, the careful answer is given.
enum PageScript {
    /// Runs `body` with `$`, the tools below. They are made once for each document.
    static func call(_ body: String) -> String { library + "\nconst $ = globalThis.nuaPage;\n" + body }

    static let read = call("return JSON.stringify($.read());")
    /// The page as Markdown or as plain text, for a person or a program that has no use for numbers.
    static let write = call("return JSON.stringify($.write(isMarkdown, isWhole));")
    static let html = call("return $.html();")
    static let links = call("return JSON.stringify($.links());")
    static let pull = call("return JSON.stringify($.pull(JSON.parse(spec)));")
    static let film = call("return JSON.stringify($.film(pauses));")
    static let filmGoesOn = call("$.filmGoesOn(url, time); return '';")
    static let lists = call("return $.lists();")
    static let hideBars = call("$.hideBars(); return '';")
    static let has = call("return $.has(selector) ? 'yes' : '';")
    static let facts = call("return JSON.stringify($.factsOf(JSON.parse(ids)));")
    static let press = call("return await $.act(JSON.parse(ids), JSON.parse(expected), async ([e]) => $.press(e));")
    static let type = call(
        """
        const given = JSON.parse(texts);
        return await $.act(JSON.parse(ids), JSON.parse(expected), async elements => {
          for (let i = 0; i < elements.length; i++) $.type(elements[i], given[i]);
          if (submits) await $.pressReturn(elements[0]);
        });
        """)
    static let choose = call("return await $.act(JSON.parse(ids), JSON.parse(expected), async ([e]) => $.choose(e, option));")
    static let upload = call(
        "return await $.act(JSON.parse(ids), JSON.parse(expected), async ([e]) => $.upload(e, name, mime, data));")
    /// Brings an element into view and says where it is.
    static let reveal = call("return JSON.stringify(await $.reveal($.element(id), isCalm));")
    static let find = call("return JSON.stringify(await $.find(text, isCalm));")
    static let scroll = call("return JSON.stringify(await $.scroll(to, isCalm));")
    /// Covers what must not be in a picture, and takes the covers away again.
    static let cover = call("$.know(JSON.parse(words)); $.cover(); return '';")
    static let uncover = call("$.uncover(); return '';")
    /// The person's turn. What fields hold now is remembered, so what the person types can be told from it later. It
    /// answers with the words they typed as soon as there are new ones, because the page may go on to another one. Those
    /// in password fields are never among them.
    static let turn = call("$.know(JSON.parse(words)); return JSON.stringify(await $.turn());")
    /// What the person typed meanwhile stays between them and the page, for as long as the page is there.
    static let takeBack = call("$.know(JSON.parse(words)); $.takeBack(); return JSON.stringify($.told());")
    /// Words the person typed on the page before this one.
    static let know = call("$.know(JSON.parse(words)); return '';")
    /// Puts something private into a field. It is hidden from everything here from then on.
    static let fillPrivately = call(
        "return await $.act(JSON.parse(ids), JSON.parse(expected), async ([e]) => $.typePrivately(e, text));")
    static let problems = call("return JSON.stringify($.problems());")
    /// Waits until the page has stopped changing, but not for long.
    static let settle = call("await $.settle(quiet, limit); return '';")
    static let selection = call("return $.selection();")
    static let replaceSelection = call("return $.replaceSelection(text) ? 'yes' : '';")
    /// For the prepared answers of the demo.
    static let revealText = call("return JSON.stringify(await $.revealText(text, isLink, isCalm));")
    static let clickText = call("return $.clickText(text) ? 'yes' : '';")

    private static let library = #"""
        if (!globalThis.nuaPage) globalThis.nuaPage = (() => {
          // Numbers of another document never fit this one.
          const known = new WeakMap(), byID = new Map();
          let next = Math.floor(Math.random() * 2 ** 31) * 2 ** 20 + 1;
          const idOf = e => {
            let id = known.get(e);
            if (!id) { id = next++; known.set(e, id); byID.set(id, new WeakRef(e)); }
            return id;
          };
          /// The page around it is of another site, and this script runs in a frame of it.
          const isInFrame = window !== window.top;
          const element = id => {
            const e = byID.get(id)?.deref();
            if (!e || !e.isConnected) throw new Error('gone');
            return e;
          };

          // What the person typed while it was their turn. Pages like to say it again elsewhere.
          const mine = new WeakSet(), now = new Map(), typed = new Set(), heard = new Set(), secrets = new Set();
          let before = null, wasTurn = false, isBack = false, all = null, news = false;
          /// The longest first, so nothing is left of one that begins like another.
          const words = () => all ??= [...new Set([...heard, ...typed, ...secrets, ...[...now.values()].flatMap(linesOf)])].sort((a, b) => b.length - a.length);
          const linesOf = text => [text, ...text.split('\n')].map(l => l.replace(/\s+/g, ' ').trim()).filter(l => l.length > 3);
          const hide = text => {
            for (const word of words()) if (text.includes(word)) text = text.split(word).join('(typed by the person)');
            return text;
          };
          /// An address often holds what was typed as well. What is left of it leads to the same site.
          const hideIn = address => {
            if (!address || !words().length) return address;
            const says = text => {
              let plain = text;
              try { plain = decodeURIComponent(text.replace(/\+/g, ' ')); } catch {}
              return hide(plain) !== plain || hide(text) !== text;
            };
            try {
              const url = new URL(address);
              if (says(url.search)) url.search = '';
              if (says(url.hash)) url.hash = '';
              if (!says(url.href)) return url.href === new URL(address).href ? address : url.href;
              return url.origin === 'null' ? url.protocol : url.origin + '/';
            } catch { return says(address) ? '' : address; }
          };

          const clean = (text, max) => {
            const short = hide((text || '').replace(/\s+/g, ' ').trim());
            return short.length > max ? short.slice(0, max - 1) + '…' : short;
          };
          const windowOf = e => e.ownerDocument.defaultView || window;
          const isHTML = e => e && e.nodeType === 1 && e.style !== undefined;

          const isShown = e => {
            const style = windowOf(e).getComputedStyle(e);
            if (style.display === 'none') return false;
            if (style.display === 'contents') return true;
            if (style.visibility !== 'visible' || Number(style.opacity) < 0.05) return false;
            // Text that people cannot see is not for AI either.
            if (parseFloat(style.fontSize) < 3) return false;
            const box = e.getBoundingClientRect();
            if (!e.matches('input, textarea, select, button, a[href]')) {
              const isClear = color => color === 'transparent' || /^rgba.*, ?0\)$|\/ ?0\)$/.test(color);
              // Words with a pattern in place of a color are transparent as well, and can be seen.
              const isPainted = (style.backgroundClip || style.webkitBackgroundClip || '').includes('text') || style.textShadow !== 'none';
              if (!isPainted && (isClear(style.color) || style.color === style.backgroundColor)) return false;
              // Folded to nothing.
              if ((box.height < 1 && style.overflowY !== 'visible' || !box.width && !box.height) && e.offsetWidth && e.textContent.trim()) return false;
            }
            const view = windowOf(e);
            return box.right + view.scrollX > -1 && box.bottom + view.scrollY > -1;
          };
          // Many pages lay the real box over one that they draw, and nobody sees the real one.
          const isDrawnOver = e => {
            if (!e.matches('input[type=checkbox], input[type=radio]')) return false;
            const style = windowOf(e).getComputedStyle(e), around = e.labels?.[0] || e.parentElement;
            return style.display !== 'none' && style.visibility === 'visible' && Boolean(around) && isShown(around) && hasBox(around);
          };
          const hasBox = e => { const b = e.getBoundingClientRect(); return b.width > 1 && b.height > 1; };

          // MARK: What an element is

          const roles = {
            button: 'button', link: 'link', checkbox: 'checkbox', switch: 'checkbox', menuitemcheckbox: 'checkbox',
            radio: 'radio', menuitemradio: 'radio', tab: 'button', menuitem: 'button', option: 'button',
            combobox: 'select', listbox: 'select', textbox: 'textField', searchbox: 'searchField', slider: 'other', spinbutton: 'textField'
          };
          const isEditor = e => e.isContentEditable && !(e.parentElement && e.parentElement.isContentEditable);
          const isLookingLikeSearch = e =>
            /search|query|keyword|^q$|^s$/i.test([e.name, e.id, e.placeholder, e.getAttribute('aria-label'), e.getAttribute('role')].join(' ').trim()) ||
            !!e.closest('[role=search]') || e.name === 'q';

          const roleOf = e => {
            const tag = e.tagName.toLowerCase(), given = roles[(e.getAttribute('role') || '').split(' ')[0]];
            if (tag === 'select') return 'select';
            if (tag === 'textarea') return 'textArea';
            if (tag === 'input') {
              switch (e.type) {
                case 'button': case 'submit': case 'reset': case 'image': return 'button';
                case 'checkbox': return 'checkbox';
                case 'radio': return 'radio';
                case 'file': return 'fileField';
                case 'search': return 'searchField';
                case 'color': case 'range': return 'other';
                default: return isLookingLikeSearch(e) ? 'searchField' : 'textField';
              }
            }
            if (isEditor(e)) return given === 'searchField' ? 'searchField' : e.getAttribute('aria-multiline') === 'false' ? 'textField' : 'textArea';
            if (tag === 'button' || tag === 'summary') return given === 'checkbox' || given === 'radio' ? given : 'button';
            // A link that also carries a role still leads somewhere.
            if (tag === 'a' && e.href) return 'link';
            return given || 'button';
          };

          const textOf = e => clean(e.innerText || e.textContent, 300);
          const pictures = e => [...e.querySelectorAll('img[alt], svg title, [aria-label]')].slice(0, 4)
            .map(p => p.getAttribute('alt') || p.getAttribute('aria-label') || p.textContent).filter(Boolean).join(' ');
          const byIDs = (e, name) => (e.getAttribute(name) || '').split(/\s+/).filter(Boolean)
            .map(id => e.getRootNode().getElementById?.(id)).filter(Boolean).map(l => l.innerText || l.textContent).join(' ');

          // A label can go around its field. What can be chosen or written there is not its name.
          const labelWords = label => {
            if (!label.querySelector('select, textarea, datalist')) return label.innerText || label.textContent;
            const walk = label.ownerDocument.createTreeWalker(label, NodeFilter.SHOW_TEXT), words = [];
            while (walk.nextNode()) {
              const around = walk.currentNode.parentElement;
              if (!around.closest('select, textarea, datalist, script, style') && isShown(around)) words.push(walk.currentNode.data);
            }
            return words.join(' ');
          };

          /// What VoiceOver would say, and the words on it when those are different. A page cannot call a button
          /// "Next" for one of them only.
          const nameOf = e => {
            const isField = e.matches('input, textarea, select') && !['button', 'submit', 'reset', 'image'].includes(e.type);
            const names = [byIDs(e, 'aria-labelledby') || e.getAttribute('aria-label')];
            if (isField) {
              names.push([...(e.labels || [])].map(l => clean(labelWords(l), 200)).join(' '));
              names.push(e.placeholder, e.title);
              if (!names.some(n => n && n.trim())) names.push(e.name || e.id);
            } else if (e.tagName === 'INPUT') {
              names.push(e.value || e.alt || (e.type === 'submit' ? 'Submit' : e.type === 'reset' ? 'Reset' : ''), e.title);
            } else {
              const words = isEditor(e) ? '' : textOf(e);
              names.push(words || pictures(e), e.title);
              if (isEditor(e)) names.push(e.getAttribute('data-placeholder') || e.getAttribute('placeholder'));
            }
            const kept = [];
            for (const name of names.map(n => clean(n, 200)).filter(Boolean)) {
              const low = name.toLowerCase();
              if (!kept.some(k => k.toLowerCase().includes(low))) kept.push(name);
            }
            return clean(kept.join(' | '), 300);
          };

          const isSecret = e => {
            const type = (e.type || '').toLowerCase(), hint = (e.getAttribute('autocomplete') || '').toLowerCase();
            // The person had it filled in, also a name. It stays theirs when the page changes it.
            if (e.matches(':autofill')) fromVault.add(e);
            if (fromVault.has(e)) return true;
            return type === 'password' || known.get(e) && passwords.has(e) || /password|cc-|one-time-code/.test(hint) ||
              /passw|pwd|passcode|card.?num|cvc|cvv|\bpin\b|\botp\b|security.?code/i.test([e.name, e.id].join(' '));
          };
          // A field that was once a password stays one, also when "show password" changed its kind.
          const passwords = new WeakSet();
          const fromVault = new WeakSet();

          const valueOf = e => {
            if (e.type === 'password') passwords.add(e);
            if (isSecret(e)) return e.value ? '(filled in)' : '';
            if (mine.has(e)) return '(filled in by the person)';
            const role = roleOf(e);
            if (e.tagName === 'SELECT') {
              const now = e.selectedOptions[0] ? clean(e.selectedOptions[0].text, 60) : '';
              const all = [...e.options].slice(0, 30).map(o => clean(o.text, 40)).join(', ');
              return `${now} (options: ${all}${e.options.length > 30 ? ', …' : ''})`;
            }
            if (role === 'checkbox' || role === 'radio') {
              return (e.checked ?? (e.getAttribute('aria-checked') === 'true')) ? 'on' : 'off';
            }
            if (e.type === 'file') return [...(e.files || [])].map(f => f.name).join(', ');
            if (e.matches('input, textarea') && !['button', 'submit', 'reset', 'image'].includes(e.type)) return clean(e.value, 300);
            return isEditor(e) ? textOf(e) : '';
          };

          const isField = e => e.matches('input:not([type=hidden]):not([type=button]):not([type=submit]):not([type=reset]):not([type=image]), textarea, select') || isEditor(e);
          const fieldFacts = e => {
            const isTicked = e.type === 'checkbox' || e.type === 'radio';
            const filled = isTicked ? false : e.type === 'file' ? e.files.length > 0
              : isEditor(e) ? textOf(e) !== '' : e.tagName === 'SELECT' ? e.selectedIndex > 0 : (e.value || '').trim() !== '';
            // One of a group of round buttons speaks for all of them.
            const group = e.type === 'radio' && e.name ? e.form?.elements[e.name] : null;
            const speaks = !group || (group[0] ?? group) === e;
            return {
              label: nameOf(e), inputType: passwords.has(e) ? 'password' : (e.type || '').toLowerCase(),
              autocomplete: e.getAttribute('autocomplete') || '', filled,
              missing: speaks && (e.willValidate === true && !e.validity.valid || e.getAttribute('aria-required') === 'true' && !isTicked && !filled)
            };
          };

          /// The form an element belongs to. Many pages have none, so what surrounds it and holds fields counts as one.
          const areaOf = e => {
            const form = e.form || e.closest('form');
            let area = form;
            if (!area) {
              const dialog = e.closest('dialog, [role=dialog], [role=alertdialog]');
              area = dialog && [...dialog.querySelectorAll('*')].some(isField) ? dialog : null;
              for (let up = e.parentElement, i = 0; !area && up && up !== e.ownerDocument.body && i < 7; up = up.parentElement, i++) {
                if ([...up.querySelectorAll('input, textarea, select, [contenteditable]')].some(f => isField(f) && f !== e)) area = up;
              }
            }
            return { area, form };
          };
          const formOf = e => {
            const { area, form } = areaOf(e), isReal = !!form;
            if (!area) return null;
            const all = isReal ? [...new Set([...area.elements || [], ...area.querySelectorAll('input, textarea, select, [contenteditable]')])] : [...area.querySelectorAll('input, textarea, select, [contenteditable]')];
            // A button may send the form elsewhere than the form itself says.
            const action = e.getAttribute('formaction') ? e.formAction : isReal ? form.getAttribute('action') ? new URL(form.getAttribute('action'), e.ownerDocument.baseURI).href : e.ownerDocument.location.href : e.ownerDocument.location.href;
            const method = (e.getAttribute('formmethod') || (isReal && form.getAttribute('method')) || (isReal ? 'get' : 'post')).toLowerCase();
            // Without a real address the page itself sends the form, and nobody can tell where.
            const isScripted = !isReal || !form.getAttribute('action') && !e.getAttribute('formaction');
            return {
              actionURL: hideIn(action), isGet: method === 'get' && !isScripted,
              fields: all.filter(isField).slice(0, 60).map(f => { if (f.type === 'password') passwords.add(f); return fieldFacts(f); })
            };
          };

          const contextOf = e => {
            const area = e.closest('dialog, [role=dialog], [role=alertdialog], form, fieldset, article, section, li, tr') || e.parentElement;
            if (!area) return '';
            const title = area.querySelector('h1, h2, h3, h4, legend, [role=heading]');
            return clean([title && textOf(title), textOf(area)].filter(Boolean).join('. '), 300);
          };

          const downloads = /\.(zip|dmg|pkg|exe|msi|iso|gz|tgz|rar|7z|docx?|xlsx?|pptx?|csv|apk|deb|rpm|jar)$/i;
          const factsOf = e => {
            if (e.type === 'password') passwords.add(e);
            const role = roleOf(e), link = e.closest('a[href]');
            const href = link ? hideIn(link.href) : null;
            const isSubmit = (e.tagName === 'BUTTON' && e.type === 'submit' || e.tagName === 'INPUT' && ['submit', 'image'].includes(e.type)) && !!e.form;
            const frame = e.ownerDocument !== document || isInFrame ? hideIn(e.ownerDocument.location.href) : null;
            // Links and tabs need no form around them. For buttons and fields it matters what is sent with them.
            const form = role === 'link' ? null : formOf(e);
            let path = '';
            try { path = href ? new URL(href).pathname : ''; } catch {}
            return {
              id: idOf(e), role, label: nameOf(e), inputType: passwords.has(e) ? 'password' : e.matches('input') ? e.type : '',
              autocomplete: e.getAttribute('autocomplete') || '', href, downloads: !!(link && (link.hasAttribute('download') || downloads.test(path))),
              submits: isSubmit, form, frameURL: frame, context: contextOf(e), isCheck: isOfCheck(e),
              language: e.closest('[lang]')?.lang || e.ownerDocument.documentElement.lang || ''
            };
          };

          // MARK: Reading

          const interactive = 'a[href], button, input:not([type=hidden]), textarea, select, summary, [contenteditable=""], [contenteditable=true], [contenteditable=plaintext-only], [role=button], [role=link], [role=checkbox], [role=radio], [role=tab], [role=menuitem], [role=menuitemcheckbox], [role=menuitemradio], [role=option], [role=switch], [role=combobox], [role=textbox], [role=searchbox], [onclick]';
          const skipped = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE', 'HEAD', 'META', 'LINK', 'OBJECT', 'EMBED']);
          const inline = new Set(['inline', 'inline-block', 'contents', 'inline-flex', 'ruby']);

          \#(mainTools)
          \#(writingTools)

          const read = () => {
            remember();
            const parts = [];
            let words = '', size = 0, count = 0, isFull = false;
            const flush = () => {
              const text = hide(words.replace(/\s+/g, ' ').trim());
              words = '';
              if (text) { size += text.length; parts.push({ text }); }
              if (size > 400000 || count > 3000) isFull = true;
            };
            const main = mainOf();
            const placed = placing(main, around => { flush(); parts.push({ around }); });
            const walk = node => { if (!isFull) placed(node, look); };
            const look = node => {
              if (node.nodeType === 3) { words += node.data; return; }
              if (node.nodeType !== 1 || skipped.has(node.tagName)) return;
              if (node.tagName === 'IFRAME' || node.tagName === 'FRAME') return frame(node);
              if (!isHTML(node)) { const title = node.querySelector?.('title'); if (title) words += ` ${title.textContent} `; return; }
              if (!isShown(node) && !isDrawnOver(node)) return;
              if (node.tagName === 'BR') { words += ' '; return; }
              if (node.tagName === 'IMG') { if (node.alt && hasBox(node)) words += ` (Picture: ${clean(node.alt, 120)}) `; return; }
              const level = /^H[1-6]$/.test(node.tagName) ? Number(node.tagName[1]) : 0;
              const isPressed = node.matches(interactive) ||
                // Many pages make a button out of anything. The pointer tells.
                windowOf(node).getComputedStyle(node).cursor === 'pointer' && node.parentElement &&
                windowOf(node).getComputedStyle(node.parentElement).cursor !== 'pointer' && !node.querySelector(interactive) &&
                node.tagName !== 'LABEL' && textOf(node).length < 120 && textOf(node) !== '';
              if (isPressed && (hasBox(node) || node.matches('input[type=file], input[type=checkbox], input[type=radio]') || node.querySelector('*'))) {
                flush();
                count++;
                parts.push({ facts: factsOf(node), value: valueOf(node) });
                return;
              }
              if (level) { flush(); const text = textOf(node); if (text && !node.querySelector(interactive)) { size += text.length; parts.push({ level, text }); return; } }
              const isBlock = !inline.has(windowOf(node).getComputedStyle(node).display);
              if (isBlock) flush();
              if (node.tagName === 'LI') words += '• ';
              if (node.tagName === 'TD' || node.tagName === 'TH') words += ' ';
              for (const child of (node.shadowRoot || node).childNodes) walk(child);
              if (node.tagName === 'SLOT') for (const child of node.assignedNodes?.() || []) walk(child);
              if (node.tagName === 'TD' || node.tagName === 'TH') words += ' |';
              if (isBlock && node.tagName !== 'TD' && node.tagName !== 'TH') flush();
            };
            const frame = node => {
              if (!isShown(node) || !hasBox(node)) return;
              flush();
              let inside = null;
              try { inside = node.contentDocument; } catch {}
              if (inside && inside.body) { walk(inside.body); flush(); return; }
              let host = '';
              try {
                const place = new URL(node.src);
                // What an extension shows here is between it and the person.
                if (!/^https?:$/.test(place.protocol)) return;
                host = place.host;
              } catch {}
              const number = numberIn(node.contentWindow, windowOf(node));
              if (host) parts.push({ text: `(Here is a part from ${host} that cannot be read.)`, frame: number < 0 ? null : [...pathOf(windowOf(node)), number].join('/') });
            };
            if (document.body) walk(document.body);
            flush();
            if (isFull && main) parts.push({ around: '' });
            if (isFull) parts.push({ text: '(The page is longer. The rest was left out.)' });
            return { url: hideIn(location.href), title: hide(document.title), parts, signsIn: signsIn() };
          };

          /// Whether the page's own store looks like someone signed in. Only names are looked at.
          const signsIn = () => {
            const names = [];
            try { names.push(...Object.keys(localStorage)); } catch {}
            try { names.push(...Object.keys(sessionStorage)); } catch {}
            return names.slice(0, 500).some(n => /token|auth|session|user.?id|account|jwt|credential/i.test(n));
          };

          // MARK: Acting

          // Something that is missing is the same as nothing.
          const same = (a, b) => {
            if (a == null || b == null) return a == null && b == null;
            if (typeof a !== 'object' || typeof b !== 'object') return a === b;
            return [...new Set([...Object.keys(a), ...Object.keys(b)])].every(key => same(a[key], b[key]));
          };
          const report = ids => {
            remember();
            return { url: hideIn(location.href), title: hide(document.title), signsIn: signsIn(), elements: ids.map(id => { const e = element(id); return { ...factsOf(e), draft: roleOf(e) === 'link' ? null : draftOf(e), purchase: purchaseOf(e) }; }) };
          };

          /// Compares and acts in one go, so nothing can change in between.
          const act = async (ids, expected, action) => {
            const elements = ids.map(element);
            if (hideIn(location.href) !== expected.url || !elements.every((e, i) => isSameElement(e, expected.elements[i]))) return 'changed';
            for (const e of elements) if (e.disabled || e.getAttribute('aria-disabled') === 'true') return 'disabled';
            return (await action(elements)) || 'done';
          };

          const press = e => {
            e.scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: 'instant' });
            const box = e.getBoundingClientRect(), view = windowOf(e);
            const at = { bubbles: true, cancelable: true, composed: true, view, clientX: box.left + box.width / 2, clientY: box.top + box.height / 2, button: 0 };
            const pointer = { ...at, pointerId: 1, isPrimary: true, pointerType: 'mouse' };
            e.dispatchEvent(new PointerEvent('pointerover', pointer));
            e.dispatchEvent(new MouseEvent('mouseover', at));
            e.dispatchEvent(new PointerEvent('pointerdown', { ...pointer, buttons: 1 }));
            e.dispatchEvent(new MouseEvent('mousedown', { ...at, buttons: 1, detail: 1 }));
            if (e.isConnected) e.focus?.({ preventScroll: true });
            e.dispatchEvent(new PointerEvent('pointerup', pointer));
            e.dispatchEvent(new MouseEvent('mouseup', { ...at, detail: 1 }));
            e.click();
          };

          const type = (e, text) => {
            if (isSecret(e)) throw new Error('secret');
            put(e, text);
          };
          const typePrivately = (e, text) => {
            if (!isField(e) || e.type === 'file') return 'no option';
            mine.add(e);
            wasTurn = true;
            put(e, text);
            remember();
          };
          const put = (e, text) => {
            e.focus({ preventScroll: true });
            if (isEditor(e)) {
              const range = document.createRange();
              range.selectNodeContents(e);
              const selection = windowOf(e).getSelection();
              selection.removeAllRanges();
              selection.addRange(range);
              if (!e.ownerDocument.execCommand('insertText', false, text)) {
                e.textContent = text;
                e.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: text }));
              }
              return;
            }
            // Frameworks watch the real setter, not the one they put on the field.
            const base = e.tagName === 'TEXTAREA' ? windowOf(e).HTMLTextAreaElement : windowOf(e).HTMLInputElement;
            const set = Object.getOwnPropertyDescriptor(base.prototype, 'value').set;
            e.dispatchEvent(new InputEvent('beforeinput', { bubbles: true, cancelable: true, inputType: 'insertText', data: text }));
            set.call(e, e.maxLength > 0 ? text.slice(0, e.maxLength) : text);
            e.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertText', data: text }));
            e.dispatchEvent(new Event('change', { bubbles: true }));
          };

          const pressReturn = async e => {
            // Lists that open while typing need a moment.
            await new Promise(done => setTimeout(done, 60));
            const key = { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true, cancelable: true, composed: true };
            const goesOn = e.dispatchEvent(new KeyboardEvent('keydown', key)) && e.dispatchEvent(new KeyboardEvent('keypress', key));
            const form = e.form;
            if (goesOn && form && e.tagName === 'INPUT') {
              const button = [...form.elements].find(b => b.type === 'submit' && !b.disabled);
              if (button) form.requestSubmit(button); else form.requestSubmit();
            }
            e.dispatchEvent(new KeyboardEvent('keyup', key));
          };

          const optionIn = (e, option) => {
            const wanted = option.trim().toLowerCase(), all = [...e.options];
            return all.find(o => o.text.trim().toLowerCase() === wanted || o.value.toLowerCase() === wanted) ||
              all.find(o => o.text.trim().toLowerCase().includes(wanted));
          };
          const wantsOn = option => !['off', 'no', 'false', 'unchecked'].includes(option.trim().toLowerCase());
          const choose = (e, option) => {
            if (e.tagName === 'SELECT') {
              const found = optionIn(e, option);
              if (!found) return 'no option';
              Object.getOwnPropertyDescriptor(windowOf(e).HTMLSelectElement.prototype, 'value').set.call(e, found.value);
              found.selected = true;
              e.dispatchEvent(new Event('input', { bubbles: true }));
              e.dispatchEvent(new Event('change', { bubbles: true }));
              return;
            }
            const role = roleOf(e);
            if (role !== 'checkbox' && role !== 'radio') return 'no option';
            const isOn = e.checked ?? (e.getAttribute('aria-checked') === 'true');
            if (isOn !== wantsOn(option)) e.click();
          };

          const upload = (e, name, mime, data) => {
            if (e.type !== 'file') return 'no option';
            const bytes = Uint8Array.from(atob(data), c => c.charCodeAt(0));
            const files = new DataTransfer();
            files.items.add(new File([bytes], name, { type: mime }));
            e.files = files.files;
            e.dispatchEvent(new Event('input', { bubbles: true }));
            e.dispatchEvent(new Event('change', { bubbles: true }));
          };

          \#(checkTools)

          \#(draftTools)
          \#(purchaseTools)
          \#(replayTools)

          \#(signInTools)

          \#(inputTools)

          \#(macroTools)

          // MARK: Moving

          const rest = async measure => {
            let last = null;
            for (let i = 0; i < 40; i++) {
              await new Promise(done => setTimeout(done, 40));
              const now = measure();
              if (now === last) return;
              last = now;
            }
          };
          const boxOf = e => {
            let box = e.getClientRects()[0] || e.getBoundingClientRect(), x = box.left, y = box.top;
            for (let view = windowOf(e); view !== window && view.frameElement; view = view.parent) {
              const outer = view.frameElement.getBoundingClientRect();
              x += outer.left; y += outer.top;
            }
            return [x, y, box.width, box.height];
          };
          const reveal = async (e, isCalm) => {
            const box = e.getBoundingClientRect(), view = windowOf(e);
            const isSeen = box.top >= 0 && box.bottom <= view.innerHeight && box.height > 0;
            if (!isSeen) {
              e.scrollIntoView({ block: 'center', behavior: isCalm ? 'instant' : 'smooth' });
              if (!isCalm) await rest(() => e.getBoundingClientRect().top);
            }
            return boxOf(e);
          };

          const scroller = () => {
            const page = document.scrollingElement || document.documentElement;
            if (page.scrollHeight > page.clientHeight + 40) return page;
            // Many pages scroll a part in the middle and not themselves.
            let best = page, size = 0;
            for (const e of document.querySelectorAll('main, div, section, article, ul')) {
              if (e.scrollHeight < e.clientHeight + 40 || e.clientHeight < 120) continue;
              const flow = getComputedStyle(e).overflowY;
              if ((flow === 'auto' || flow === 'scroll') && e.clientHeight * e.clientWidth > size) { best = e; size = e.clientHeight * e.clientWidth; }
            }
            return best;
          };
          const scroll = async (to, isCalm) => {
            const e = scroller(), step = e.clientHeight * 0.85, behavior = isCalm ? 'instant' : 'smooth', before = e.scrollTop;
            const top = { up: e.scrollTop - step, down: e.scrollTop + step, top: 0, bottom: e.scrollHeight }[to];
            e.scrollTo({ top, behavior });
            await rest(() => e.scrollTop);
            const room = Math.max(1, e.scrollHeight - e.clientHeight);
            // How far a wheel would have to turn. Some pages only listen to that.
            const wheel = Math.abs(e.scrollTop - before) < 2 ? { up: -step, down: step }[to] ?? 0 : 0;
            return { percent: Math.round(100 * e.scrollTop / room), wheel };
          };

          const isSaying = (node, at, length) => {
            const around = node.parentElement?.closest('p, li, td, h1, h2, h3, h4, div') || node.parentElement;
            if (!around || !words().length) return false;
            const low = node.data.toLowerCase();
            if (words().some(w => { for (let i = low.indexOf(w.toLowerCase()); i >= 0; i = low.indexOf(w.toLowerCase(), i + 1)) if (at < i + w.length && at + length > i) return true; return false; })) return true;
            // In pieces, such as one letter in each part.
            const text = tight(around.textContent);
            return text.length < 5000 && !words().some(w => tight(node.data).includes(tight(w))) && words().some(w => tight(w).length > 5 && text.includes(tight(w)));
          };
          const find = async (text, isCalm) => {
            const wanted = text.trim().toLowerCase(), found = [];
            if (!wanted || !document.body) return { count: 0, near: [], box: null };
            remember();
            const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
            let first = null;
            while (walker.nextNode() && found.length < 200) {
              const node = walker.currentNode, parent = node.parentElement;
              const at = node.data.toLowerCase().indexOf(wanted);
              // How often a hidden word fits would tell it letter by letter.
              if (at >= 0 && isSaying(node, at, wanted.length)) continue;
              if (at < 0 || !parent || skipped.has(parent.tagName) || !isShown(parent) || !hasBox(parent)) continue;
              found.push((parent.closest('p, li, td, h1, h2, h3, h4, div') || parent).innerText);
              if (!first) { first = document.createRange(); first.setStart(node, at); first.setEnd(node, at + wanted.length); }
            }
            if (!first) return { count: 0, near: [], box: null };
            first.startContainer.parentElement.scrollIntoView({ block: 'center', behavior: isCalm ? 'instant' : 'smooth' });
            await rest(() => first.getBoundingClientRect().top);
            const box = first.getBoundingClientRect();
            return { count: found.length, near: found.slice(0, 5).map(t => clean(t, 160)), box: [box.left, box.top, box.width, box.height] };
          };

          const settle = (quiet, limit) => new Promise(done => {
            let timer = setTimeout(finish, quiet);
            const end = setTimeout(finish, limit);
            const watch = new MutationObserver(() => { clearTimeout(timer); timer = setTimeout(finish, quiet); });
            watch.observe(document, { childList: true, subtree: true, characterData: true });
            function finish() { clearTimeout(timer); clearTimeout(end); watch.disconnect(); done(); }
          });

          // MARK: Pictures

          let covers = [];
          const cover = () => {
            uncover();
            remember();
            for (const e of fields()) {
              if (e.type === 'password') passwords.add(e);
              if (!mine.has(e) && (!isSecret(e) || !e.value)) continue;
              covers.push([e, e.getAttribute('style')]);
              // A list, a box or a picture shows what was chosen in other ways than with letters.
              if (mine.has(e)) e.style.setProperty('opacity', '0', 'important');
              e.style.setProperty('color', 'transparent', 'important');
              e.style.setProperty('-webkit-text-fill-color', 'transparent', 'important');
              e.style.setProperty('text-shadow', 'none', 'important');
              e.style.setProperty('-webkit-text-security', 'disc', 'important');
            }
            if (!words().length) return;
            const veil = e => {
              covers.push([e, e.getAttribute('style')]);
              e.style.setProperty('visibility', 'hidden', 'important');
            };
            for (const root of roots()) {
              // Nobody can look into a frame of another site, so nobody knows what was typed there.
              for (const frame of wasTurn ? root.querySelectorAll('iframe, frame') : []) {
                let inside = null;
                try { inside = frame.contentDocument; } catch {}
                if (!inside) veil(frame);
              }
              const walker = (root.ownerDocument || root).createTreeWalker(root, NodeFilter.SHOW_TEXT), echoes = [];
              while (walker.nextNode()) {
                const text = walker.currentNode.data.replace(/\s+/g, ' ');
                if (hide(text) !== text && walker.currentNode.parentElement) echoes.push(walker.currentNode.parentElement);
              }
              echoes.forEach(veil);
            }
          };

          // MARK: The person's turn

          /// The page, what is inside of it, and frames of the same site.
          const roots = (most = 200) => {
            const all = [document];
            let i = 0;
            for (; i < all.length && all.length < most; i++) {
              for (const e of all[i].querySelectorAll('*')) {
                if (e.shadowRoot) all.push(e.shadowRoot);
                if (e.tagName === 'IFRAME' || e.tagName === 'FRAME') { try { if (e.contentDocument) all.push(e.contentDocument); } catch {} }
              }
            }
            // Whether nothing was left out.
            all.isWhole = i === all.length;
            return all;
          };
          const fields = (all = roots()) => all.flatMap(root => [...root.querySelectorAll('input, textarea, select, [contenteditable]')]).filter(isField);
          const held = e => e.type === 'checkbox' || e.type === 'radio' ? String(e.checked) : isEditor(e) ? e.innerText : e.type === 'file' ? String(e.files.length) : e.value || '';
          const hasWords = e => isEditor(e) || e.matches('textarea, input') && !['checkbox', 'radio', 'file', 'range', 'color'].includes(e.type);
          /// Words the page may repeat. Very short ones are in everything.
          const remember = where => {
            // What a store of passwords filled in is not for AI either, also when the page writes it out.
            for (const e of fields(where)) {
              const text = hasWords(e) && isSecret(e) ? held(e).trim() : '';
              if (text.length > 5 && !secrets.has(text)) { secrets.add(text); all = null; }
            }
            if (!wasTurn) return;
            for (const e of fields()) {
              if (!mine.has(e) || !hasWords(e)) continue;
              const text = held(e);
              if (e.type === 'password' || passwords.has(e)) {
                if (text.length > 3 && !secrets.has(text)) { secrets.add(text); all = null; }
                continue;
              }
              const old = now.get(e) ?? '';
              if (old === text) continue;
              // A page empties its fields when it has sent them. Its words still count.
              if (!(text && (text.startsWith(old) || old.startsWith(text)))) linesOf(old).forEach(l => typed.add(l));
              now.set(e, text);
              all = null;
              news = true;
            }
          };
          // Fields come and go while a person signs in, so they are looked at while something is typed as well.
          const listen = () => {
            for (const root of roots()) {
              if (root === document || root.nodeType === 9) {
                root.addEventListener('input', note, true);
                root.addEventListener('change', note, true);
              }
            }
          };
          const note = event => {
            const e = event.composedPath?.()[0] || event.target;
            if (!before || !e?.matches) return;
            const field = isField(e) ? e : e.closest?.('[contenteditable]');
            if (!field) return;
            mine.add(field);
            remember();
            tell?.();
          };
          let tell = null;
          const know = words => {
            for (const word of words) if (!heard.has(word)) { heard.add(word); all = null; }
            if (words.length) wasTurn = true;
          };
          /// Pages do not repeat passwords, so those stay here.
          const told = () => ({ page: String(performance.timeOrigin), words: [...new Set([...typed, ...[...now.values()].flatMap(linesOf)])].filter(w => !secrets.has(w)).slice(0, 400) });
          const turn = async () => {
            if (!before) {
              before = new Map(fields().map(e => [e, held(e)]));
              wasTurn = true;
              isBack = false;
              listen();
            }
            if (!news) await new Promise(done => { tell = done; setTimeout(done, 15000); });
            tell = null;
            news = false;
            return told();
          };
          const takeBack = () => {
            // Another page than the one that was handed over: whatever is filled in there may be the person's.
            if (!before && isBack) return;
            isBack = true;
            for (const e of fields()) {
              const old = before ? before.get(e) : e.type === 'checkbox' || e.type === 'radio' || e.tagName === 'SELECT' ? held(e) : '';
              if (held(e) !== (old ?? '')) mine.add(e);
            }
            before = null;
            wasTurn = true;
            remember();
          };

          // MARK: What is wrong

          const problems = () => {
            const found = [], add = (kind, what, detail) => { if (found.length < 40) found.push({ kind, what: clean(what, 200), detail: clean(detail, 200) }); };
            const about = performance.getEntriesByType('navigation')[0];
            if (about?.responseStatus >= 400) add('page', hideIn(location.href), String(about.responseStatus));
            if (!navigator.onLine) add('offline', '', '');
            for (const e of document.images) if (e.currentSrc && e.complete && !e.naturalWidth) add('picture', hideIn(e.currentSrc), e.alt);
            for (const e of document.querySelectorAll('link[rel~=stylesheet][href]')) if (!e.sheet && !e.disabled) add('style', hideIn(e.href), '');
            for (const e of globalThis.nuaTrouble || []) add(e.kind, e.kind === 'error' ? e.what : hideIn(e.what), e.detail);
            for (const e of performance.getEntriesByType('resource')) if (e.responseStatus >= 400) add('request', hideIn(e.name), String(e.responseStatus));
            if (!navigator.cookieEnabled) add('cookies', '', '');
            const text = document.body?.innerText.trim() ?? '';
            if (!text && !document.querySelector('img, canvas, video, svg, iframe')) add('empty', '', '');
            const seen = new Set();
            // One line for each address, with the words that say the most about it.
            return found.filter(f => { const key = f.what || f.kind; return !seen.has(key) && seen.add(key); });
          };
          const uncover = () => {
            for (const [e, style] of covers) if (style === null) e.removeAttribute('style'); else e.setAttribute('style', style);
            covers = [];
          };

          // MARK: Selected text

          let kept = null;
          const selection = () => {
            const e = document.activeElement;
            if (e && e.matches('textarea, input') && !isSecret(e) && !mine.has(e)) {
              try {
                if (e.selectionStart !== e.selectionEnd) {
                  kept = { field: e, from: e.selectionStart, to: e.selectionEnd };
                  return JSON.stringify({ text: e.value.slice(e.selectionStart, e.selectionEnd), canReplace: !e.readOnly && !e.disabled });
                }
              } catch {}
            }
            const now = getSelection();
            if (!now || now.isCollapsed || !now.rangeCount) return '';
            const range = now.getRangeAt(0), host = range.commonAncestorContainer;
            const editor = (host.nodeType === 1 ? host : host.parentElement)?.isContentEditable;
            kept = { range: range.cloneRange() };
            const box = range.getBoundingClientRect();
            return JSON.stringify({ text: now.toString(), canReplace: !!editor, box: [box.left, box.top, box.width, box.height] });
          };
          const replaceSelection = text => {
            if (!kept) return false;
            if (kept.field) {
              kept.field.focus({ preventScroll: true });
              kept.field.setRangeText(text, kept.from, kept.to, 'select');
              kept.field.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: 'insertReplacementText', data: text }));
              return true;
            }
            const now = getSelection();
            now.removeAllRanges();
            now.addRange(kept.range);
            return document.execCommand('insertText', false, text);
          };

          // MARK: The demo

          const named = (text, isLink) => [...document.querySelectorAll(isLink ? 'a[href]' : 'h1, h2, h3')]
            .find(e => e.textContent.trim().toLowerCase() === text.toLowerCase() && e.getClientRects().length > 0);
          const revealText = async (text, isLink, isCalm) => { const e = named(text, isLink); return e ? await reveal(e, isCalm) : null; };
          const clickText = text => { const e = named(text, true); e?.click(); return !!e; };

          return {
            locate, appears, stopWaiting, looking, handled, hideOne, spoken, targetAt, targetOf, recorded, stopRecording, focused, markTarget,
            ready, aim, pressed, begin, landed, beforeReturn, returnByScript, entry, chosen, isSwitched, path, around,
            checks,
            write, html, links, has, pull, lists, hideBars, film, filmGoesOn, read, factsOf: report, act, press, type, pressReturn, choose, upload, element, reveal, find, scroll, settle, cover, uncover, privateParts,
            turn, takeBack, know, told, typePrivately, problems, signInPart, signIn, clearSignIn,
            selection, replaceSelection, revealText, clickText
          };
        })();
        """#
}
