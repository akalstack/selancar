/// What a page does when AI uses it with real presses and keys, as Chromium can send them.
///
/// The script finds the place, and stands guard there: right before the page hears of a press, the element is compared
/// once more. When it is another one by then, the page never hears of it.
extension PageScript {
    /// Compares everything before the first press or letter.
    static let ready = call("return $.ready(JSON.parse(ids), JSON.parse(expected));")
    /// Brings an element into view, and says where it can be pressed.
    static let aim = call("return JSON.stringify(await $.aim(id));")
    /// Ends the guard and says what became of the press: "done", "changed" or "nothing" when it never came.
    static let pressed = call("return $.pressed(id);")
    /// Puts the cursor into a field and marks what is in it. Empties nothing by itself.
    static let begin = call("return $.begin(id);")
    /// Compares what is in the field with what was typed, and puts it there the other way when nothing arrived.
    static let typed = call("return $.landed(id, text);")
    static let beforeReturn = call("return await $.beforeReturn(id);")
    static let returnByScript = call("return await $.returnByScript(id);")
    /// Which entry of a list has these words, and how many entries before it look the same.
    static let entry = call("return JSON.stringify($.entry(id, option));")
    static let chosen = call("return await $.chosen(id, option);")
    static let isSwitched = call("return $.isSwitched(id, option);")

    // MARK: Frames of other sites

    /// The way from the page to this frame, as numbers.
    static let path = call("return $.path().join('/');")
    /// A point of the frame with this number, as a point of the page around it. Empty when something covers it.
    static let around = call("return JSON.stringify($.around(index, x, y, isFree));")
    /// For a moment, no press reaches this frame. It is not the one that is meant.
    static let hold = """
        globalThis.selancarHold?.();
        const kinds = ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click'];
        const stop = event => { if (event.isTrusted) { event.preventDefault(); event.stopImmediatePropagation(); } };
        kinds.forEach(kind => addEventListener(kind, stop, true));
        const end = () => { kinds.forEach(kind => removeEventListener(kind, stop, true)); clearTimeout(timer); };
        const timer = setTimeout(end, 1500);
        globalThis.selancarHold = end;
        return '';
        """
    static let release = "globalThis.selancarHold?.(); return '';"

    static let inputTools = #"""
        // MARK: Real presses and keys

        /// Up through everything that holds it, also out of a component's own tree.
        const holds = (outer, inner) => {
          for (let e = inner; e; e = e.parentNode || e.host) if (e === outer) return true;
          return false;
        };
        const hitAt = (root, x, y) => {
          let hit = root.elementFromPoint(x, y);
          while (hit?.shadowRoot) {
            const inner = hit.shadowRoot.elementFromPoint(x, y);
            if (!inner || inner === hit) break;
            hit = inner;
          }
          return hit;
        };
        /// Whether a press on `hit` is a press on `e`, and not on a link that lies in it.
        const fits = (e, hit) => {
          if (!hit?.closest) return false;
          const label = hit.closest('label'), isLabel = label?.control === e;
          const isBox = e.matches('input[type=checkbox], input[type=radio]');
          // Many pages draw their own box over the real one.
          const area = holds(e, hit) ? e : isLabel ? label : isBox && e.parentElement && holds(e.parentElement, hit) ? e.parentElement : null;
          if (!area) return false;
          const inner = hit.closest(interactive);
          return !inner || inner === e || !holds(area, inner) || inner === area;
        };
        const isOn = (e, x, y) => {
          if (!fits(e, hitAt(e.ownerDocument, x, y))) return false;
          for (let view = windowOf(e); view !== window && view.frameElement; view = view.parent) {
            const frame = view.frameElement;
            [x, y] = outOf(frame, x, y);
            if (hitAt(frame.ownerDocument, x, y) !== frame) return false;
          }
          return true;
        };
        /// A point inside a frame, as a point of the document around it.
        const outOf = (frame, x, y) => {
          const box = frame.getBoundingClientRect(), style = windowOf(frame).getComputedStyle(frame);
          const wide = frame.offsetWidth ? box.width / frame.offsetWidth : 1, high = frame.offsetHeight ? box.height / frame.offsetHeight : 1;
          return [box.left + (frame.clientLeft + parseFloat(style.paddingLeft) + x) * wide, box.top + (frame.clientTop + parseFloat(style.paddingTop) + y) * high];
        };
        const outside = (e, x, y) => {
          for (let view = windowOf(e); view !== window && view.frameElement; view = view.parent) [x, y] = outOf(view.frameElement, x, y);
          return [x, y];
        };
        const tries = [[.5, .5], [.25, .5], [.75, .5], [.5, .25], [.5, .75], [.08, .5], [.92, .5], [.1, .15], [.9, .85]];
        const spotOn = e => {
          const view = windowOf(e);
          for (const place of [e, ...(e.labels || []), ...(getComputedStyle(e).display === 'contents' ? e.children : [])]) {
            for (const box of [...place.getClientRects()].slice(0, 6)) {
              const left = Math.max(0, box.left), right = Math.min(view.innerWidth, box.right);
              const top = Math.max(0, box.top), bottom = Math.min(view.innerHeight, box.bottom);
              if (right - left < 1 || bottom - top < 1) continue;
              for (const [i, j] of tries) {
                const x = left + (right - left) * i, y = top + (bottom - top) * j;
                if (isOn(e, x, y)) return [x, y];
              }
            }
          }
          return null;
        };

