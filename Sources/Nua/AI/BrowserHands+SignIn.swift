import Foundation
import NuaAI
import NuaCore
import NuaEngine

/// Signing in with a login the person saved. AI hears whether it worked, and nothing else. See
/// "Sign in for AI" in docs/ai-core.md.
extension BrowserHands {
    struct SignInPart: Decodable {
        /// "password", "name", or why there is nothing for it.
        var kind: String
        /// Where the form sends.
        var target: String
        var page: String
        /// What would be pressed. Nil for the Return key.
        var button: PageReader.Element?
    }

    /// Where it may happen, seen a moment ago.
    struct SignInPlace {
        let url: URL
        let origin: String
        let host: String
        let part: SignInPart
        let logins: [SavedLogin]
    }

    // MARK: For the core

    func signIn(_ tab: TabID, _ chat: String, isKnown: Bool, isAlone: Bool) async throws -> SignInAnswer {
        let place: SignInPlace
        switch try await signInPlace(tab, chat) {
        case .failure(let no): return .no(reason: no.words)
        case .success(let found): place = found
        }
        guard let permissions = host.shell(of: tab)?.space.passwords.forAI else { return .no(reason: SignInProblem.off.words) }
        if isAlone, DelicateSites.has(place.url) { return .no(reason: SignInProblem.onlyYou(place.host).words) }
        // A site the task was not about asks again, and so does one that did not take the password a moment ago.
        guard isKnown, !permissions.isDoubtful(place.origin, chat: chat),
            let permission = permissions.permission(for: place.url, chat: chat, isAlone: isAlone),
            let login = place.logins.first(where: { $0.username == permission.username })
        else { return .ask(host: place.host) }
        // The end of the task must not leave a password in the page, so this goes on to its end in any case.
        let work = Task { await self.use(login, at: place.origin, in: tab, chat) }
        guard let problem = await work.value else { return .done }
        // A routine must not lock the account by trying the old password every morning.
        if problem == .notTaken { permissions.refused(permission) }
        return .no(reason: problem.words)
    }

    // MARK: For the card

    /// The names the person can choose from. Never for AI.
    func logins(for tab: TabID, host name: String) async -> [SavedLogin] {
        guard let shell = host.shell(of: tab), let url = shell.store.models[tab]?.page?.engine.state.url,
            url.siteNameWithPort == name
        else { return [] }
        return await saved(for: url, in: shell).fitting
    }

    /// What the card offers for this page.
    func scopes(for tab: TabID) -> [SignInForAI.Scope] {
        guard let shell = host.shell(of: tab), let page = shell.store.models[tab]?.page?.engine else { return [.once] }
        return shell.space.passwords.forAI.scopes(for: (page as? any PageActions)?.documentURL ?? page.state.url)
    }

    /// The person pressed one of the buttons. macOS asks who they are, and then it happens.
    /// - Returns: Why it did not work.
    func signIn(
        _ login: SavedLogin, _ scope: SignInForAI.Scope, in tab: TabID, host name: String, _ chat: String,
        isOpen: () -> Bool = { true }
    ) async -> SignInProblem? {
        guard case .success(let place)? = try? await signInPlace(tab, chat), place.host == name, place.logins.contains(login),
            let permissions = host.shell(of: tab)?.space.passwords.forAI
        else { return .changed }
        guard await permissions.identify(place.host) else { return .notThere }
        // Stop, or another answer, in the meantime.
        guard isOpen() else { return .changed }
        let problem = await use(login, at: place.origin, in: tab, chat)
        // What did not work is no permission for later.
        if problem == nil, isOpen() {
            permissions.allow(SignInPermission(site: place.origin, username: login.username, since: .now), scope, chat: chat)
        }
        return problem
    }

    // MARK: Whether

    private func saved(for url: URL, in shell: ShellModel) async -> (fitting: [SavedLogin], all: [String]) {
        guard let engine = shell.space.passwords.engine, let all = try? await engine.savedLogins(), all.takenBy == nil else {
            return ([], [])
        }
        // The first line of the name in the store is the whole place it was saved for.
        let fitting = all.saved.filter { login in
            SignInRules.fits(login.site, url)
                && SignInRules.fits(
                    login.id.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? "", url)
        }
        return (fitting, all.saved.map(\.site))
    }

