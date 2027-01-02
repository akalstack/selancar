/// Finding things on a page for a macro, and noticing when one appears. No AI is involved.
///
/// A page without a macro never gets any of this.
extension PageScript {
    /// Looks once. Says what it found and how sure it is.
    static let locate = call("return JSON.stringify($.locate(JSON.parse(target)));")
    /// Waits until one of these is there to be pressed. It costs nothing while the tab is hidden, and little otherwise.
    static let appears = call("return JSON.stringify(await $.appears(JSON.parse(targets)));")
    static let stopWaiting = call("$.stopWaiting(); return '';")
    /// This one was dealt with. It counts again once it was gone.
    static let handled = call("$.handled(id, isDone); return '';")
    static let hideOne = call("return $.hideOne(id) ? 'done' : 'changed';")
    /// A frame around it for a moment. The page's own style stays as it is.
    static let markTarget = call("await $.markTarget(JSON.parse(target)); return '';")
    static let wordsOf = call("return JSON.stringify($.spoken(id));")
    /// What is at a point of the page, as something a macro can find again.
    static let targetAt = call("return JSON.stringify($.targetAt(x, y));")
    static let targetOf = call("return JSON.stringify($.targetOf($.element(id)));")
    /// The field in use, if there is one.
    static let focused = call("return $.focused();")
    static let escape = call(
        """
        const e = document.activeElement || document.body, key = { key: 'Escape', code: 'Escape', keyCode: 27, bubbles: true, cancelable: true, composed: true };
        e.dispatchEvent(new KeyboardEvent('keydown', key));
        e.dispatchEvent(new KeyboardEvent('keyup', key));
        return '';
        """)
    /// The next things the person does on the page.
    static let recorded = call("return JSON.stringify(await $.recorded());")
    static let stopRecording = call("$.stopRecording(); return '';")

    static let macroTools = #"""
        // MARK: Macros