        /// What makes it the same element. Whether other fields are filled in changes while AI fills them in, and the
        /// words around it change under every pointer. In a dialog they say what the button does.
        const core = f => ({
          role: f.role, label: f.label, inputType: f.inputType, autocomplete: f.autocomplete, href: f.href, downloads: f.downloads,
          submits: f.submits, frameURL: f.frameURL, actionURL: f.form?.actionURL, isGet: f.form?.isGet, isCheck: !!f.isCheck
        });
        const takesText = e => isField(e) && !['checkbox', 'radio'].includes(e.type);
        const meant = new Map();
        const isSame = e => {
          const facts = meant.get(e);
          if (!facts || !e.isConnected) return false;
          const now = factsOf(e);
          return same(core(now), core(facts)) && (takesText(e) || !e.closest('dialog, [role=dialog], [role=alertdialog]') || now.context === facts.context) && isSameDraft(e, facts.draft) && isSamePurchase(e, facts.purchase);
        };
        const ready = (ids, expected) => {
          disarm();
          meant.clear();
          const elements = ids.map(element);
          if (hideIn(location.href) !== expected.url || !elements.every((e, i) => isSameElement(e, expected.elements[i]))) return 'changed';
          for (const e of elements) if (e.disabled || e.getAttribute('aria-disabled') === 'true') return 'disabled';
          elements.forEach((e, i) => meant.set(e, expected.elements[i]));
          return 'ready';
        };