    private func signInPlace(_ tab: TabID, _ chat: String) async throws -> Result<SignInPlace, SignInProblem> {
        try mayLook(tab)
        guard let shell = host.shell(of: tab) else { throw BrowserError.TabIsClosed }
        let passwords = shell.space.passwords
        guard !shell.space.isPrivate, passwords.place == .nua, passwords.takenBy == nil else { return .failure(.off) }
        let page = try page(tab)
        for _ in 0..<100 where page.state.isLoading { try await Task.sleep(for: .milliseconds(100)) }
        guard page.state.failure == nil, let url = page.documentURL ?? page.state.url, let origin = SignInRules.origin(of: url),
            !passwords.wasWarned(url)
        else { return .failure(.notSecure) }
        let found = await saved(for: url, in: shell)
        guard !found.fitting.isEmpty else {
            if let real = SignInRules.lookalike(of: url, among: found.all) { return .failure(.lookalike(url.siteName, real)) }
            return .failure(.nothingSaved(url.siteName))
        }
        guard passwords.forAI.mayTry(origin, chat: chat) else { return .failure(.tooOften) }
        guard let part = await part(of: page) else { return .failure(.changed) }
        switch part.kind {
        case "password", "name":
            guard maySend(part, from: url, passwords) else { return .failure(.sendsElsewhere) }
            guard part.button.map({ onlySignsIn(button: $0.facts) }) != false else { return .failure(.noForm) }
            return .success(SignInPlace(url: url, origin: origin, host: url.siteNameWithPort, part: part, logins: found.fitting))
        case "new": return .failure(.newPassword)
        case "hidden": return .failure(.hidden)
        case "insecure": return .failure(.notSecure)
        default: return .failure(.noForm)
        }
    }

    private func maySend(_ part: SignInPart, from url: URL, _ passwords: Passwords) -> Bool {
        SignInRules.maySend(to: part.target, from: url) && URL(string: part.target).map({ passwords.wasWarned($0) }) == false
    }

    private func part(of page: any PageActions) async -> SignInPart? {
        PageReader.decode(SignInPart.self, try? await page.run(PageScript.signInPart, [:]))
    }

    // MARK: Doing it

    /// From here until the end nobody looks into the tab, in this chat or in another one.
    private func use(_ login: SavedLogin, at origin: String, in tab: TabID, _ chat: String) async -> SignInProblem? {
        guard turns[tab]?.isOpen != true, let shell = host.shell(of: tab), let engine = shell.space.passwords.engine else {
            return .changed
        }
        let turn = PersonsTurn(chat: chat)
        turn.isOfSignIn = true
        turn.takeWords(of: turns[tab])
        turns[tab] = turn
        let permissions = shell.space.passwords.forAI
        let secret = try? await engine.password(of: login.id)
        var problem: SignInProblem? = .changed
        if let secret, secret.value.count >= SignInRules.shortest {
            // Known before it is written, so there is no moment in which it could be seen.
            SignInMemory.shared.learn(secret.value, name: login.username, at: origin)
            turn.add(Array(SignInMemory.shared.words(on: URL(string: origin))))
            problem = await write(login.username, secret, at: origin, in: tab, shell.space.passwords, chat: chat) {
                // It counts from the moment it is sent. Only a clear yes takes it back.
                permissions.tries(origin, chat: chat)
            }
        } else if secret != nil {
            problem = .short
        }
        if problem == nil { permissions.worked(origin, chat: chat) }
        if problem == nil || problem == .notTaken || problem == .unclear {
            let name = chats?.core?.title(of: chat) ?? ""
            shell.space.passwords.used(SignInUse(site: origin, at: .now, chat: name, worked: problem == nil))
        }
        // When the page does not get as far as hiding it, the tab stays closed for AI.
        do { try await takeBack(tab) } catch { return problem ?? .closed }
        return problem
    }

    private func write(
        _ name: String, _ secret: Secret, at origin: String, in tab: TabID, _ passwords: Passwords, chat: String,
        sends: () -> Void
    ) async -> SignInProblem? {
        let isCalm = !isInView(tab) || host.motion.effects == .reduced
        // The name first and the password on the next page is as usual as both together.
        for step in 0..<2 {
            guard let page = try? page(tab), let url = page.documentURL ?? page.state.url, SignInRules.origin(of: url) == origin,
                let part = await part(of: page), ["password", "name"].contains(part.kind), maySend(part, from: url, passwords),
                part.button.map({ onlySignsIn(button: $0.facts) }) != false
            else { return step == 0 ? .changed : .otherWay }
            // The page with only a name gets only the name.
            let isLast = part.kind == "password"
            if isLast { sends() }
            let said = try? await page.run(
                PageScript.signIn,
                [
                    "origin": origin, "target": part.target, "name": name, "password": isLast ? secret.value : "",
                    "isCalm": isCalm,
                ])
            // Nil: the page went on before it could answer, which is what should happen.
            if said == "changed" {
                if isLast { passwords.forAI.takesBack(origin, chat: chat) }
                return .changed
            }
            let next = await afterSending(part, in: tab)
            if isLast {
                if let page = try? self.page(tab) { _ = try? await page.run(PageScript.clearSignIn, [:]) }
                return switch next {
                case "none"?: nil
                case "new"?, "frame"?, "insecure"?, nil: .unclear
                default: .notTaken
                }
            }
            guard next == "password" else { return next == "name" ? .notTaken : .otherWay }
        }
        return .otherWay
    }

