/// Where a picture that is kept must show nothing. Unlike `cover` it changes nothing in the page, so nobody sees it blink
/// and the page cannot notice: the places are painted over in the picture.
extension PageScript {
    /// What was private on an earlier page of the same site comes along, because pages like to say it again.
    /// With `isAsked` it also says all its text, so the app can look for what another site keeps private. That word itself
    /// is never told to this one.
    static let privateParts = call("return JSON.stringify($.privateParts(JSON.parse(known), isAsked));")

    static let replayTools = #"""
        // MARK: What a kept picture must not show

        /// Everything that was ever in a private field of this page.
        const keptSecrets = new Set();
        const seesClosed = /Chrome\//.test(navigator.userAgent);
        const tight = text => (text || '').normalize('NFKC').replace(/[\s\u200b\u00ad.\-–—_\/|·•]+/g, '').toLowerCase();
        const privateParts = (known, isAsked) => {
          // In doubt there is no picture: when two fingers made the page larger, the places are others than it says, and
          // a page with too many parts was not looked through.
          if (Math.abs((window.visualViewport?.scale ?? 1) - 1) > 0.001) return null;
          const everywhere = roots(5000);
          if (!everywhere.isWhole) return null;
          remember(everywhere);
          const boxes = [], labelled = [];
          /// In the measure of the outermost page this script runs in, through frames of the same site.
          const placeOf = r => {
            let [x, y, w, h] = [r.left, r.top, r.width, r.height];
            return view => {
              while (view && view !== window && view.frameElement) {
                const frame = view.frameElement, box = frame.getBoundingClientRect();
                const sx = frame.offsetWidth ? box.width / frame.offsetWidth : 1, sy = frame.offsetHeight ? box.height / frame.offsetHeight : 1;
                x = box.left + (x + frame.clientLeft) * sx; y = box.top + (y + frame.clientTop) * sy; w *= sx; h *= sy;
                view = view.parent;
              }
              return [x, y, w, h].map(n => Math.round(n * 100) / 100);
            };
          };
          const boxOf = e => { const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0 ? placeOf(r)(e.ownerDocument.defaultView) : null; };
          const add = e => { const box = boxOf(e); if (box) boxes.push(box); };
          /// How long a private word is, is private too. The size of what it stands in tells it, the place of what comes
          /// after it, and how many lines there are. So a cover goes over the whole width of the page, and down to its
          /// end where the height could tell something.
          const band = (e, r, isTall) => {
            if (!(r.width > 0 && r.height > 0)) return;
            const [, y, , h] = placeOf(r)(e.ownerDocument.defaultView);
            boxes.push([0, y, innerWidth, isTall ? Math.max(h, innerHeight - y) : h]);
          };
          const all = fields(everywhere);
          for (const e of all) {
            if (e.type === 'password') passwords.add(e);
            // One letter in each box is how codes are asked for.
            const isPart = e.maxLength === 1 && e.matches('input');
            const isPrivate = isSecret(e) || mine.has(e) || isPart;
            if (isPrivate) {
              addField(e);
              if (hasWords(e) && !isPart) {
                const text = tight(held(e));
                if (text.length > 2) keptSecrets.add(text);
              }
            } else {
              const box = boxOf(e);
              // The app knows more words for such fields than this script does.
              if (box) labelled.push({ box, label: nameOf(e), type: (e.type || '').toLowerCase(), hint: e.getAttribute('autocomplete') || '', text: hasWords(e) ? tight(held(e)).slice(0, 200) : '' });
            }
          }
          const parts = all.filter(e => e.maxLength === 1 && e.matches('input')).map(held).join('');
          if (parts.length > 3) keptSecrets.add(tight(parts));
          const search = [...new Set([...keptSecrets, ...known, ...words().map(tight)])].filter(t => t.length > 2);
          const says = text => { const t = tight(text); return !!t && search.some(s => s.length > 3 ? t.includes(s) : t === s); };
          /// What has several lines can grow with its text.
          const addField = e => band(e, e.getBoundingClientRect(), !e.matches('input, select'));
          const deepest = e => {
            const inner = [...e.children].filter(c => says(c.textContent));
            // Words that begin in one part and end in the next belong to what is around both.
            if (inner.length) { for (const c of inner) deepest(c); if (![...e.childNodes].some(n => n.nodeType === 3 && says(n.data))) return; }
            const range = e.ownerDocument.createRange();
            range.selectNodeContents(e);
            const lines = [...range.getClientRects()].filter(r => r.width > 0 && r.height > 0);
            // The next one begins below the middle of the first.
            const isTall = lines.some(r => r.top > lines[0].top + lines[0].height / 2);
            band(e, range.getBoundingClientRect(), isTall);
            band(e, e.getBoundingClientRect(), isTall);
          };
          const frames = [], ways = [];
          for (const root of everywhere) {
            if (search.length) {
              for (const e of root.nodeType === 9 ? [root.body].filter(Boolean) : [...root.children]) if (says(e.textContent)) deepest(e);
              for (const e of root.querySelectorAll('input, textarea, select, img[alt], [placeholder]')) {
                if (says(e.value) || says(e.alt) || says(e.placeholder) || e.tagName === 'SELECT' && says(e.selectedOptions[0]?.text)) addField(e);
              }
            }
            for (const e of root.querySelectorAll('iframe, frame, object, embed')) {
              let isOpen = false;
              try { isOpen = !!e.contentDocument; } catch {}
              const box = isOpen ? null : boxOf(e);
              if (!box) continue;
              frames.push(box);
              // Which frame it is, as the frame itself says it too. Empty for what has none, such as a plugin.
              let way = '';
              try { if (e.contentWindow) way = [...pathOf(e.ownerDocument.defaultView), numberIn(e.contentWindow, e.ownerDocument.defaultView)].join('/'); } catch {}
              ways.push(way);
            }
            // A part that lets nobody look into it. It may have a field. Our Chromium shows its closed parts to us, WebKit
            // never does.
            for (const e of root.querySelectorAll('*')) if (e.localName.includes('-') && !e.shadowRoot && (!e.childNodes.length || !seesClosed && e.matches(':defined'))) add(e);
          }
          let whole = '', short = [];
          if (isAsked) {
            for (const root of everywhere) {
              const base = root.nodeType === 9 ? root.documentElement : root;
              if (!base) continue;
              const own = [...root.querySelectorAll('input, textarea, img[alt], [placeholder]')].flatMap(e => [e.value, e.alt, e.placeholder]);
              const walker = (root.ownerDocument || root).createTreeWalker(base, 4);
              while (walker.nextNode()) own.push(walker.currentNode.data);
              const pieces = own.filter(t => typeof t === 'string').map(tight).filter(Boolean);
              whole += pieces.join('') + '\n';
              for (const t of pieces) if (t.length <= 3) short.push(t);
            }
            if (whole.length > 2e6) return null;
          }
          return { whole, short: [...new Set(short)], width: innerWidth, height: innerHeight, scroll: Math.round(scrollY), ways, page: String(performance.timeOrigin), boxes, frames, fields: labelled, words: [...keptSecrets].slice(0, 60) };
        };
        """#
}
