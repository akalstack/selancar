/// What a button is about to send, as it stands on the page now. It is for the person's card and for nobody else, and it is
/// compared once more at the moment of the click.
extension PageScript {
    static let draftTools = #"""
        // MARK: What would be sent

        const mostLetters = 20000;
        const fieldKinds = [
          ['account', /^\W*(from|sender|von|absender|dari|pengirim|posting as)\b/i],
          ['recipient', /^\W*(to|cc|bcc|recipients?|send to|an|empfänger|kepada|ke|penerima|tembusan)\b|recipient|empfänger|penerima/i],
          ['subject', /subject|betreff|subjek|perihal|\btitle\b|\btitel\b|\bjudul\b/i],
          ['when', /\b(date|time|starts?|ends?|when|datum|uhrzeit|beginn|ende|wann|tanggal|waktu|mulai|selesai)\b/i]
        ];
        const messageWords = /message|comment|reply|\bpost\b|text|nachricht|kommentar|antwort|pesan|komentar|balas/i;
        const mails = text => [...new Set((text || '').match(/[\p{L}\p{N}._%+'-]+@[\p{L}\p{N}-]+(?:\.[\p{L}\p{N}-]+)+/gu) || [])];
        const fileName = /[^\s\/\\:*?"<>|][^\/\\:*?"<>|\n]{0,120}\.[a-z0-9]{2,5}\b/i;

        /// Everything in it, also inside open parts of the page that have a tree of their own.
        const deep = root => {
          const all = [];
          const walk = node => {
            for (const e of node.children) { all.push(e); if (e.shadowRoot) walk(e.shadowRoot); walk(e); }
          };
          walk(root);
          return all;
        };
        /// A person can see it. Looks at everything around it as well, because a page can hide a whole box.
        const isInSight = e => {
          if (isDrawnOver(e)) return true;
          if (!isShown(e) || e.checkVisibility && !e.checkVisibility({ opacityProperty: true, visibilityProperty: true })) return false;
          const box = e.getBoundingClientRect(), view = windowOf(e);
          if (box.width < 3 || box.height < 3) return false;
          if (box.left + view.scrollX > view.document.documentElement.scrollWidth) return false;
          for (let up = e.parentElement; up && up !== e.ownerDocument.body; up = up.parentElement) {
            const style = view.getComputedStyle(up);
            if (Number(style.opacity) < 0.05) return false;
            if (style.overflowX === 'visible' && style.overflowY === 'visible') continue;
            const around = up.getBoundingClientRect();
            if (around.width < 3 || around.height < 3) return false;
            // What can be scrolled to can be seen. What is cut off cannot.
            const isCut = (from, to, start, end, way) => way === 'hidden' && (to <= start + 1 || from >= end - 1) || way === 'clip' && (to <= start + 1 || from >= end - 1);
            if (isCut(box.left, box.right, around.left, around.right, style.overflowX) || isCut(box.top, box.bottom, around.top, around.bottom, style.overflowY)) return false;
          }
          return true;
        };
        const kindOf = (e, label) => {
          const says = [label, e.name, e.id].filter(Boolean);
          for (const [kind, words] of fieldKinds) if (says.some(s => words.test(s))) return kind;
          if (['date', 'time', 'datetime-local', 'month', 'week'].includes(e.type)) return 'when';
          if (e.type === 'email') return 'recipient';
          return e.tagName === 'TEXTAREA' || isEditor(e) || says.some(s => messageWords.test(s)) ? 'text' : 'field';
        };

        const draftOf = e => {
          const { area, form } = areaOf(e);
          if (!area) return null;
          const parts = [], gaps = [], editors = [];
          const add = (kind, label, text, isHidden, isOwn) => {
            let words = hide(text || '').trim();
            if (!words) return;
            if (words.length > mostLetters) {
              gaps.push({ kind: 'rest', what: '', count: words.length - mostLetters });
              words = words.slice(0, mostLetters);
            }
            if (!isOwn && parts.some(p => p.kind === kind && p.text === words && p.hidden === !!isHidden && (p.label === label || kind === 'attachment'))) return;
            parts.push({ kind, label: clean(label, 80), text: words, hidden: !!isHidden, own: !!isOwn });
          };
          const editor = (e, label, isHidden, isOwn) => {
            editors.push(e);
            add(kindOf(e, label), label, e.innerText || e.textContent, isHidden, isOwn);
            // Words in the text that nobody sees go out with it.
            const unseen = isHidden ? [] : [...e.querySelectorAll('*')].filter(p => [...p.childNodes].some(n => n.nodeType === 3 && n.data.trim()) && !isInSight(p));
            add('text', label, unseen.map(p => p.textContent).join('\n'), true);
            for (const picture of [...e.querySelectorAll('img')].slice(0, 20)) if (hasBox(picture)) add('attachment', '', picture.alt || 'Picture');
          };
          const all = deep(area), own = new Set([...form?.elements || []].filter(f => !area.contains(f)));
          const fields = [...all, ...own].filter(f => isField(f) || f.matches('input[type=hidden]'));
          let values = 0;
          for (const f of fields.slice(0, 200)) {
            if (f.type === 'hidden') {
              if (!f.value.trim()) continue;
              const found = mails(f.value), label = f.name || f.id;
              if (found.length) add('recipient', label, found.join(', '), true); else values += 1;
              continue;
            }
            const isIt = f === e, label = nameOf(f), unseen = !isIt && !isInSight(f);
            if (f.type === 'checkbox' || f.type === 'radio') { if (f.checked) add('field', label, 'on', unseen); continue; }
            if (f.type === 'file') { for (const file of f.files || []) add('attachment', '', file.name); continue; }
            if (isSecret(f) || mine.has(f)) { add('field', label, f.value || isEditor(f) && f.textContent ? valueOf(f) || '(filled in)' : '', unseen, isIt); continue; }
            if (isEditor(f)) { editor(f, label, unseen, isIt); continue; }
            const words = f.tagName === 'SELECT' ? [...f.selectedOptions].map(o => o.text).join(', ') : f.value, kind = kindOf(f, label);
            // An address in a field of any other name is somebody who may get it.
            add(kind === 'field' && mails(words).join('') === words.trim() ? 'recipient' : kind, label, words, unseen, isIt);
          }
          if (fields.length > 200) gaps.push({ kind: 'fields', what: '', count: fields.length - 200 });
          if (values) gaps.push({ kind: 'hiddenValues', what: '', count: values });

          // Recipients are often small boxes with a name, and the address only stands behind it.
          const isInEditor = e => editors.some(editor => editor !== e && editor.contains(e));
          const isKnown = mail => parts.some(p => p.text.toLowerCase().includes(mail.toLowerCase()));
          for (const box of all) {
            if (isInEditor(box) || isField(box)) continue;
            const behind = ['email', 'data-email', 'data-hovercard-id', 'data-address'].flatMap(name => mails(box.getAttribute(name)));
            for (const mail of behind) if (!isKnown(mail)) add('recipient', '', mail, !isInSight(box));
            const says = [...box.childNodes].filter(n => n.nodeType === 3).map(n => n.data).join(' ');
            for (const mail of says.includes('@') ? mails(says) : []) if (!isKnown(mail)) add('recipient', '', mail, !isInSight(box));
            const names = [box.getAttribute('aria-label'), box.getAttribute('title'), box.getAttribute('download')].filter(Boolean);
            const isFile = box.matches('a[download], [data-attachment], [class*="attachment" i]') || names.some(n => /attach|anhang|lampiran/i.test(n));
            const file = isFile && [box.getAttribute('download'), box.innerText, ...names].map(t => (t || '').match(fileName)?.[0]).find(Boolean);
            if (file && !box.querySelector('[data-attachment], [class*="attachment" i]')) add('attachment', '', clean(file, 160));
            if (box.tagName === 'IFRAME' && hasBox(box)) {
              let inside = null;
              try { inside = box.contentDocument; } catch {}
              if (!inside) gaps.push({ kind: 'frame', what: box.src, count: 0 });
              else if (inside.designMode === 'on' || inside.body?.isContentEditable) editor(inside.body, nameOf(box) || box.title || '', !isInSight(box));
            } else if (box.tagName === 'CANVAS' && hasBox(box)) gaps.push({ kind: 'drawing', what: '', count: 0 });
            // Our engine lets this script into what a page closed, but only fields are looked for there, not other words.
            else if (box.localName.includes('-') && (box.shadowRoot ? box.shadowRoot.mode === 'closed' : !box.childNodes.length) && hasBox(box)) gaps.push({ kind: 'closed', what: '', count: 0 });
          }
          if (!parts.some(p => p.kind === 'account')) {
            // Many sites name the account only on the button of its menu.
            const menus = [...document.querySelectorAll('[aria-label*="@"], [title*="@"]')].slice(0, 200)
              .map(m => m.getAttribute('aria-label') || m.title).filter(t => /account|konto|akun/i.test(t)).flatMap(mails);
            if (new Set(menus).size === 1) add('account', '', menus[0]);
          }
          return { parts, gaps };
        };
        /// The same draft as on the card. A field that is being typed into has other words than before.
        const isSameDraft = (e, draft) => {
          if (!draft) return true;
          const now = draftOf(e), others = d => ({ parts: d.parts.filter(p => !p.own), gaps: d.gaps });
          return !!now && same(others(now), others(draft));
        };
        const isSamePurchase = (e, purchase) => !purchase || same(purchaseOf(e), purchase);
        const isSameElement = (e, facts) => {
          const { draft, purchase, ...rest } = facts;
          return same(factsOf(e), rest) && isSameDraft(e, draft) && isSamePurchase(e, purchase);
        };
        """#
}