        /// Words without signs and case, so "Skip ▸" is "skip".
        const plain = text => (text || '').toLowerCase().replace(/[^\p{L}\p{N}' ]+/gu, ' ').replace(/\s+/g, ' ').trim();
        const partsOf = name => name.split(' | ').map(plain).filter(Boolean);
        const kinds = { button: 'press', link: 'press', textField: 'field', searchField: 'field', textArea: 'field' };
        const isKind = (role, wanted) => role === wanted || !!kinds[role] && kinds[role] === kinds[wanted];
        /// The heading of what is around it, or the words right before it.
        const nearOf = e => {
          const area = e.closest('dialog, [role=dialog], [role=alertdialog], form, fieldset, article, section, li, tr');
          const title = area?.querySelector('h1, h2, h3, h4, legend, [role=heading]') || area?.querySelector('th, td, b, strong');
          if (title && !title.contains(e) && textOf(title)) return clean(textOf(title), 120);
          for (let up = e, i = 0; up && i < 4; up = up.parentElement, i++) {
            for (let old = up.previousElementSibling; old; old = old.previousElementSibling) {
              const text = isShown(old) ? textOf(old) : '';
              if (text) return clean(text, 120);
            }
          }
          return '';
        };
        const canBeUsed = e => isShown(e) && hasBox(e) && !e.disabled && e.getAttribute('aria-disabled') !== 'true' && !e.closest('[inert], [aria-hidden=true]');
        const usable = () => roots().flatMap(root => [...root.querySelectorAll(interactive)]);
        /// Things a page made into a button without saying so.
        const drawn = names => roots().flatMap(root => [...root.querySelectorAll('div, span, img, li, p, i, svg')])
          .filter(e => isHTML(e) && e.textContent.length < 200 && partsOf(quickName(e)).some(p => names.has(p)) &&
            windowOf(e).getComputedStyle(e).cursor === 'pointer' && !e.closest(interactive) && !e.querySelector(interactive))
          .filter((e, i, all) => !all.some(o => o !== e && o.contains(e)));
        /// Cheap, and says no for nearly everything on a page.
        const quickName = e => [e.getAttribute('aria-label'), e.title, e.alt, e.placeholder, ['button', 'submit', 'reset'].includes(e.type) ? e.value : '',
          e.textContent.length < 300 ? e.textContent : ''].filter(Boolean).join(' | ');
        const wordsFrom = target => new Set(target.names.flatMap(partsOf));

        /// How well a name fits: 2 is the same, 1 is the same but for its numbers, as in "Skip in 5".
        const fitsName = (e, names, pattern) => {
          const quick = partsOf(quickName(e));
          const parts = quick.some(p => names.has(p) || pattern.has(numberless(p))) ? quick : e.matches('input, textarea, select') || e.getAttribute('aria-labelledby') || !quick.length ? partsOf(nameOf(e)) : quick;
          // Routines from before 0.2.1 know a menu in its label by all its choices too.
          if (e.matches('select, textarea') && e.labels) parts.push(...[...e.labels].map(l => plain(clean(l.innerText || l.textContent, 200))).filter(Boolean));
          return parts.some(p => names.has(p)) ? 2 : parts.some(p => numberless(p) && pattern.has(numberless(p))) ? 1 : 0;
        };
        const numberless = text => text.replace(/\d+/g, '').replace(/\s+/g, ' ').trim();

        const locate = target => {
          const names = wordsFrom(target), pattern = new Set([...names].map(numberless).filter(n => n.length > 2));
          const near = plain(target.near);
          const right = usable().filter(e => isKind(roleOf(e), target.role));
          let best = 0, found = [];
          const add = (e, fit) => { if (fit > best) { best = fit; found = []; } if (fit && fit === best) found.push(e); };
          if (names.size) for (const e of right) { const fit = fitsName(e, names, pattern); if (fit && canBeUsed(e)) add(e, fit); }
          if (!found.length && names.size && kinds[target.role] === 'press') for (const e of drawn(names)) if (canBeUsed(e)) add(e, 2);
          // Text that is copied or hidden is often no button.
          if (!found.length && target.role === 'other') {
            const all = roots().flatMap(root => [...root.querySelectorAll('body *')]).filter(e => isHTML(e) && !skipped.has(e.tagName) && canBeUsed(e));
            found = all.filter(e => e.textContent.length < 400 && partsOf(textOf(e)).some(p => names.has(p)));
            found = found.filter(e => !found.some(o => o !== e && e.contains(o)));
            // What is copied has other words each time. What stands before it stays.
            if (!found.length && near) found = all.filter(e => !e.children.length && textOf(e) && plain(nearOf(e)) === near);
          }
          let how = found.length ? 'name' : '';
          if (!found.length && near) {
            // It has another name now. Only what stands at the same place among the same words is taken for it.
            found = right.filter(e => canBeUsed(e) && plain(nearOf(e)) === near);
            how = found.length ? 'place' : '';
          }
          if (!found.length) return { state: 'none' };
          let one = found[0], isSure = found.length === 1;
          if (found.length > 1) {
            const beside = near ? found.filter(e => plain(nearOf(e)) === near) : [];
            if (beside.length === 1) { one = beside[0]; isSure = true; }
            else { const rest = beside.length ? beside : found; one = rest[Math.min(target.place || 0, rest.length - 1)]; }
          }
          return { state: how, id: idOf(one), count: found.length, isSure, name: nameOf(one) };
        };

        // MARK: Waiting for something

        let waitEnd = null;
        const done = new Set();
        /// What looking has cost since the last time somebody waited here, for our checks.
        const looking = { count: 0, spent: 0, since: 0 };
        const handled = (id, isDone) => { const e = byID.get(id)?.deref(); if (e) isDone ? done.add(e) : done.delete(e); };
        const stopWaiting = () => waitEnd?.({ state: 'stopped' });
        const appears = targets => new Promise(tell => {
          stopWaiting();
          const looks = targets.map(t => ({ target: t, names: wordsFrom(t) }));
          let timer = 0, last = -1e9, cost = 0;
          Object.assign(looking, { count: 0, spent: 0, since: performance.now() });
          const end = answer => {
            clearTimeout(timer);
            watcher.disconnect();
            removeEventListener('scroll', soon, true);
            document.removeEventListener('visibilitychange', seen);
            waitEnd = null;
            tell(answer);
          };
          const look = () => {
            timer = 0;
            const start = performance.now();
            for (const e of done) if (!e.isConnected || !canBeUsed(e)) done.delete(e);
            for (const [index, { target }] of looks.entries()) {
              const found = locate(target);
              if (found.state === 'name' && !done.has(byID.get(found.id)?.deref())) return end({ state: 'there', index, id: found.id });
            }
            last = performance.now();
            cost = last - start;
            looking.count++;
            looking.spent += cost;
          };
          // The more a look costs, the rarer it is: about 1 percent of the time at the most.
          const soon = () => {
            if (timer || document.hidden) return;
            timer = setTimeout(look, Math.max(60, Math.max(400, cost * 100) - (performance.now() - last)));
          };
          const watch = () => watcher.observe(document, {
            childList: true, subtree: true, attributes: true, attributeFilter: ['class', 'style', 'hidden', 'disabled', 'open', 'aria-hidden', 'aria-label', 'aria-disabled']
          });
          const seen = () => {
            if (document.hidden) { watcher.disconnect(); clearTimeout(timer); timer = 0; } else { watch(); soon(); }
          };
          const watcher = new MutationObserver(soon);
          waitEnd = end;
          document.addEventListener('visibilitychange', seen);
          addEventListener('scroll', soon, true);
          seen();
        });

        const hideOne = id => {
          const e = element(id);
          e.style.setProperty('display', 'none', 'important');
          return !hasBox(e);
        };
        const markTarget = async target => {
          const e = byID.get(locate(target).id)?.deref();
          if (!e) return;
          await reveal(e, true);
          const line = { outline: '3px solid #2f7bff', outlineOffset: '3px' };
          e.animate([line, line], { duration: 2500 });
        };
        const spoken = id => {
          const e = element(id);
          if (isSecret(e) || mine.has(e)) throw new Error('secret');
          return { text: hide(isField(e) ? String(e.value ?? textOf(e)) : (e.innerText || e.textContent || '')).trim().slice(0, 20000), href: e.closest('a[href]')?.href || '' };
        };

        const focused = () => {
          let e = document.activeElement;
          while (e?.shadowRoot?.activeElement) e = e.shadowRoot.activeElement;
          return e && isField(e) ? String(idOf(e)) : '';
        };

        // MARK: Making one

        const targetOf = e => {
          const role = e.matches(interactive) || isField(e) ? roleOf(e) : windowOf(e).getComputedStyle(e).cursor === 'pointer' ? 'button' : 'other';
          const name = role === 'other' ? textOf(e) : nameOf(e), target = { role, names: name ? [name] : [], near: nearOf(e), place: 0 };
          const found = locate(target);
          if (found.count > 1) {
            const names = wordsFrom(target), near = plain(target.near);
            const same = usable().filter(o => isKind(roleOf(o), role) && canBeUsed(o) && fitsName(o, names, new Set()));
            const beside = same.filter(o => plain(nearOf(o)) === near);
            target.place = Math.max(0, (beside.length > 1 ? beside : same).indexOf(e));
          }
          // The app knows other words for such fields. This is what the page's own code says about it.
          const isPrivate = (isField(e) || isEditor(e)) && (isSecret(e) || passwords.has(e) || mine.has(e) || e.maxLength === 1);
          return { target, facts: factsOf(e), isPrivate };
        };
        const pressable = e => e?.closest?.(interactive) || (() => {
          let up = e;
          while (up?.parentElement && windowOf(up).getComputedStyle(up.parentElement).cursor === 'pointer') up = up.parentElement;
          return up;
        })();
        const targetAt = (x, y) => {
          let hit = hitAt(document, x, y);
          while (hit && (hit.tagName === 'IFRAME' || hit.tagName === 'FRAME')) {
            let inside = null;
            try { inside = hit.contentDocument; } catch {}
            if (!inside) return { state: 'frame' };
            const box = hit.getBoundingClientRect();
            [x, y] = [x - box.left - hit.clientLeft, y - box.top - hit.clientTop];
            hit = hitAt(inside, x, y);
          }
          const e = pressable(hit);
          return e && isHTML(e) && e !== e.ownerDocument.body ? { state: 'there', ...targetOf(e) } : { state: 'none' };
        };

        // MARK: Recording

        let steps = [], heardStep = null, ends = null;
        const stopRecording = () => { ends?.(); ends = null; steps = []; heardStep?.(); };
        const recorded = async () => {
          if (!ends) listenForSteps();
          if (!steps.length) await new Promise(tell => { heardStep = tell; setTimeout(tell, 15000); });
          heardStep = null;
          const said = steps;
          steps = [];
          return said;
        };
        const listenForSteps = () => {
          const all = [];
          const add = step => {
            // Letters of one field are one step.
            const old = steps[steps.length - 1];
            if (step.kind === 'type' && old?.kind === 'type' && old.id === step.id) steps.pop();
            if (steps.length < 200) steps.push(step);
            heardStep?.();
          };
          const on = (kind, hear) => {
            for (const root of roots()) if (root.nodeType === 9) {
              const listen = event => { if (event.isTrusted) hear(event, event.composedPath()[0]); };
              root.addEventListener(kind, listen, true);
              all.push(() => root.removeEventListener(kind, listen, true));
            }
          };
          // Before the page hears of it, since it may take the button away.
          on('click', (event, hit) => {
            if (!hit?.closest || hit.closest('option')) return;
            const label = hit.closest('label'), e = label?.control || pressable(hit);
            if (!e || !isHTML(e) || e === e.ownerDocument.body || e.tagName === 'HTML') return;
            if (takesText(e) || e.tagName === 'SELECT' || e.type === 'checkbox' || e.type === 'radio') return;
            const said = targetOf(e);
            if (said.target.role !== 'other') add({ kind: 'click', id: idOf(e), ...said });
          });
          on('input', (event, hit) => {
            const e = isField(hit) ? hit : hit?.closest?.('[contenteditable]');
            if (!e || !takesText(e) || e.tagName === 'SELECT' || e.type === 'file') return;
            const secret = isSecret(e);
            add({ kind: 'type', id: idOf(e), ...targetOf(e), text: secret ? '' : String(isEditor(e) ? e.innerText : e.value).slice(0, 2000), isSecret: secret });
          });
          on('change', (event, e) => {
            if (e.tagName === 'SELECT') add({ kind: 'choose', id: idOf(e), ...targetOf(e), text: e.selectedOptions[0]?.text.trim() || '' });
            else if (e.type === 'checkbox' || e.type === 'radio') add({ kind: 'choose', id: idOf(e), ...targetOf(e), text: e.checked ? 'on' : 'off' });
          });
          on('keydown', (event, hit) => {
            if (event.isComposing || event.metaKey || event.ctrlKey || event.altKey) return;
            const isLine = hit?.matches?.('input') && takesText(hit);
            if (event.key === 'Enter' && isLine) add({ kind: 'enter', id: idOf(hit), ...targetOf(hit) });
            else if (event.key === 'Escape') add({ kind: 'escape' });
          });
          ends = () => all.forEach(end => end());
        };
        """#
}
