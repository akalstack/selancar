/// The sign-in form of a page, for a saved login. AI never calls any of this, and nothing the page holds comes back from it.
extension PageScript {
    /// What kind of form there is, and where it sends.
    static let signInPart = call("return JSON.stringify($.signInPart());")
    /// Compares the address and the form, writes and sends, with nothing in between that could be somebody else's page.
    static let signIn = call("return await $.signIn(origin, target, name, password, isCalm);")
    /// A password that was not taken does not stay in the page.
    static let clearSignIn = call("$.clearSignIn(); return '';")

    static let signInTools = #"""
        // MARK: Signing in with a saved login

        /// A page can name a field "action" or "elements". These ask the form itself.
        const formTells = (form, what) => Object.getOwnPropertyDescriptor(HTMLFormElement.prototype, what).get.call(form);
        const inView = e => {
          if (!isShown(e) || e.disabled || e.readOnly) return false;
          let clear = 1;
          for (let p = e; p; p = p.parentElement || p.getRootNode().host) clear *= Number(getComputedStyle(p).opacity);
          if (clear < 0.5) return false;
          e.scrollIntoView({ block: 'center', inline: 'nearest', behavior: 'instant' });
          const box = e.getBoundingClientRect();
          if (box.width < 40 || box.height < 10) return false;
          const y = box.top + box.height / 2;
          // A label or an eye may lie over one end of it, but not over all of it.
          return [0.25, 0.5, 0.75].some(at => {
            const x = box.left + box.width * at;
            if (x < 0 || y < 0 || x >= innerWidth || y >= innerHeight) return false;
            const hit = e.getRootNode().elementFromPoint(x, y);
            return hit === e || !!hit && [...(e.labels || [])].some(l => l.contains(hit));
          });
        };
        const looksLikeSignIn = /log.?in|log.?on|sign.?in|sign.?on|masuk|anmeld|einloggen|connexion|connecter|iniciar|entrar|accedi|inloggen/i;
        const goesOn = /^(next|continue|proceed|submit|go|ok|enter|weiter|lanjut\w*|berikut\w*|suivant|continuer|siguiente|continuar|avanti|avançar|→|›|>)$/i;
        /// Another way in, another account, or something that a password only confirms.
        const isElse = /\b(with|using|via|dengan|mit|avec|con|com)\b|\bsso\b|passkey|creat|regist|sign.?up|\bjoin\b|daftar|buat|forg[eo]t|reset|lupa|change|delete|remove|confirm|save|update|disable|turn.?off|transfer|\bpay\b|\bclose\b|ubah|ganti|hapus|simpan|nonaktif|konfirm|bayar|kirim/i;
        const isName = e => e.matches('input:not([type]), input[type=text], input[type=email], input[type=tel], input[type=""]') && !isLookingLikeSearch(e);
        const isWords = e => e.matches('textarea') || e.matches('input') && !['password', 'hidden', 'checkbox', 'radio', 'submit', 'button', 'image', 'reset'].includes(e.type);
        const namesItself = e => /username|email|webauthn/.test((e.getAttribute('autocomplete') || '').toLowerCase()) || e.type === 'email' ||
          /user|log.?in|e.?mail|account|identifier|akun/i.test([e.name, e.id].join(' '));
        const comesAfter = (a, b) => !!(b.compareDocumentPosition(a) & Node.DOCUMENT_POSITION_FOLLOWING);
        /// The form of a field, or the closest part around it that has a button.
        const partAround = field => {
          const pressable = 'button, input[type=submit], input[type=image], input[type=button], [role=button]';
          const buttons = part => [...part.querySelectorAll(pressable)].filter(b => isShown(b) && hasBox(b));
          if (field.form) return { part: field.form, buttons: buttons(field.form) };
          for (let part = field.parentElement; part; part = part.parentElement) {
            const all = buttons(part);
            // An eye beside the field shows the password and sends nothing.
            if (all.some(b => comesAfter(b, field) && (looksLikeSignIn.test(nameOf(b)) || goesOn.test(nameOf(b))))) return { part, buttons: all };
          }
          return { part: field.getRootNode().body || field.getRootNode(), buttons: [] };
        };
        const buttonOf = (buttons, field) => {
          const fits = buttons.filter(b => !isElse.test(nameOf(b)));
          const best = all => all.find(b => comesAfter(b, field)) || all[0];
          return best(fits.filter(b => looksLikeSignIn.test(nameOf(b)))) || best(fits.filter(b => goesOn.test(nameOf(b).trim()))) || null;
        };
        const whereTo = (form, button) => {
          if (!form) return location.href;
          if (button && button.hasAttribute('formaction')) return button.formAction;
          return formTells(form, 'action') || location.href;
        };
        const findSignIn = () => {
          if (window !== window.top) return { kind: 'frame' };
          if (location.protocol !== 'https:' || !isSecureContext) return { kind: 'insecure' };
          const own = roots().filter(root => (root.ownerDocument || root) === document);
          const inputs = own.flatMap(root => [...root.querySelectorAll('input')]);
          const secrets = inputs.filter(e => e.type === 'password' && isShown(e) && hasBox(e));
          if (secrets.length > 1 || secrets.some(e => (e.getAttribute('autocomplete') || '').includes('new-password'))) return { kind: 'new' };
          const field = secrets[0];
          if (field) {
            if (!inView(field)) return { kind: 'hidden' };
            const { part, buttons } = partAround(field), form = field.form;
            const others = [...part.querySelectorAll('input, textarea')].filter(e => isWords(e) && isShown(e) && hasBox(e));
            const before = others.filter(e => isName(e) && comesAfter(field, e));
            const name = before.findLast(namesItself) || before.at(-1) || null;
            const button = buttonOf(buttons, field);
            // A password beside other fields confirms something: a new address, a payment, the end of an account.
            if (others.some(e => e !== name) || buttons.length && !button) return { kind: 'other' };
            return { kind: 'password', field, name, form, button, target: whereTo(form, button) };
          }
          const names = inputs.filter(e => isName(e) && namesItself(e) && inView(e));
          if (names.length === 1) {
            // An address for letters stands on many sign-in pages too. The button tells them apart.
            const name = names[0], form = name.form, button = buttonOf(partAround(name).buttons, name);
            const says = [location.pathname, location.hostname, document.title, button ? nameOf(button) : ''].join(' ');
            const isAsked = /username|webauthn/.test((name.getAttribute('autocomplete') || '').toLowerCase());
            if (button && (isAsked || looksLikeSignIn.test(says))) return { kind: 'name', name, form, button, target: whereTo(form, button) };
          }
          return { kind: 'none' };
        };
        const signInPart = () => { const part = findSignIn(); return { kind: part.kind, target: part.target || '', button: part.button ? factsOf(part.button) : null, page: String(performance.timeOrigin) }; };
        const signIn = async (origin, target, name, password, isCalm) => {
          const find = () => {
            if (location.origin !== origin) return null;
            const part = findSignIn();
            return part.target === target && (part.kind === 'password' || part.kind === 'name') ? part : null;
          };
          const fill = (e, text) => {
            mine.add(e);
            wasTurn = true;
            put(e, text);
            // Short and soft, so a person who watches sees where it went.
            if (!isCalm) e.animate([{ boxShadow: '0 0 0 0 rgba(90, 140, 255, 0)' }, { boxShadow: '0 0 0 4px rgba(90, 140, 255, .45)', offset: 0.3 }, { boxShadow: '0 0 0 4px rgba(90, 140, 255, 0)' }], { duration: 900, easing: 'ease-out' });
          };
          let part = find();
          if (!part) return 'changed';
          if (part.kind === 'password' && !password) return 'changed';
          if (part.name && held(part.name) !== name) fill(part.name, name);
          if (part.kind === 'password') {
            // Its own scripts just heard the name. The form has to be the same one still.
            const again = find();
            if (!again || again.field !== part.field) return 'changed';
            passwords.add(part.field);
            secretsOf.add(password);
            fill(part.field, password);
          }
          remember();
          // Pages turn their button on after they heard that something was typed.
          await new Promise(done => setTimeout(done, 250));
          const now = find();
          if (!now || now.kind !== part.kind || now.field !== part.field) { clearSignIn(); return 'changed'; }
          // A form that says nothing about it would write the password into the address, when no script of the page is quicker.
          const { form, button } = now;
          if (form && formTells(form, 'method') === 'get') form.setAttribute('method', 'post');
          if (button && button.getAttribute('formmethod')?.toLowerCase() === 'get') button.setAttribute('formmethod', 'post');
          if (now.button && !now.button.disabled && now.button.getAttribute('aria-disabled') !== 'true') now.button.click();
          else await pressReturn(now.field || now.name);
          return 'sent';
        };
        const secretsOf = new Set();
        const clearSignIn = () => {
          for (const e of fields()) if (hasWords(e) && secretsOf.has(held(e))) put(e, '');
        };
        """#
}
