/// What a press would buy, as the page shows it now: what it costs, what comes with it, where it goes and how it is paid.
/// Like the draft of a letter it is for the person's card, and compared once more at the moment of the click. What cannot
/// be read for sure is said and never guessed.
extension PageScript {
    static let purchaseTools = #"""
        // MARK: What would be bought

        const currency = String.raw`(?:(?:US|A|C|NZ|HK|S|R|NT)?\$|€|£|¥|₹|₩|₽|₺|₫|฿|₱|zł|kr\.?|Rp\.?|CHF|USD|EUR|GBP|IDR|JPY|SGD|MYR|RM|AUD|CAD|INR|KRW|CNY|THB|PHP|VND|SEK|NOK|DKK|PLN|BRL|MXN)`;
        const amount = String.raw`(?:\d{1,3}(?:[ \u00a0'’]\d{3})+(?:[.,]\d+)?(?!\d)|\d[\d.,]*)`;
        const money = new RegExp(`(?<![\\p{L}])${currency}\\s?-?${amount}|${amount}\\s?${currency}(?![\\p{L}]|\\s?\\d)`, 'gu');
        const buyWords = {
          part: /sub-?\s?total|zwischensumme|before tax|savings?|you save|sie sparen|hemat|discount|rabatt|diskon|voucher|coupon|gutschein|\btax(es)?\b|\bvat\b|mwst|steuer|pajak|\bppn\b|\bfees?\b|gebühr|biaya (layanan|admin)|\btip\b|gift ?wrap/i,
          total: /\btotals?\b|amount due|to pay\b|you pay|gesamt|\bsumme\b|zu zahlen|endbetrag|jumlah|合計|总计|總計|총/i,
          delivery: /shipping|delivery|postage|versand|liefer|ongkir|ongkos kirim|pengiriman/i,
          address: /ship(ping|ped)? (to|address)|deliver(y|ed)? (to|address)|liefer(adresse|ung an)|versand an|alamat( pengiriman)?|(dikirim|kirim) ke/i,
          repeats: /subscri|auto(matic(ally)?)?[- ]?renew|\brenews?\b|recurring|free trial|membership|berlangganan|langganan|abonnement|\babo\b|verlänger|testphase|uji coba gratis/i,
          every: /(\/|\bper\b|\bevery\b|\beach\b|\bpro\b|\bje\b|\bsetiap\b)\s*(day|week|month|year|quarter|tag|woche|monat|jahr|hari|minggu|bulan|tahun|mo\b|yr\b)|\b(monthly|yearly|annually|weekly|monatlich|jährlich|bulanan|tahunan)\b/i,
          news: /newsletter|updates by|email list/i,
          way: /\b(visa|master ?card|amex|american express|maestro|discover|jcb|unionpay|paypal|apple pay|google pay|shop pay|klarna|sepa|sofort|ideal|gopay|ovo|dana|shopeepay|qris|bank transfer|überweisung|transfer bank|virtual account|cash on delivery|nachnahme|bayar di tempat|cod)\b/i,
          aside: /also like|also bought|recommend|related|similar|recently viewed|empfehl|ähnlich|rekomendasi|terkait|mungkin (juga )?suka/i
        };
        /// Without signs that nobody sees, and with the usual digits.
        const evenly = text => (text || '').normalize('NFKC').replace(/[\u200b\u200e\u200f\u202a-\u202e\u2060-\u2069\ufeff]/g, '')
          .replace(/[\u0660-\u0669\u06f0-\u06f9\u0966-\u096f]/g, d => String((d.codePointAt(0) - (d >= '\u0966' ? 0x966 : d >= '\u06f0' ? 0x6f0 : 0x660))));
        const priceWords = e => evenly(e.innerText).replace(/\s+/g, ' ').trim();
        const pricesIn = text => [...text.matchAll(money)].map(m => m[0].replace(/[\s.,'’]+$/, '').trim()).filter(m => /\d/.test(m));
        const bare = price => price.replace(/[\s\u00a0]/g, '');

        /// The page draws, turns or hides something of it, so its letters are not what a person sees.
        const isTampered = e => [e, ...e.querySelectorAll('*')].slice(0, 60).some(p => {
          const view = windowOf(p), style = view.getComputedStyle(p);
          if (style.unicodeBidi.includes('override') || style.transform.startsWith('matrix(-')) return true;
          for (const side of ['::before', '::after']) {
            const made = view.getComputedStyle(p, side).content;
            if (/^["'].*[\p{Nd}.,].*["']$/u.test(made)) return true;
          }
          const own = [...p.childNodes].filter(n => n.nodeType === 3).map(n => n.data).join('');
          return /\p{Nd}/u.test(own) && !isInSight(p) && style.display !== 'none' && style.visibility === 'visible';
        });

        const purchaseOf = e => {
          const parts = [], gaps = [], doc = e.ownerDocument, body = doc.body;
          if (!body) return { parts, gaps };
          const add = (kind, label, text, isHidden) => {
            const part = { kind, label: clean(evenly(label), 160), text: clean(evenly(text), 300), hidden: !!isHidden, own: false };
            if ((part.text || part.label) && !parts.some(p => p.kind === kind && p.label === part.label && p.text === part.text)) parts.push(part);
          };
          const gap = (kind, count = 0, what = '') => { if (!gaps.some(g => g.kind === kind && g.what === what)) gaps.push({ kind, what, count }); };

          // Every price that stands on the page, in the smallest piece that has all of it.
          const all = deep(body), prices = new Set(), notes = [];
          for (const p of all) {
            if (/^(SCRIPT|STYLE|NOSCRIPT|TEMPLATE|TEXTAREA|OPTION|SELECT)$/.test(p.tagName) || isEditor(p)) continue;
            const own = evenly([...p.childNodes].filter(n => n.nodeType === 3).map(n => n.data).join(' ')).trim();
            if (!own) continue;
            if (own.length < 500 && !buyWords.news.test(own) && (buyWords.repeats.test(own) || buyWords.every.test(own) && pricesIn(priceWords(p.parentElement || p).slice(0, 400)).length)) notes.push(p);
            if (!/\d/.test(own) || prices.size > 400 || !isInSight(p)) continue;
            for (let up = p, i = 0; up && up !== body && i < 3; up = up.parentElement, i++) {
              const words = priceWords(up);
              if (words.length > 90) break;
              if (pricesIn(words).length) { prices.add(up); break; }
            }
          }
          for (const one of [...prices]) if ([...prices].some(other => other !== one && one.contains(other))) prices.delete(one);

          const rows = new Set(), totals = [], used = new Set();
          let more = 0, items = 0, isUnsure = false;
          for (const price of prices) {
            let row = price, label = '';
            const letters = text => evenly(text).replace(money, '').replace(/[^\p{L}]/gu, '').length > 1;
            for (let up = price; up && up !== body; up = up.parentElement) {
              const words = priceWords(up), isRow = up.matches('tr, li, [role=row], [role=listitem]');
              if (words.length > 260 || !isRow && [...prices].some(p => p !== price && up.contains(p))) break;
              row = up;
              if (isRow || letters(words) && up !== price) break;
            }
            if (rows.has(row)) continue;
            rows.add(row);
            const words = priceWords(row), found = pricesIn(words);
            label = words.replace(money, ' ').replace(/\s+/g, ' ').replace(/^[\s:·|–-]+|[\s:·|–-]+$/g, '');
            if (!letters(label)) {
              const before = row.previousElementSibling || row.parentElement?.previousElementSibling;
              label = before && !pricesIn(priceWords(before)).length ? priceWords(before).slice(0, 160) : '';
            }
            const text = found.join(' · '), section = row.closest('aside, nav, footer, section');
            const about = section?.querySelector('h1, h2, h3, h4, [role=heading]');
            if (row.closest('nav, footer') || about && buyWords.aside.test(evenly(about.innerText))) continue;
            for (const one of found) used.add(one.replace(/[\d.,'’\s\u00a0-]/g, ''));
            if (buyWords.part.test(label)) add('amount', label, text);
            else if (buyWords.total.test(label)) {
              if (found.length !== 1 || isTampered(row)) { isUnsure = true; continue; }
              totals.push([label, found[0]]);
            } else if (buyWords.delivery.test(label)) add('delivery', label, text);
            else if (row.contains(e) || e.contains(row)) totals.push(['', found[0]]);
            else if (items < 12) { items += 1; if (isTampered(row)) isUnsure = true; add('item', label, text); } else more += 1;
          }
          const isOnButton = pricesIn(evenly(nameOf(e)));
          if (isOnButton.length === 1) totals.push(['', isOnButton[0]]);
          const distinct = new Set(totals.map(([, price]) => bare(price)));
          // A total somebody turned, drew or hid says nothing, and neither do the others beside it.
          if (!isUnsure) for (const [label, price] of totals) if (![...parts].some(p => p.kind === 'total' && bare(p.text) === bare(price))) add('total', label, price);
          if (isUnsure || !distinct.size) gap('total'); else if (distinct.size > 1) gap('totals', distinct.size);
          if (used.size > 1) gap('currencies', used.size);
          if (more) gap('items', more);

          for (const p of notes.slice(0, 6)) add('repeats', '', priceWords(p).length > 3 ? priceWords(p).slice(0, 300) : p.textContent, !isInSight(p));

          // What is chosen, also when the page chose it.
          let hasWay = false;
          const fields = all.filter(f => isField(f) || f.matches('input[type=hidden]')).slice(0, 300), address = [];
          for (const f of fields) {
            const label = nameOf(f) || '', unseen = f.type !== 'hidden' && !isInSight(f);
            if (f.type === 'hidden') {
              if (/total|amount|price|summe|betrag|jumlah|harga/i.test(f.name || f.id) && /\d/.test(f.value)) add('amount', f.name || f.id, f.value, true);
              continue;
            }
            if (f.type === 'checkbox' || f.type === 'radio') {
              if (!f.checked) continue;
              if (buyWords.way.test(evenly(label))) { hasWay = true; add('payment', '', label, unseen); } else add('field', label, 'on', unseen);
              continue;
            }
            if (/^cc-|card/i.test(f.autocomplete || '') || isSecret(f)) { if (f.value) { hasWay = true; add('payment', '', 'A card that is filled in on the page'); } continue; }
            const words = f.tagName === 'SELECT' ? [...f.selectedOptions].map(o => o.text).join(', ') : isEditor(f) ? f.innerText : f.value;
            if (!words || !words.trim()) continue;
            if (/street|address|postal|country|name/.test(f.autocomplete || '') && f.type !== 'email' || buyWords.address.test(evenly(label))) { address.push(words.trim()); continue; }
            if (buyWords.way.test(evenly(words))) { hasWay = true; add('payment', '', words, unseen); } else add('field', label, words, unseen);
          }
          for (const p of all) {
            const own = evenly([...p.childNodes].filter(n => n.nodeType === 3).map(n => n.data).join(' ')).trim();
            if (!own || own.length > 160 || p.closest('label, option, select') || !isInSight(p)) continue;
            if (!hasWay && buyWords.way.test(own)) {
              const around = [p, p.parentElement].map(priceWords).find(w => w.length < 90 && /(ending|endet|berakhir|[•*x]{2,}|\bin\b)\D{0,12}\d{4}\b/i.test(w));
              if (around) { hasWay = true; add('payment', '', around); }
            }
            if (!address.length && buyWords.address.test(own)) {
              const whole = priceWords(p), next = p.nextElementSibling || p.parentElement?.nextElementSibling;
              const said = whole.replace(buyWords.address, '').replace(/^[\s:]+/, '');
              const text = said.length > 6 ? said : next ? priceWords(next) : '';
              if (text && text.length < 300 && !pricesIn(text).length) address.push(text);
            }
          }
          if (address.length) add('address', '', address.join(', ')); else if (parts.some(p => p.kind === 'delivery')) gap('address');
          if (!hasWay) gap('payment');
          for (const box of all) {
            if (box.tagName === 'IFRAME' && hasBox(box) && isInSight(box)) {
              let inside = null;
              try { inside = box.contentDocument; } catch {}
              if (!inside) gap('frame', 0, box.src);
            } else if (box.tagName === 'CANVAS' && isInSight(box)) gap('drawing');
          }
          return { parts, gaps };
        };
        """#
}