    /// What form there is once the page calmed down. "none" is what a site shows that let somebody in.
    private func afterSending(_ before: SignInPart, in tab: TabID) async -> String? {
        let start = ContinuousClock.now
        var same = 0, last = ""
        while start.duration(to: .now) < .seconds(20) {
            try? await Task.sleep(for: .milliseconds(200))
            guard let page = try? page(tab) else { return nil }
            guard page.state.failure == nil else { return nil }
            guard !page.state.isLoading, let part = await part(of: page) else {
                same = 0
                continue
            }
            same = part.kind == last ? same + 1 : 0
            last = part.kind
            // Another form is an answer after a moment. The same one on the same page may only be waiting for its server.
            let isOld = part.kind == before.kind && part.page == before.page
            if same >= (isOld ? 30 : 5) { return part.kind }
        }
        return last
    }

    // MARK: Hiding

    /// Other tabs of the site may say it as well.
    func knowSignIns(_ tab: TabID, _ page: any PageActions) {
        let words = SignInMemory.shared.words(on: page.documentURL)
        guard !words.isEmpty else { return }
        let turn = turns[tab] ?? PersonsTurn(chat: "")
        if turns[tab] == nil {
            turn.isOpen = false
            turns[tab] = turn
        }
        if !words.isSubset(of: turn.words) { turn.add(Array(words)) }
    }

    /// The last net: whatever tab, page or macro it comes from, nothing of it goes to the core. `site` is the page it is from.
    func hidden(_ text: String, on site: String? = nil) -> String {
        SignInMemory.shared.hide(text, on: site.flatMap(URL.init(string:)))
    }

    /// Errors carry words of a page as well.
    func hidden(_ error: any Error) -> any Error {
        switch error {
        case BrowserError.NotPossible(let reason): BrowserError.NotPossible(reason: hidden(reason))
        case BrowserError.CouldNotLoad(let reason): BrowserError.CouldNotLoad(reason: hidden(reason))
        default: error
        }
    }

    func hidden(_ outcome: Outcome) -> Outcome {
        guard !SignInMemory.shared.isEmpty else { return outcome }
        let site = outcome.tab?.url
        var clean = outcome
        clean.tab = outcome.tab.map(hidden)
        clean.opened = outcome.opened.map(hidden)
        clean.tabs = outcome.tabs.map(hidden)
        clean.page = outcome.page.map { hidden($0, on: site) }
        clean.offers = outcome.offers.map { hidden($0, on: site) }
        clean.found = outcome.found.map(hidden)
        clean.before = outcome.before.map { hidden($0, on: site) }
        clean.after = outcome.after.map { hidden($0, on: site) }
        clean.note = outcome.note.map { hidden($0, on: site) }
        return clean
    }

    func hidden(_ found: Found) -> Found {
        Found(
            title: hidden(found.title, on: found.key), key: hidden(found.key, on: found.key),
            detail: hidden(found.detail, on: found.key))
    }

    func hidden(_ part: PagePart, on site: String?) -> PagePart {
        switch part {
        case .heading(let level, let text): .heading(level: level, text: hidden(text, on: site))
        case .text(let text): .text(text: hidden(text, on: site))
        case .element(let facts, let value): .element(facts: hidden(facts, on: site), value: hidden(value, on: site))
        case .around: part
        }
    }

    func hidden(_ element: ElementFacts, on site: String?) -> ElementFacts {
        var clean = element
        (clean.label, clean.context) = (hidden(element.label, on: site), hidden(element.context, on: site))
        (clean.href, clean.frameUrl) = (element.href.map { hidden($0) }, element.frameUrl.map { hidden($0) })
        if let form = element.form { clean.form?.actionUrl = hidden(form.actionUrl) }
        clean.draft = element.draft.map { hidden($0, on: site) }
        clean.purchase = element.purchase.map { hidden($0, on: site) }
        return clean
    }

    func hidden(_ draft: PageDraft, on site: String?) -> PageDraft {
        var clean = draft
        // Who a letter is from and to is for the person to read. A password never is.
        clean.parts = draft.parts.map { part in
            var part = part
            part.text = hidden(part.text)
            return part
        }
        return clean
    }

    func hidden(_ offer: Offer, on site: String?) -> Offer {
        var clean = offer
        (clean.name, clean.description) = (hidden(offer.name, on: site), hidden(offer.description, on: site))
        clean.schema = hidden(offer.schema, on: site)
        return clean
    }

    func hidden(_ facts: Facts) -> Facts {
        guard !SignInMemory.shared.isEmpty else { return facts }
        let site = facts.tab?.url
        var clean = facts
        clean.tab = facts.tab.map(hidden)
        clean.elements = facts.elements.map { hidden($0, on: site) }
        clean.targetUrl = facts.targetUrl.map { hidden($0) }
        clean.changes = facts.changes.map { hidden($0, on: site) }
        clean.offer = facts.offer.map { hidden($0, on: site) }
        return clean
    }

    func hidden(_ tab: TabFacts) -> TabFacts {
        var clean = tab
        (clean.url, clean.title) = (hidden(tab.url, on: tab.url), hidden(tab.title, on: tab.url))
        return clean
    }
}

extension URL {
    /// As the card names it.
    var siteNameWithPort: String {
        let name = host(percentEncoded: false) ?? ""
        return port.map { "\(name):\($0)" } ?? name
    }
}
