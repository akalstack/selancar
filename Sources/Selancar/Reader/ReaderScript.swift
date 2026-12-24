import Foundation

/// What runs in a page to find its article, and in the reader to show it. All of it stays in Selancar's own world.
nonisolated enum ReaderScript {
    /// An article as the page had it when it was taken. `html` holds only what `take` allows.
    struct Article: Codable, Equatable, Sendable {
        var title: String
        var byline: String
        var site: String
        var date: String
        var html: String
        var language: String
        var direction: String
        /// The next part of an article that is split over several pages.
        var next: String?
        /// How the text at the top of the window begins, so that the reader opens there.
        var place: String
    }

    /// Answers "yes" when it is worth taking the page apart. A page that is no article costs only this.
    static let glance =
        rules + Readability.glance + """

            return isArticlePlace() && isProbablyReaderable(document) ? 'yes' : '';
            """

    /// Answers with the article as JSON, or with nothing when it is not clear what the article is.
    static let take = rules + Readability.finder + taker + "\nreturn isArticlePlace() ? take() : '';"

    /// Lays the article into the empty page of the reader. Answers "yes" once it is there.
    static let fill = shower + "\nreturn await show(JSON.parse(article), JSON.parse(look));"
    static let restyle = shower + "\nrestyle(JSON.parse(look)); return '';"

    /// Shops, lists, mail and the front page of a site can read like an article and are none.
    private static let rules = #"""
        const facts = () => {
          const kinds = new Set();
          const add = value => {
            if (Array.isArray(value)) return value.forEach(add);
            if (!value || typeof value !== 'object') return;
            for (const kind of [value['@type']].flat()) if (typeof kind === 'string') kinds.add(kind);
            if (value['@graph']) add(value['@graph']);
            if (value.mainEntity) add(value.mainEntity);
          };
          for (const script of document.querySelectorAll('script[type="application/ld+json"]')) {
            try { add(JSON.parse(script.textContent)); } catch {}
          }
          return kinds;
        };
        const isArticlePlace = () => {
          if (document.contentType !== 'text/html' && document.contentType !== 'application/xhtml+xml') return false;
          const kind = document.querySelector('meta[property="og:type"]')?.content?.toLowerCase() ?? '';
          if (kind.startsWith('product')) return false;
          const kinds = [...facts()], isArticle = kind === 'article' || kinds.some(k => /Article|BlogPosting|Recipe|Report$/.test(k));
          if (isArticle) return true;
          if (kinds.some(k => /^(Product|ProductGroup|ItemList|CollectionPage|SearchResultsPage|Offer|AggregateOffer|EmailMessage)$/.test(k)))
            return false;
          if (/^\/?(index\.\w+)?$/.test(location.pathname) && !location.search) return false;
          if (document.querySelector('[role=application], [role=grid], [role=feed]')) return false;
          // Mail and editors: the largest text is one the person writes or answers.
          if (document.body?.isContentEditable || document.querySelector('[role=textbox][contenteditable]')) return false;
          // A list of articles, each with its own heading and link.
          const cards = [...document.querySelectorAll('article')].filter(a => a.querySelector('h1 a[href], h2 a[href], h3 a[href]'));
          return cards.length < 4;
        };

        """#

    private static let taker = #"""

        const absolute = (value, schemes) => {
          try {
            const url = new URL(value, document.baseURI);
            return schemes.includes(url.protocol) ? url.href : null;
          } catch { return null; }
        };
        // A letter of Chinese, Japanese or Korean says about as much as three of others.
        const weight = text => {
          const letters = text.replace(/\s+/g, '');
          return letters.length + 2 * (letters.match(/[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]/g)?.length ?? 0);
        };

        const kept = new Set(('p h1 h2 h3 h4 h5 h6 ul ol li dl dt dd blockquote pre code kbd samp var table caption colgroup col ' +
          'thead tbody tfoot tr th td figure figcaption a em strong b i u s del ins sub sup small mark q cite abbr dfn time br hr ' +
          'wbr ruby rb rt rp bdi bdo details summary div section span').split(' '));
        const gone = new Set(('script style link meta template iframe object embed applet frame frameset form input button select ' +
          'textarea option datalist canvas audio video source track map area dialog base noscript').split(' '));
        const attributes = {
          '*': ['dir', 'lang', 'id'], ol: ['start', 'reversed', 'type'], li: ['value'], td: ['colspan', 'rowspan'],
          th: ['colspan', 'rowspan', 'scope'], time: ['datetime'], col: ['span'], abbr: ['title'], details: ['open'],
        };
        const HTML = 'http://www.w3.org/1999/xhtml', MATH = 'http://www.w3.org/1998/Math/MathML', SVG = 'http://www.w3.org/2000/svg';

        /// Builds the article anew from what is allowed, so nothing else can come along.
        const clean = (from, to, out) => {
          for (const node of from.childNodes) {
            if (node.nodeType === 3) { to.append(out.createTextNode(node.data)); continue; }
            if (node.nodeType !== 1) continue;
            const name = node.localName;
            if (node.namespaceURI === MATH) { to.append(math(node, out)); continue; }
            if (node.namespaceURI === SVG) {
              if (name !== 'svg') continue;
              const width = parseFloat(node.getAttribute('width')) || node.viewBox?.baseVal?.width || 0;
              if (width < 100) continue;
              const image = out.createElement('img');
              node.setAttribute('xmlns', SVG);
              image.src = 'data:image/svg+xml,' + encodeURIComponent(new XMLSerializer().serializeToString(node));
              image.alt = node.querySelector('title')?.textContent ?? '';
              to.append(image);
              continue;
            }
            if (['iframe', 'video', 'audio', 'embed', 'object'].includes(name)) {
              const source = node.getAttribute('src') || node.querySelector('source')?.getAttribute('src') || node.getAttribute('data');
              const url = source && absolute(source, ['https:', 'http:']);
              if (!url) continue;
              const line = out.createElement('p'), link = out.createElement('a');
              link.href = url;
              link.textContent = (name === 'audio' ? 'Sound' : 'Video') + ' on ' + new URL(url).host.replace(/^www\./, '');
              line.append(link);
              to.append(line);
              continue;
            }
            if (name === 'form' || name === 'label' || name === 'fieldset' || name === 'picture' || name === 'center' || name === 'font') {
              clean(node, to, out);
              continue;
            }
            if (gone.has(name)) continue;
            if (name === 'img') {
              const url = absolute(node.getAttribute('src') || '', ['https:', 'http:', 'data:']);
              if (!url || (url.startsWith('data:') && !url.startsWith('data:image/'))) continue;
              const image = out.createElement('img');
              image.src = url;
              image.alt = node.getAttribute('alt') || '';
              for (const side of ['width', 'height']) {
                const value = parseInt(node.getAttribute(side), 10);
                if (value > 0) image.setAttribute(side, value);
              }
              to.append(image);
              continue;
            }
            if (!kept.has(name)) { clean(node, to, out); continue; }
            const copy = out.createElement(name === 'section' ? 'div' : name);
            for (const attribute of [...attributes['*'], ...(attributes[name] ?? [])]) {
              if (node.hasAttribute(attribute)) copy.setAttribute(attribute, node.getAttribute(attribute));
            }
            if (name === 'a') {
              const given = node.getAttribute('href') || '', here = location.href.split('#')[0];
              const url = absolute(given, ['https:', 'http:', 'mailto:']);
              if (url && (given.startsWith('#') || url.startsWith(here + '#'))) copy.setAttribute('href', '#' + url.split('#').slice(1).join('#'));
              else if (url) copy.setAttribute('href', url);
            }
            clean(node, copy, out);
            to.append(copy);
          }
        };
        const math = (node, out) => {
          const copy = out.createElementNS(MATH, node.localName);
          for (const {name, value} of node.attributes) {
            if (/^(display|displaystyle|mathvariant|stretchy|fence|separator|accent|columnalign|rowspacing|columnspacing|linethickness|lspace|rspace|width|height|depth|scriptlevel|dir)$/.test(name)) copy.setAttribute(name, value);
          }
          for (const child of node.childNodes) {
            if (child.nodeType === 3) copy.append(out.createTextNode(child.data));
            else if (child.nodeType === 1 && child.namespaceURI === MATH && !child.localName.startsWith('annotation')) copy.append(math(child, out));
          }
          return copy;
        };

        /// How the text begins that stands at the top of the window now.
        const placeNow = () => {
          if (scrollY < 60) return '';
          for (const block of document.querySelectorAll('p, h1, h2, h3, h4, h5, h6, li, pre, blockquote, td')) {
            const box = block.getBoundingClientRect();
            if (box.bottom <= 0 || !box.height) continue;
            const text = block.textContent.replace(/\s+/g, ' ').trim();
            if (text.length >= 25) return text.slice(0, 100);
          }
          return '';
        };

        const take = () => {
          const copy = document.cloneNode(true);
          // The picture a page chose out of several sizes is loaded already.
          const shown = document.images, copied = copy.images;
          if (shown.length === copied.length) [...shown].forEach((image, i) => {
            if (!image.currentSrc || image.naturalWidth < 2) return;
            copied[i].setAttribute('src', image.currentSrc);
            copied[i].removeAttribute('srcset');
          });
          // A picture that waits until somebody scrolls to it.
          for (const image of copy.images) {
            if (image.getAttribute('src') && !image.getAttribute('src').startsWith('data:')) continue;
            const later = ['data-src', 'data-original', 'data-lazy-src', 'data-lazy'].map(n => image.getAttribute(n)).find(Boolean);
            if (later) image.setAttribute('src', later);
          }
          // Some sites wrap the whole page, or a part of the text, in a form.
          for (const form of [...copy.querySelectorAll('form')].reverse()) {
            if (![...form.querySelectorAll('p')].some(p => weight(p.textContent) > 40)) continue;
            const box = copy.createElement('div');
            box.append(...form.childNodes);
            form.replaceWith(box);
          }
          const found = new Readability(copy, {charThreshold: 250, keepClasses: false}).parse();
          if (!found?.content) return '';
          const out = document.implementation.createHTMLDocument('');
          const source = new DOMParser().parseFromString(found.content, 'text/html');
          clean(source.body, out.body, out);

          const words = weight(out.body.textContent);
          if (words < 500) return '';
          const inLinks = [...out.querySelectorAll('a[href]')].reduce((sum, a) => sum + weight(a.textContent), 0);
          if (inLinks > words * 0.45) return '';
          // Headings that all lead elsewhere are a list of things, not the parts of a text.
          const here = location.href.split('#')[0];
          const leads = [...out.querySelectorAll('h1, h2, h3, h4')].filter(h => {
            const link = h.querySelector('a[href]') ?? h.closest('a[href]');
            return link && !link.getAttribute('href').startsWith('#') && link.href.split('#')[0] !== here;
          });
          if (leads.length > 4) return '';
          // Better no reader than one that shows half of the text.
          const articles = document.querySelectorAll('article, [itemprop=articleBody]');
          if (articles.length === 1) {
            const whole = [...articles[0].querySelectorAll('p')].reduce((sum, p) => sum + weight(p.textContent), 0);
            const got = [...out.querySelectorAll('p, li, td, blockquote, pre, div')]
              .filter(e => !e.querySelector('p, li, td, blockquote, pre, div')).reduce((sum, e) => sum + weight(e.textContent), 0);
            if (got < whole * 0.6) return '';
          }
          const next = document.querySelector('link[rel~=next], a[rel~=next]')?.getAttribute('href');
          const nextURL = next && absolute(next, ['https:', 'http:']);
          return JSON.stringify({
            title: found.title || document.title, byline: found.byline || '', site: found.siteName || '',
            date: found.publishedTime || '', html: out.body.innerHTML,
            language: found.lang || document.documentElement.lang || '',
            direction: found.dir || getComputedStyle(document.body).direction || 'ltr',
            next: nextURL && new URL(nextURL).origin === location.origin && nextURL !== location.href ? nextURL : null,
            place: placeNow(),
          });
        };
        """#

    private static let shower = #"""
        const restyle = look => { for (const name in look) document.documentElement.style.setProperty(name, look[name]); };
        const show = async (article, look) => {
          const main = document.querySelector('main[data-selancar-reader]');
          if (!main) return '';
          if (main.dataset.selancarReader === 'full') return 'yes';
          restyle(look);
          document.title = article.title;
          document.documentElement.lang = article.language;
          document.documentElement.dir = article.direction === 'rtl' ? 'rtl' : 'ltr';
          const head = document.createElement('header');
          const line = (name, text) => {
            if (!text) return;
            const element = document.createElement(name);
            element.textContent = text;
            head.append(element);
          };
          const body = document.createElement('div');
          body.innerHTML = article.html;
          const same = text => text.replace(/\s+/g, ' ').trim().toLowerCase();
          const first = body.querySelector('h1, h2');
          // Many articles begin with their own title.
          if (first && same(first.textContent) === same(article.title)) first.remove();
          line('h1', article.title);
          const date = new Date(article.date);
          const day = article.date && !isNaN(date) ? date.toLocaleDateString(article.language || undefined, {dateStyle: 'long'}) : '';
          line('p', [article.byline, article.site, day].filter(Boolean).join(' · '));
          for (const table of body.querySelectorAll('table')) {
            const box = document.createElement('div');
            box.className = 'wide';
            table.replaceWith(box);
            box.append(table);
          }
          for (const image of body.querySelectorAll('img')) image.decoding = 'async';
          main.append(head, body);
          if (article.next) {
            const end = document.createElement('footer'), link = document.createElement('a');
            link.href = article.next;
            link.textContent = 'Next page';
            end.append(link);
            main.append(end);
          }
          main.dataset.selancarReader = 'full';
          if (article.place) {
            const blocks = [...body.querySelectorAll('p, h1, h2, h3, h4, h5, h6, li, pre, blockquote, td')];
            const block = blocks.find(b => b.textContent.replace(/\s+/g, ' ').trim().startsWith(article.place));
            block?.scrollIntoView({block: 'start', behavior: 'instant'});
          }
          return 'yes';
        };
        """#

    /// The empty page. It allows pictures and its own style, and nothing that runs, even if something came through.
    static let page = #"""
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src https: http: data:; style-src 'unsafe-inline'; form-action 'none'; base-uri 'none'; frame-src 'none'">
        <meta name="viewport" content="width=device-width"><meta name="color-scheme" content="light dark"><title></title>
        <style>
        :root { color-scheme: light dark; background: var(--ground); color: var(--ink); scroll-padding-top: 24px }
        ::selection { background: var(--selection) }
        body { margin: 0; font: var(--size)/1.65 var(--font); overflow-wrap: break-word; -webkit-font-smoothing: antialiased }
        main { max-width: var(--width); margin: 0 auto; padding: 56px 28px 96px }
        header { margin-bottom: 2em }
        header h1 { font-size: 1.85em; line-height: 1.2; margin: 0 0 .5em; text-wrap: balance }
        header p { color: var(--quiet); font-size: .82em; margin: 0 }
        h1, h2, h3, h4, h5, h6 { line-height: 1.3; margin: 1.8em 0 .6em }
        h1, h2 { font-size: 1.4em } h3 { font-size: 1.18em } h4, h5, h6 { font-size: 1em }
        p, ul, ol, dl, blockquote, pre, figure, details, .wide { margin: 0 0 1.15em }
        li { margin: .3em 0 } li p { margin-bottom: .5em }
        ul, ol { padding-inline-start: 1.5em }
        a { color: var(--accent); text-underline-offset: .15em; text-decoration-thickness: 1px }
        img { max-width: 100%; height: auto; border-radius: 8px; vertical-align: middle }
        figure > img, p > img:only-child { display: block; margin: 0 auto }
        figcaption, caption { color: var(--quiet); font-size: .82em; line-height: 1.5; margin-top: .6em; text-align: start }
        blockquote { border-inline-start: 3px solid var(--line); padding-inline-start: 1.1em; color: var(--quiet) }
        code, kbd, samp, pre { font-family: ui-monospace, Menlo, monospace; font-size: .86em }
        :not(pre) > code, kbd { background: var(--field); border-radius: 4px; padding: .12em .35em }
        pre { background: var(--field); border-radius: 10px; padding: 1em 1.1em; overflow-x: auto; line-height: 1.5; direction: ltr; text-align: left }
        .wide { overflow-x: auto }
        table { border-collapse: collapse; font-size: .88em; line-height: 1.45 }
        th, td { border-bottom: 1px solid var(--line); padding: .5em .8em; text-align: start; vertical-align: top }
        th { font-weight: 600 }
        hr { border: 0; border-top: 1px solid var(--line); margin: 2.4em 0 }
        footer { border-top: 1px solid var(--line); margin-top: 3em; padding-top: 1.2em; font-size: .9em }
        @media print { main { max-width: none; padding: 0 } :root { background: none; color: #000 } }
        </style></head><body><main data-selancar-reader></main></body></html>
        """#
}
