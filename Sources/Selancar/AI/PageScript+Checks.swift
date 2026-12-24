/// Tests with which sites want to know that a person is there: whether one is on the page, whether it is done, and where.
/// It only looks at what the makers put into a page. Nothing here opens, answers or gets around one.
extension PageScript {
    /// What the page shows: see `PageCheck`.
    static let checks = call("return JSON.stringify($.checks());")
    /// The same for the form that the button belongs to.
    static let checkBefore = call("return JSON.stringify($.checks($.element(id)));")

    static let checkTools = #"""
        // MARK: Tests whether a person is there

        const holder = '.g-recaptcha, .h-captcha, .cf-turnstile, awswaf-captcha, #FunCaptcha, .funcaptcha, [data-hcaptcha-widget-id]';
        /// The whole page is one. Its server sends it in place of the page that was asked for.
        const isAllCheck = () => [...document.scripts].some(s => /\/cdn-cgi\/challenge-platform\/.*(orchestrate|chl_page)/.test(s.src) || !s.src && s.textContent.includes('_cf_chl_opt'));
        const isOfCheck = e => {
          if (e.closest(holder) || isAllCheck()) return true;
          // The older kind has letters in a picture, and a field beside it.
          return isField(e) && /captcha/i.test([e.name, e.id, e.getAttribute('aria-label'), e.placeholder, ...[...(e.labels || [])].map(l => l.textContent)].join(' '));
        };
        const partOf = frame => {
          try {
            const url = new URL(frame.src), host = url.hostname, is = site => host === site || host.endsWith('.' + site);
            if ((is('google.com') || is('recaptcha.net')) && /^\/recaptcha\//.test(url.pathname))
              return { maker: 'reCAPTCHA', isOpen: url.pathname.endsWith('/bframe'), isBadge: url.searchParams.get('size') === 'invisible' };
            if (is('hcaptcha.com')) return { maker: 'hCaptcha', isOpen: /frame=challenge/.test(url.hash + url.search), isBadge: /size=invisible/.test(url.hash) && !/frame=challenge/.test(url.hash) };
            if (host === 'challenges.cloudflare.com') return { maker: 'Cloudflare', isOpen: false };
            if (is('arkoselabs.com') || is('funcaptcha.com')) return { maker: 'Arkose', isOpen: true };
            if (is('awswaf.com')) return { maker: 'AWS', isOpen: true };
          } catch {}
          return null;
        };
        const isSeen = e => {
          if (!isShown(e)) return false;
          const box = e.getBoundingClientRect();
          if (box.width < 30 || box.height < 20) return false;
          // Closed ones wait above the page, or can be seen through.
          for (let up = e; up?.nodeType === 1; up = up.parentElement) if (Number(windowOf(up).getComputedStyle(up).opacity) < 0.05) return false;
          return true;
        };
        const answers = 'textarea[name^=g-recaptcha-response], textarea[name^=h-captcha-response], input[name^=cf-turnstile-response], input[name=fc-token]';
        const allOf = boxes => {
          if (!boxes.length) return null;
          const left = Math.min(...boxes.map(b => b[0])), top = Math.min(...boxes.map(b => b[1]));
          const right = Math.max(...boxes.map(b => b[0] + b[2])), bottom = Math.max(...boxes.map(b => b[1] + b[3]));
          return [left, top, right - left, bottom - top];
        };
        /// What a person presses on a page that is nothing but a test, so the small window can show that part.
        const controls = 'button, iframe, input:not([type=hidden]), input[name^=cf-turnstile-response]';
        const control = e => {
          const seen = e.type === 'hidden' ? e.closest('.cf-turnstile') || e.parentElement : e;
          return seen && isSeen(seen) ? [boxOf(seen)] : [];
        };
        /// - e: Only a box in the form of this element counts then, and one that covers everything.
        const checks = e => {
          const found = [], area = e && (e.form || e.closest('form, dialog, [role=dialog]') || document.body);
          const add = (maker, blocks, at) => {
            const box = at ? boxOf(at) : null;
            found.push({ maker, blocks, box });
          };
          if (isAllCheck()) return { maker: 'Cloudflare', blocks: true, isPage: true, box: allOf([...document.querySelectorAll(controls)].flatMap(control)) };
          for (const root of roots()) {
            for (const frame of root.querySelectorAll('iframe')) {
              const part = partOf(frame);
              if (!part || part.isBadge || !isSeen(frame)) continue;
              if (part.isOpen) { add(part.maker, true, frame); continue; }
              const near = frame.closest('form') || root.nodeType === 9 && root || document;
              const words = [...near.querySelectorAll(answers)];
              if (words.length && words.every(w => w.value) || area && !holds(area, frame)) continue;
              add(part.maker, false, frame);
            }
            // Cloudflare's frame is where no script can look. The answer it leaves is not.
            for (const word of root.querySelectorAll('input[name^=cf-turnstile-response]')) {
              const place = word.closest('.cf-turnstile') || word.parentElement;
              if (!word.value && place && isSeen(place) && place.getBoundingClientRect().height < 200 && !(area && !holds(area, place))) add('Cloudflare', false, place);
            }
            for (const place of root.querySelectorAll('awswaf-captcha')) if (isSeen(place)) add('AWS', true, place);
          }
          if (!found.length) return null;
          const first = found.find(f => f.blocks) || found[0];
          return { maker: first.maker, blocks: first.blocks, isPage: false, box: allOf(found.filter(f => f.maker === first.maker && f.box).map(f => f.box)) };
        };
        """#
}