        let guard = null;
        const disarm = () => { guard?.end(); guard = null; };
        const stand = (e, kinds, hear) => {
          disarm();
          const view = windowOf(e), now = { state: 'nothing' };
          const on = event => {
            if (!event.isTrusted) return;
            const says = hear(event, now);
            if (!says) return;
            if (says === 'pass') { now.state = 'done'; return; }
            event.preventDefault();
            event.stopImmediatePropagation();
            if (says === 'changed') now.state = 'changed';
          };
          kinds.forEach(kind => view.addEventListener(kind, on, true));
          now.end = () => kinds.forEach(kind => view.removeEventListener(kind, on, true));
          guard = now;
        };
        const still = async measure => {
          let last = measure();
          for (let i = 0; i < 40; i++) {
            await new Promise(done => setTimeout(done, 30));
            const now = measure();
            if (now === last) return;
            last = now;
          }
        };
        const aim = async id => {
          const e = element(id);
          const place = () => e.getBoundingClientRect(), where = () => { const box = place(); return `${box.left} ${box.top} ${box.width} ${box.height}`; };
          let at = null;
          for (const block of ['nearest', 'center', 'start', 'end']) {
            (hasBox(e) ? e : e.labels?.[0] || e).scrollIntoView({ block, inline: 'nearest', behavior: 'instant' });
            await still(where);
            if (!e.isConnected) return { state: 'changed' };
            at = spotOn(e);
            if (at) break;
          }
          if (!isSame(e)) return { state: 'changed' };
          if (!at) {
            // Nothing of it can be seen, and so nothing can lie over it.
            if (!hasBox(e) || Number(windowOf(e).getComputedStyle(e).opacity) < 0.05) return { state: 'nowhere' };
            const box = place(), over = hitAt(e.ownerDocument, box.left + box.width / 2, box.top + box.height / 2);
            const area = over?.closest('dialog, [role=dialog], [role=alertdialog], section, aside, form') || over;
            return { state: 'covered', by: area && !holds(area, e) ? clean(nameOf(area) || textOf(area), 80) : '' };
          }
          stand(e, ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click'], (event, now) => {
            // The person's own press somewhere else is theirs.
            if (Math.abs(event.clientX - at[0]) > 1.5 || Math.abs(event.clientY - at[1]) > 1.5) return null;
            if (now.state === 'changed') return 'stop';
            const isIt = fits(e, event.composedPath()[0]);
            if (now.state === 'nothing') return isIt && isSame(e) ? 'pass' : 'changed';
            if (event.type !== 'click') return null;
            // Many menus open or close when the button goes down. What lies there now was never meant.
            return !isIt ? 'stop' : isSame(e) ? 'pass' : 'changed';
          });
          const [x, y] = outside(e, ...at);
          return { state: 'ready', x, y };
        };
        // A number that is not known belongs to the page before, so the press led on to this one.
        const pressed = id => { const state = guard?.state ?? (byID.has(id) ? 'nothing' : 'done'); disarm(); return state; };

        const deepFocus = () => {
          let e = document.activeElement;
          for (;;) {
            let inner = e?.shadowRoot?.activeElement;
            if (!inner && e?.tagName === 'IFRAME') { try { inner = e.contentDocument?.activeElement; } catch {} }
            if (!inner) return e;
            e = inner;
          }
        };
        const kindsOfText = new Set(['text', 'search', 'email', 'url', 'tel', 'number', '']);
        /// Dates, colors and sliders have parts of their own, which the engine shows in a window of the Mac.
        const takesKeys = e => isEditor(e) || e.tagName === 'TEXTAREA' || e.tagName === 'INPUT' && kindsOfText.has(e.getAttribute('type')?.toLowerCase() ?? '') || e.type === 'text';
        /// Only the field itself takes the letters, wherever the page moves the cursor in between.
        const standAtKeys = e => stand(e, ['keydown', 'keypress', 'beforeinput'], (event, now) => {
          if (now.state === 'changed') return 'stop';
          return holds(e, event.composedPath()[0]) && !isSecret(e) && (now.state === 'done' || isSame(e)) ? 'pass' : 'changed';
        });
        /// Lists that open while typing need a moment.
        const beforeReturn = async id => {
          await new Promise(done => setTimeout(done, 60));
          const e = element(id);
          if (!isSame(e)) return 'changed';
          if (deepFocus() !== e && !holds(e, deepFocus())) return 'other';
          standAtKeys(e);
          return 'ready';
        };
        const returnByScript = async id => { const e = element(id); if (!isSame(e)) return 'changed'; await pressReturn(e); return 'done'; };
        const begin = id => {
          const e = element(id);
          disarm();
          if (isSecret(e)) throw new Error('secret');
          if (!isSame(e)) return 'changed';
          if (!takesKeys(e) || e.readOnly) return 'other';
          if (deepFocus() !== e && !holds(e, deepFocus())) e.focus({ preventScroll: true });
          if (deepFocus() !== e && !holds(e, deepFocus())) return 'other';
          if (isEditor(e)) {
            const range = e.ownerDocument.createRange(), selection = windowOf(e).getSelection();
            range.selectNodeContents(e);
            selection.removeAllRanges();
            selection.addRange(range);
          } else e.select();
          standAtKeys(e);
          return isEditor(e) ? textOf(e) === '' ? 'empty' : 'ready' : e.value === '' ? 'empty' : 'ready';
        };
        const landed = (id, text) => {
          const state = pressed(id);
          if (state === 'changed') return state;
          const e = element(id), now = isEditor(e) ? textOf(e) : e.value;
          const arrived = text.trim() === '' ? now.trim() === '' : now.trim() !== '';
          if (!arrived) { if (isSecret(e) || !isSame(e)) return 'changed'; put(e, text); }
          return 'done';
        };

        const shownIn = e => [...e.options].filter(o => windowOf(e).getComputedStyle(o).display !== 'none');
        const wordsOf = option => (option.label || option.text).replace(/\s+/g, ' ').trim();
        const entry = (id, option) => {
          const e = element(id);
          if (e.tagName !== 'SELECT') return { state: 'other' };
          const found = optionIn(e, option);
          if (!found) return { state: 'no option' };
          if (found.disabled || found.closest('optgroup')?.disabled) return { state: 'disabled' };
          if (found.selected && !e.multiple) return { state: 'done' };
          if (e.multiple || e.size > 1) return { state: 'other' };
          const words = wordsOf(found), all = shownIn(e);
          return { state: 'ready', words, number: all.slice(0, all.indexOf(found)).filter(o => wordsOf(o) === words).length };
        };
        // The list answers a moment after the press.
        const chosen = async (id, option) => {
          const e = element(id), found = optionIn(e, option);
          for (let i = 0; i < 40 && !found?.selected && isSame(e); i++) await new Promise(done => setTimeout(done, 20));
          return found?.selected ? 'done' : isSame(e) ? choose(e, option) || 'done' : 'changed';
        };
        const isSwitched = (id, option) => {
          const e = element(id), role = roleOf(e);
          if (role !== 'checkbox' && role !== 'radio') return 'no option';
          return (e.checked ?? (e.getAttribute('aria-checked') === 'true')) === wantsOn(option) ? 'done' : 'ready';
        };

        // MARK: Frames of other sites

        const numberIn = (inner, outer) => { for (let i = 0; i < outer.length; i++) if (outer[i] === inner) return i; return -1; };
        const path = () => pathOf(window);
        const pathOf = inner => {
          const way = [];
          for (let view = inner; view !== view.parent; view = view.parent) way.unshift(numberIn(view, view.parent));
          return way;
        };
        const around = (index, x, y, isFree) => {
          for (const root of roots()) for (const e of root.querySelectorAll('iframe, frame')) {
            if (e.contentWindow !== window[index]) continue;
            [x, y] = outOf(e, x, y);
            return !isFree || hitAt(e.ownerDocument, x, y) === e ? [x, y] : null;
          }
          return null;
        };
        """#
}
