/// What translation does in a page. It runs in Selancar's own world and only ever changes the words of text that is already
/// there, so nothing in a translation can become a part of the page. Every node keeps its place, except links of one
/// sentence, which another language may put in another order.
enum TranslateScript {
    /// What the page says about its language, and enough text to see it.
    static let sample = """
        const walker = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_TEXT);
        let text = '', seen = 0;
        while (text.length < 3000 && seen++ < 4000 && walker.nextNode()) {
          const node = walker.currentNode, word = node.data.trim();
          if (word.length < 2 || node.parentElement?.closest('script,style,noscript,textarea,code,pre,template')) continue;
          if (node.parentElement?.checkVisibility && !node.parentElement.checkVisibility()) continue;
          text += word + '\\n';
        }
        return JSON.stringify({said: document.documentElement.lang || '', text});
        """

    /// The texts nearest to what is in view. It waits until there are some, for example after scrolling.
    static let take =
        setup + """
            const end = Date.now() + 20000;
            while (Date.now() < end) {
              const units = all.stopped ? [] : all.next(most);
              if (units.length || all.stopped) return JSON.stringify(units);
              await new Promise(done => setTimeout(done, 200));
            }
            return '[]';
            """

    /// The translation of a text with marks, as pieces. "split" when its nodes have to be translated one by one.
    static let put = setup + "return all.put(id, JSON.parse(pieces), fade);"
    /// The texts of its nodes, for a translation that lost its marks.
    static let split = setup + "return JSON.stringify(all.split(id));"
    static let putEach = setup + "return all.putEach(id, JSON.parse(texts), fade);"
    /// It is in the right language already.
    static let leave = setup + "return all.leave(id);"
    static let undo = "globalThis.selancarTranslation?.undo(fade); return '';"

    private static let setup = """
        const all = globalThis.selancarTranslation ??= (() => {
          const never = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'TEXTAREA', 'INPUT', 'SELECT', 'PRE', 'IFRAME', 'OBJECT',
            'VIDEO', 'AUDIO', 'CANVAS', 'TEMPLATE', 'SVG', 'MATH']);
          const kept = new Set(['CODE', 'KBD', 'SAMP', 'VAR']);
          const isLetter = /\\p{L}/u, isMark = /<\\s*\\/?\\s*a\\s?\\d+\\s*>/;
          // By node: what stood there, what we wrote, and how often.
          const known = new Map(), units = new Map(), moved = [], made = new Set();
          let waiting = [], count = 0, isDirty = true, scannedAt = 0, cost = 0;
          const observer = new MutationObserver(() => { isDirty = true });
          const watch = () => {
            const wanted = {childList: true, characterData: true, subtree: true, attributes: true,
              attributeFilter: ['class', 'hidden', 'open', 'aria-expanded', 'aria-hidden']};
            observer.observe(document.documentElement, wanted);
          };
          const touched = () => { isDirty = true };
          watch();
          addEventListener('click', touched, true);

          function scan() {
            const start = performance.now(), wantsAll = document.documentElement.translate === false;
            const found = [];
            let unit = null;
            const close = () => { if (unit) finish(unit, found); unit = null };
            const text = (node, block, keeps, isPre) => {
              const old = known.get(node);
              if (old && old.set === node.data) { if (unit?.block === block) close(); return }
              if (old && old.times > 2) return;
              if (isPre) {
                close();
                if (!keeps && isLetter.test(node.data)) found.push({block, nodes: [{node, mark: 0}], lines: true});
                return;
              }
              if (unit && unit.block !== block) close();
              unit ??= {block, nodes: []};
              unit.nodes.push({node, mark: 0, keeps});
            };
            const walk = (node, block, keeps, isPre) => {
              for (let child = node.firstChild; child; child = child.nextSibling) {
                if (child.nodeType === 3) { text(child, block, keeps, isPre); continue }
                if (child.nodeType !== 1) continue;
                const name = child.tagName.toUpperCase();
                if (name === 'BR' || name === 'HR') { close(); continue }
                if (never.has(name) || child.isContentEditable) { close(); continue }
                const style = getComputedStyle(child);
                if (style.display === 'none') continue;
                const isInline = style.display === 'inline' || style.display === 'contents' || style.display.startsWith('ruby');
                const stays = keeps || kept.has(name) || !wantsAll && child.translate === false
                  || child.classList.contains('notranslate');
                if (!isInline) {
                  close();
                  if (!stays) walk(child, child, false, style.whiteSpace.startsWith('pre') || style.whiteSpaceCollapse === 'preserve');
                  close();
                } else walk(child, block, stays, isPre);
                if (child.shadowRoot && !stays) { close(); walk(child.shadowRoot, child, false, false); close() }
              }
            };
            if (document.body) walk(document.body, document.body, false, false);
            close();
            waiting = found;
            isDirty = false;
            scannedAt = performance.now();
            cost = scannedAt - start;
          }

          /// Marks what does not lie directly in the block. One that needs none is sent as it is.
          function finish(unit, found) {
            const nodes = unit.nodes;
            while (nodes.length && !nodes[0].node.data.trim()) nodes.shift();
            while (nodes.length && !nodes.at(-1).node.data.trim()) nodes.pop();
            if (!nodes.some(one => !one.keeps && isLetter.test(one.node.data))) return;
            const isAlone = nodes.length === 1;
            let mark = 0;
            for (const one of nodes) {
              let top = one.node;
              while (top.parentNode && top.parentNode !== unit.block) top = top.parentNode;
              one.top = top;
              if (!isAlone && (top !== one.node || one.keeps) && one.node.data.trim()) one.mark = ++mark;
            }
            unit.marks = mark;
            found.push(unit);
          }

          const flat = text => text.replace(/\\s+/g, ' ');
          function wording(unit) {
            const text = unit.nodes.map(one => one.mark ? `<a${one.mark}>${flat(one.node.data)}</a${one.mark}>` : flat(one.node.data));
            return text.join('').trim();
          }

          function next(most) {
            if (document.hidden) return [];
            const now = performance.now();
            if (isDirty && now - scannedAt > Math.max(500, cost * 20)) scan();
            const high = innerHeight, near = [];
            for (const unit of waiting) {
              const node = unit.nodes[0].node;
              if (!node.isConnected) continue;
              const box = (unit.block === document.body ? node.parentElement : unit.block).getBoundingClientRect();
              if (!box.width || !box.height) continue;
              const away = box.top > high ? box.top - high : box.bottom < 0 ? -box.bottom : 0;
              if (away <= (box.top > high ? 1.5 : 0.5) * high) near.push([away, near.length, unit]);
            }
            near.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
            const chosen = near.slice(0, most).map(one => one[2]);
            if (!chosen.length) return [];
            const taken = new Set(chosen);
            waiting = waiting.filter(unit => !taken.has(unit));
            return chosen.map(unit => {
              const id = ++count;
              units.set(id, unit);
              // Whoever scans in between must not take them again.
              for (const one of unit.nodes) remember(one.node, one.node.data);
              if (unit.lines || unit.nodes.some(one => isMark.test(one.node.data))) return {id, marks: 0, each: true, texts: split(id)};
              return {id, marks: unit.marks, each: false, texts: [wording(unit)]};
            });
          }

          function remember(node, text) {
            const old = known.get(node);
            if (!old) known.set(node, {was: node.data, set: text, times: 0});
            else {
              if (node.data !== old.set) { old.was = node.data; old.times++ }
              old.set = text;
            }
          }
          function write(node, text) {
            remember(node, text);
            if (node.data !== text) node.data = text;
          }
          /// Our own changes are no reason to look again.
          function quietly(change) {
            const other = observer.takeRecords().length > 0;
            const result = change();
            observer.takeRecords();
            if (other) isDirty = true;
            return result;
          }

          /// Something else stands there since it was read, so the translation belongs to a text that is gone.
          const isStale = unit => unit.nodes.some(one => !one.node.isConnected || known.get(one.node)?.set !== one.node.data);
          function forget(unit) {
            for (const one of unit.nodes) if (known.get(one.node)?.set === known.get(one.node)?.was) known.delete(one.node);
            isDirty = true;
          }

          function show(unit, fade) {
            if (!fade || unit.block === document.body) return;
            const box = unit.block.getBoundingClientRect();
            if (box.bottom < 0 || box.top > innerHeight) return;
            const isOwn = unit.block.textContent.trim().length < 2.5 * unit.nodes.reduce((sum, one) => sum + one.node.data.length, 0);
            if (isOwn) unit.block.animate([{opacity: 0.2}, {}], {duration: fade, easing: 'ease-out'});
          }

          function put(id, pieces, fade) {
            const unit = units.get(id);
            if (!unit) return 'gone';
            if (isStale(unit)) { units.delete(id); forget(unit); return 'gone' }
            const first = unit.nodes[0].node.data.match(/^\\s*/)[0], last = unit.nodes.at(-1).node.data.match(/\\s*$/)[0];
            const marked = unit.nodes.filter(one => one.mark);
            const order = pieces.filter(one => one.mark).map(one => one.mark);
            const isInOrder = order.every((mark, index) => mark === index + 1);
            const tops = new Set(marked.map(one => one.top));
            if (!isInOrder && (tops.size !== marked.length || marked.some(one => one.top.contains(document.activeElement)))) return 'split';
            units.delete(id);
            quietly(() => {
              if (isInOrder) inPlace(unit, pieces, marked); else reorder(unit, pieces, marked);
              const nodes = unit.nodes, start = nodes[0].node, end = nodes.at(-1).node;
              if (first && !/^\\s/.test(start.data)) write(start, first + start.data);
              if (last && !/\\s$/.test(end.data)) write(end, end.data + last);
              show(unit, fade);
            });
            return 'done';
          }

          function inPlace(unit, pieces, marked) {
            const gaps = Array.from({length: marked.length + 1}, () => '');
            let at = 0;
            for (const one of pieces) {
              if (!one.mark) { gaps[at] += one.text; continue }
              const target = marked[one.mark - 1];
              if (!target.keeps) write(target.node, spaced(target.node.data, one.text));
              at = one.mark;
            }
            const plain = Array.from({length: marked.length + 1}, () => []);
            at = 0;
            for (const one of unit.nodes) if (one.mark) at = one.mark; else plain[at].push(one.node);
            gaps.forEach((text, index) => {
              const [node, ...others] = plain[index];
              for (const other of others) write(other, '');
              if (node) return write(node, text);
              if (!text.trim()) return;
              const before = marked[index - 1], after = marked[index];
              if (before && after && before.top === after.top) {
                if (!before.keeps) write(before.node, before.node.data + text); else if (!after.keeps) write(after.node, text + after.node.data);
                return;
              }
              const added = make(text);
              if (after) unit.block.insertBefore(added, after.top); else before.top.after(added);
            });
          }

          /// A link keeps the space it had inside of it.
          const spaced = (old, text) => old.match(/^\\s*/)[0] + text.trim() + old.match(/\\s*$/)[0];
          function make(text) {
            const node = document.createTextNode(text);
            made.add(node);
            known.set(node, {was: '', set: text, times: 0});
            return node;
          }

          function reorder(unit, pieces, marked) {
            const last = unit.nodes.at(-1).top, block = unit.block, next = last.nextSibling;
            const tops = [...new Set(unit.nodes.map(one => one.top))];
            moved.push({block, tops, next});
            const plain = unit.nodes.filter(one => !one.mark).map(one => one.node);
            for (const node of plain) write(node, '');
            for (const one of pieces) {
              let node;
              if (one.mark) {
                const target = marked[one.mark - 1];
                if (!target.keeps) write(target.node, spaced(target.node.data, one.text));
                node = target.top;
              } else {
                node = plain.shift() ?? make('');
                write(node, one.text);
              }
              block.insertBefore(node, next);
            }
          }

          const pieceOf = one => one.keeps || !isLetter.test(one.node.data) ? null : one.node.data;
          function split(id) {
            const unit = units.get(id);
            if (!unit) return [];
            if (unit.lines) return unit.nodes[0].node.data.split('\\n').filter(line => isLetter.test(line)).map(line => line.trim());
            return unit.nodes.map(pieceOf).filter(text => text !== null).map(text => flat(text).trim());
          }
          function putEach(id, texts, fade) {
            const unit = units.get(id);
            if (!unit) return 'gone';
            units.delete(id);
            if (isStale(unit)) { forget(unit); return 'gone' }
            quietly(() => {
              if (unit.lines) {
                const node = unit.nodes[0].node;
                write(node, node.data.split('\\n').map(line => isLetter.test(line) ? spaced(line, texts.shift() ?? line) : line).join('\\n'));
              } else {
                for (const one of unit.nodes) if (pieceOf(one) !== null) write(one.node, spaced(one.node.data, texts.shift() ?? one.node.data));
              }
              show(unit, fade);
            });
            return 'done';
          }
          const leave = id => { units.delete(id); return 'done' };

          function undo(fade) {
            all.stopped = true;
            observer.disconnect();
            removeEventListener('click', touched, true);
            for (const {block, tops, next} of moved.reverse()) {
              const before = next?.parentNode === block ? next : null;
              for (const top of tops) if (top.parentNode === block) block.insertBefore(top, before);
            }
            for (const node of made) node.remove();
            const blocks = new Set();
            for (const [node, old] of known) {
              if (made.has(node) || !node.isConnected || node.data !== old.set || old.set === old.was) continue;
              node.data = old.was;
              if (node.parentElement) blocks.add(node.parentElement);
            }
            if (fade) for (const block of blocks) {
              const box = block.getBoundingClientRect();
              if (block !== document.body && box.bottom > 0 && box.top < innerHeight) block.animate([{opacity: 0.2}, {}], {duration: fade, easing: 'ease-out'});
            }
            delete globalThis.selancarTranslation;
          }

          const all = {next, put, split, putEach, leave, undo, stopped: false};
          return all;
        })();

        """
}
