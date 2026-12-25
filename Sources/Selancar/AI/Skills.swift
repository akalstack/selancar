import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// The skills of all profiles, and the Gallery they can come from. The core keeps them; this is how the windows see them.
@Observable
final class Skills {
    @ObservationIgnored private unowned let shared: AICore
    private(set) var all: [Skill] = []
    private(set) var gallery: [GalleryItem] = []
    private(set) var discover = Discover(start: [], services: [], roles: [], packages: [], lists: [], themes: [])
    /// The Gallery the person used last. What waits to be read or written opens there, and not in every window.
    weak var shownIn: GalleryModel?
    private(set) var hasRead = false
    var chosenID: String?
    /// One that is open to be changed.
    var draft: Draft?
    /// Something from elsewhere, for the person to read. It is only added after that.
    var review: Review?
    /// Why something did not work, said once in the window.
    var problem: String?
    /// The list was not signed, or could not be reached.
    private(set) var galleryProblem: String?
    private(set) var isBusy = false

    init(shared: AICore) {
        self.shared = shared
        recent = shared.home.isTemporary || shared.home.isPrivate ? [:] : Preferences.load(Self.recentKey, [:])
    }

    /// What the editor holds.
    struct Draft: Identifiable {
        let id = UUID()
        /// Nil for a new one.
        var skill: Skill?
        var text: SkillText
        var source: SkillSource = .own
        /// The chat an AI may write it from.
        var chat: String?
    }

    /// One or more skills that were found, or a new version of one that is here.
    struct Review: Identifiable {
        let id = UUID()
        var draft: SkillDraft?
        var found: [FoundSkill] = []
        var isOnline = false
        /// From the Gallery: what is added, and the one it would take the place of.
        var item: GalleryItem?
        var old: Skill?
        /// Several skills and connectors that belong together, and where they come from.
        var package: FoundPackage?
        var source = ""
    }

    func review(in model: GalleryModel) -> Binding<Review?> {
        Binding(get: { [self] in shownIn === model ? review : nil }, set: { [self] in review = $0 })
    }

    func draft(in model: GalleryModel) -> Binding<Draft?> {
        Binding(get: { [self] in shownIn === model ? draft : nil }, set: { [self] in draft = $0 })
    }

    // MARK: Beginning

    /// The list that comes with the app.
    private static var brought: URL {
        Bundle.main.url(forResource: "gallery", withExtension: "json")
            // In tests there is no app around the code.
            ?? URL(filePath: #filePath).appending(path: "../../../../gallery/gallery.json").standardized
    }

    /// For tests: a list on this Mac, signed with a key that lives as long as the test.
    static var practice: GalleryPlace?

    /// Nil until there is a public place for it. Then nothing is ever fetched.
    static var place: GalleryPlace? {
        if let practice { return practice }
        let info = Bundle.main.infoDictionary ?? [:]
        let address = LaunchOptions.value(after: "--gallery") ?? info["SelancarGalleryAddress"] as? String ?? ""
        let key = LaunchOptions.value(after: "--gallery-key") ?? info["SelancarGalleryKey"] as? String ?? ""
        return address.isEmpty || key.isEmpty ? nil : GalleryPlace(address: address, key: key)
    }

    func begin(_ core: Core) async {
        await openGallery(core)
        await moveOldPrompts(core)
        if shared.home.isTemporary || !Preferences.load(Self.startedKey, false) {
            // App actions could be turned off before. Then they do not come back as skills.
            let added = try? await core.addStarters(wanted: Preferences.load("readyPrompts", true))
            if added != nil, !shared.home.isTemporary { Preferences.save(true, Self.startedKey) }
        }
        await read(core)
    }

    private func openGallery(_ core: Core) async {
        let list = Self.brought.path(percentEncoded: false)
        if let opened = try? await core.openGallery(brought: list, place: Self.place) { show(opened) }
        Preferences.save(gallery.contains(where: \.worksWithoutAI), "galleryWithoutAI")
    }

    private func show(_ list: Gallery) {
        if gallery != list.items { gallery = list.items }
        guard discover != list.discover else { return }
        discover = list.discover
        book = ServiceBook(
            services: list.discover.services.map { one in
                let start = URL(string: one.start.isEmpty ? "https://\(one.sites.first ?? "")/" : one.start)
                return SkillService(
                    id: one.id, name: one.title, sites: one.sites, start: start ?? URL(string: "about:blank")!,
                    connector: one.connector.isEmpty ? nil : one.connector)
            },
            roles: list.discover.roles.map { .init(id: $0.id, title: $0.title, question: $0.question, services: $0.services) })
    }

    private static let startedKey = "startedSkills", beforeKey = "promptsBefore"
    private struct Before: Codable { var prompts: [SavedPrompt], movedAt: Date }

    /// Saved prompts of before become skills. The core knows which ones it has already, so a crash in between makes
    /// nothing twice, and the old ones only go when all of them are there. A copy stays for a month.
    private func moveOldPrompts(_ core: Core) async {
        guard !shared.home.isPrivate else { return }
        if let before = Preferences.load(Self.beforeKey, nil as Before?), before.movedAt.timeIntervalSinceNow < -30 * 86_400 {
            Preferences.remove(Self.beforeKey)
        }
        let old = Preferences.load("prompts", [SavedPrompt]())
        guard !old.isEmpty else { return }
        let prompts = old.map { OldPrompt(id: $0.id, title: $0.title, text: $0.text, sites: $0.sites) }
        guard (try? await core.movePrompts(prompts: prompts)) != nil else { return }
        Preferences.save(Before(prompts: old, movedAt: .now), Self.beforeKey)
        Preferences.remove("prompts")
    }

    private func read(_ core: Core) async {
        guard let next = try? await core.skills() else { return }
        if all != next { all = next }
        hasRead = true
    }

    /// An AI may have made or changed one.
    func readAgain() { if let core = shared.core { Task { await read(core) } } }

    /// The core closed, because AI is off.
    func forget() { (all, hasRead, draft, review) = ([], false, nil, nil) }

    // MARK: Asking

    subscript(id: String?) -> Skill? { id.flatMap { id in all.first { $0.id == id } } }
    var chosen: Skill? { self[chosenID] ?? all.first }

    func items(in profile: String) -> [SkillItem] { all.filter { !$0.offIn.contains(profile) }.map(item) }

    /// With the services it works with, as the Gallery knows them.
    func item(_ skill: Skill) -> SkillItem { skill.item.filled(from: book) }

    /// What the Gallery knows about services and roles.
    private(set) var book = ServiceBook()

    func title(of id: String?) -> String? { self[id]?.skill.title }

    /// What each profile started last, newest first.
    private(set) var recent: [String: [String]]

    func used(_ id: String, in profile: String) {
        recent[profile] = Array(([id] + (recent[profile] ?? []).filter { $0 != id }).prefix(10))
        saveRecent()
    }

    func forget(profile: String) {
        guard recent.removeValue(forKey: profile) != nil else { return }
        saveRecent()
    }

    private static let recentKey = "recentSkills"
    private var staysHere: Bool { shared.home.isTemporary || shared.home.isPrivate }
    private func saveRecent() { if !staysHere { Preferences.save(recent, Self.recentKey) } }

    /// The one that was added from the Gallery, if it is still here.
    func added(_ item: GalleryItem) -> Skill? {
        all.first { if case .gallery(let id, _) = $0.source { id == item.id } else { false } }
    }

    func hasUpdate(_ item: GalleryItem) -> Bool {
        if case .gallery(_, let version)? = added(item)?.source { version < item.version } else { false }
    }

    // MARK: Changing

    /// Says what went wrong in the window, and reads the list again.
    @discardableResult
    private func change<T>(_ body: (Core) async throws -> T) async -> T? {
        guard let core = shared.core else { return nil }
        problem = nil
        do {
            let result = try await body(core)
            await read(core)
            return result
        } catch {
            problem = AICenter.words(error)
            return nil
        }
    }

    func save(_ draft: Draft) async -> Bool {
        let saved = await change { core in
            if let old = draft.skill { return try await core.changeSkill(id: old.id, text: draft.text) }
            return try await core.addSkill(draft: SkillDraft(skill: draft.text, source: draft.source, leftOut: [], warnings: []))
        }
        if let saved { chosenID = saved.id }
        return saved != nil
    }

    func remove(_ id: String) { Task { await change { try await $0.removeSkill(id: id) } } }
    func setAIPicks(_ id: String, _ picks: Bool) { Task { await change { try await $0.setSkillAiPicks(id: id, picks: picks) } } }
    func set(_ id: String, isOn: Bool, in profile: String) {
        Task { await change { try await $0.setSkillOn(id: id, profile: profile, on: isOn) } }
    }
    func versions(of id: String) async -> [SkillVersion] { (try? await shared.core?.skillVersions(id: id)) ?? [] }
    func bringBack(_ id: String, _ version: SkillVersion) async {
        await change { try await $0.bringBackSkill(id: id, version: version.number) }
    }
    func like(_ title: String, except: String?) -> String? { shared.core?.skillLike(title: title, except: except) }

    // MARK: From elsewhere

    /// A file or folder the person chose. Skills of other AI apps are only found this way.
    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.prompt = say("Read")
        panel.message =
            say("Choose a skill, a folder with skills, or a package for Claude. You can read all of it before it is added.")
        panel.begin { [self] in if $0 == .OK, let place = panel.url { open(place) } }
    }

    func open(_ place: URL) {
        if place.pathExtension.lowercased() == SavedPrompt.fileType { return readAction(place) }
        let path = place.path(percentEncoded: false)
        Task {
            await search(isOnline: false, source: place.lastPathComponent) {
                try await $0.findSkills(path: path)
            } read: {
                try await $0.readSkill(path: $1)
            } package: {
                try await $0.readPackage(path: $1)
            }
        }
    }

    func open(address: String) async {
        await search(isOnline: true, source: address) {
            try await $0.findSkillsOnline(address: address)
        } read: {
            try await $0.readSkillOnline(address: $1)
        } package: {
            try await $0.readPackageOnline(address: $1)
        }
    }

    private func search(
        isOnline: Bool, source: String, _ find: (Core) async throws -> [FoundSkill],
        read: (Core, String) async throws -> SkillDraft, package: (Core, String) async throws -> FoundPackage
    ) async {
        isBusy = true
        defer { isBusy = false }
        let next = await change { core in
            let found = try await find(core)
            guard found.count == 1 else { return Review(found: found, isOnline: isOnline) }
            if found[0].isPackage {
                return Review(isOnline: isOnline, package: try await package(core, found[0].place), source: source)
            }
            return Review(draft: try await read(core, found[0].place), isOnline: isOnline)
        }
        if let next { review = next }
    }

    /// One of several.
    func read(_ found: FoundSkill, isOnline: Bool) async {
        isBusy = true
        defer { isBusy = false }
        if found.isPackage {
            let package = await change {
                isOnline ? try await $0.readPackageOnline(address: found.place) : try await $0.readPackage(path: found.place)
            }
            guard let package else { return }
            review?.package = package
            review?.source = found.place
            return
        }
        let draft = await change {
            isOnline ? try await $0.readSkillOnline(address: found.place) : try await $0.readSkill(path: found.place)
        }
        if let draft { review?.draft = draft }
    }

    private func readAction(_ file: URL) {
        problem = nil
        do {
            // Not more than one that is allowed, however large the file is.
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: SavedPrompt.longestFile + 1) ?? Data()
            guard let text = String(data: data, encoding: .utf8) else {
                throw data.count > SavedPrompt.longestFile ? SavedPrompt.FileProblem.tooLong : .noAction
            }
            let old = try SavedPrompt(file: text)
            review = Review(
                draft: SkillDraft(
                    skill: SkillText(old.title, text: old.text, sites: old.sites),
                    source: .file(name: file.lastPathComponent), leftOut: [], warnings: []))
        } catch { problem = (error as? SavedPrompt.FileProblem)?.words ?? say("This file could not be opened.") }
    }

    /// Read and checked by Selancar, so it is there with one click. Its page has the whole text.
    @discardableResult
    func addFromGallery(_ item: GalleryItem, in shell: ShellModel) async -> Skill? {
        let added = await change { try await $0.addFromGallery(item: item.id, version: item.version) }
        guard let added else {
            shell.notify(Notice(text: problem ?? say("It could not be added")))
            return nil
        }
        shell.notify(
            Notice(
                text: say("\(added.skill.title) added"),
                action: (say("Undo"), { [self] in remove(added.id) })))
        return added
    }

    /// One of several, so nothing is said for each.
    func addForPackage(_ id: String) async -> Bool {
        guard let item = gallery.first(where: { $0.id == id }) else { return false }
        return await change { try await $0.addFromGallery(item: item.id, version: item.version) } != nil
    }

    /// One of a package the person read.
    func addRead(_ draft: SkillDraft) async -> Skill? { await change { try await $0.addSkill(draft: draft) } }

    /// The person read it.
    func add(_ review: Review) async -> Bool {
        let added = await change { core in
            if let item = review.item { return try await core.addFromGallery(item: item.id, version: item.version) }
            guard let draft = review.draft else { throw CancellationError() }
            return try await core.addSkill(draft: draft)
        }
        if let added { chosenID = added.id }
        return added != nil
    }

    /// One file, or a folder when it has more texts.
    func share(_ skill: Skill) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = skill.skill.files.isEmpty ? "\(skill.name).md" : skill.name
        panel.isExtensionHidden = false
        panel.begin { [self] in
            guard $0 == .OK, let place = panel.url else { return }
            Task { await change { try await $0.saveSkillAs(id: skill.id, place: place.path(percentEncoded: false)) } }
        }
    }

    // MARK: The Gallery

    /// Also while AI is off: then the core opens for this alone.
    func visitGallery() async {
        let visit = NSObject()
        guard let core = try? await shared.open(for: visit) else { return }
        await openGallery(core)
        if let place = Self.place {
            do {
                show(try await core.refreshGallery(place: place))
                galleryProblem = nil
            } catch { galleryProblem = AICenter.words(error) }
        }
        await shared.leave(visit)
    }

    /// The whole text of a skill, and what is new when it is here already. Nothing is added by looking.
    func look(at item: GalleryItem) {
        guard case .skill(let skill) = item.what else { return }
        problem = nil
        review = Review(
            draft: SkillDraft(skill: skill, source: .gallery(id: item.id, version: item.version), leftOut: [], warnings: []),
            item: item, old: added(item))
    }

    static var galleryWorksWithoutAI: Bool { Preferences.load("galleryWithoutAI", false) }
}

extension Skill {
    var item: SkillItem {
        var item = SkillItem(
            id: id, name: name, title: skill.title, about: skill.description, sites: skill.sites,
            starts: skill.starts.compactMap(URL.init(string:)), opensAll: skill.opensAll, startsAtOnce: skill.atOnce)
        (item.connectors, item.roles, item.necessary) = (skill.connectors, skill.roles, skill.needs)
        return item
    }

    /// Where it came from, in a few words.
    var origin: String {
        switch source {
        case .own: say("Made by you")
        case .ai: say("Suggested by AI")
        case .gallery: say("From the Gallery")
        case .file(let name): say("Not reviewed, from \(name)")
        case .address(let url): say("Not reviewed, from \(URL(string: url)?.host() ?? url)")
        }
    }
}

extension SkillText {
    init(_ title: String = "", about: String = "", text: String = "", sites: [String] = []) {
        self.init(
            title: title, description: about, text: text, sites: sites, starts: [], opensAll: false, atOnce: false,
            connectors: [],
            roles: [], needs: [], maker: "", license: "", files: [])
    }

    nonisolated var words: SkillWords {
        SkillWords(
            title: title, about: description, text: text, sites: sites,
            begins: connectors.map { say("App: \($0)") } + roles.map { say("Works with your \($0)") } + starts
                + (opensAll ? [say("Opens all of its sites")] : []) + (atOnce ? [say("Starts as soon as it is chosen")] : []),
            maker: maker, files: files.map(\.path))
    }
}

extension GalleryItem: @retroactive Identifiable {
    /// With AI off, only these are shown.
    var worksWithoutAI: Bool { if case .macro(_, let needsAI) = what { !needsAI } else { false } }
}

extension ShellModel {
    var skills: Skills? { center?.shared.skills }

    /// With AI off, the Gallery is there only while it has something that works without AI.
    var gallerySkills: Skills? {
        guard let skills = profile.shared?.skills else { return nil }
        return ai.isOn(.chat) || Skills.galleryWorksWithoutAI ? skills : nil
    }

    /// Every skill that is on in this profile, which is what the person can start. Empty while AI chat is off.
    var usableSkills: [SkillItem] { chats?.core == nil ? [] : skills?.items(in: profile.id) ?? [] }

    /// What Selancar offers by itself: only those that fit the page in view.
    var offeredSkills: [SkillItem] { SkillItem.offered(usableSkills, on: pageInView) }

    var pageInView: URL? { view == .page ? store.activePage?.url : nil }

    /// With one click, and without a word. One for another site waits in the input, which says where it will work, unless
    /// it needs no words. Then it opens its site.
    func use(_ skill: SkillItem, from origin: ActionOrigin) {
        guard let skill = usableSkills.first(where: { $0.id == skill.id }) else { return }
        showPagePanel(from: origin)
        guard skill.startsAtOnce || skill.fits(pageInView), !showsWaysFirst(skill) else { return hold(skill) }
        // Another task goes on in its own chat.
        if chat?.isRunning == true { newChat() }
        ask("", following: skill)
    }

    /// Whatever is in view stays there.
    func useInNewTab(_ skill: SkillItem, from origin: ActionOrigin) {
        guard let skill = usableSkills.first(where: { $0.id == skill.id }) else { return }
        perform(.newTab, from: origin)
        hold(skill)
    }

    /// In a new tab, and at once when it needs no words.
    func start(_ skill: SkillItem, from origin: ActionOrigin) {
        guard let skill = usableSkills.first(where: { $0.id == skill.id }) else { return }
        guard skill.startsAtOnce, !showsWaysFirst(skill) else { return useInNewTab(skill, from: origin) }
        perform(.newTab, from: origin)
        ask("", following: skill)
    }

    /// Before a skill with several services starts for the first time, the person sees them and can leave some out.
    private func showsWaysFirst(_ skill: SkillItem) -> Bool {
        skill.needs.count > 1 && !space.packages.shelf.started.contains(skill.id)
    }

    private func hold(_ skill: SkillItem) {
        input?.follow(skill)
        if skill.needs.count > 1 { space.packages.start(skill.id) }
        Task { await lookUpVisits(of: skill) }
        stage?.focusInput(selectingAll: false)
    }

    // MARK: Where a skill works

    /// The tabs a skill can work in, the one used last first.
    func tabs(for skill: SkillItem) -> [BrowserTab] {
        let known = Dictionary(uniqueKeysWithValues: tabsForAI.filter { skill.isMade(for: $0.url) }.map { ($0.id, $0) })
        let used = store.recentIDs.compactMap { known[$0] }, places = Set(used.map(\.id))
        return used + tabsForAI.filter { known[$0.id] != nil && !places.contains($0.id) }
    }

    /// The skill in the input works on another page, so the one in view does not go along.
    var worksElsewhere: Bool {
        guard let place = input?.skill.flatMap(place(of:)) else { return false }
        return place != store.activeID.map(SkillPlace.tab)
    }

    /// See `SkillPlace.of`. Nil for a skill that works everywhere.
    func place(of skill: SkillItem) -> SkillPlace? {
        guard skill.hasPlace, let input else { return nil }
        let inView = pageIsForAI && input.includesPage ? store.activeID : nil
        // The page in view is left out while the person keeps it from AI.
        let tabs = tabs(for: skill).filter { view != .page || $0.id != store.activeID || $0.id == inView }
        return SkillPlace.of(
            skill,
            .init(
                chosen: input.skillPlace, inView: inView, tabs: tabs.compactMap { tab in tab.url.map { (tab.id, $0) } },
                added: input.sharedTabs, chosenBefore: space.skillMemory.choices.services,
                visited: input.visitedServices ?? [], mayOpen: ai.isOn(.browsing), connectors: readyConnectors,
                roles: space.packages.shelf.roles, off: input.leftOut))
    }

    /// Those that can be used right now, by their ids in the Gallery. One that was added by its address counts only when
    /// that is letter for letter the reviewed one.
    var readyConnectors: [String: String] {
        guard ai.isOn(.connectors), let connectors = center?.connectors, let skills else { return [:] }
        var ready: [String: String] = [:]
        for item in skills.gallery {
            guard case .connector(let address, let signIn, _, _, _) = item.what, let connector = connectors.at(address) else {
                continue
            }
            if connectors.isReady(connector.id), signIn != .browser || connector.signedIn { ready[item.id] = connector.id }
        }
        return ready
    }

    /// The service chosen here counts for every skill with it, from now on.
    func choosePlace(_ service: SkillService) {
        input?.skillPlace = .opens(service.start)
        space.skillMemory.choose(service)
    }

    /// Which of its services was visited last, for the label and the choice.
    func lookUpVisits(of skill: SkillItem) async {
        guard let input, input.visitedServices == nil else { return }
        let services =
            skill.needs.isEmpty
            ? (skill.opensAll ? [] : skill.services) : skill.needs.map(\.services).filter { $0.count > 1 }.flatMap { $0 }
        guard services.count > 1 else { return }
        var visits: [(id: String, last: Date)] = []
        for service in services {
            if let last = await space.library.history.lastVisit(on: service.sites) { visits.append((service.id, last)) }
        }
        input.visitedServices = visits.sorted { $0.last > $1.last }.map(\.id)
    }

    /// Asks which service is meant, unless the history knows it, and then goes on.
    /// - Parameter need: What the services are for, when the skill names that.
    func findPlace(
        of skill: SkillItem, among services: [SkillService], for need: SkillNeed? = nil, then goOn: @escaping () -> Void
    ) {
        guard let input else { return }
        guard input.visitedServices != nil else {
            Task {
                await lookUpVisits(of: skill)
                if self.input === input { goOn() }
            }
            return
        }
        withAnimation(motion.fade) { input.placeQuestion = .init(skill: skill, services: services, need: need, goOn: goOn) }
    }

    func answerPlace(_ service: SkillService?) {
        guard let question = input?.placeQuestion else { return }
        withAnimation(motion.fade) { input?.placeQuestion = nil }
        guard let service else { return stage?.focusInput(selectingAll: false) ?? () }
        if let need = question.need, need.isRole { choose(service, for: need) } else { choosePlace(service) }
        question.goOn()
    }

    /// The person has nothing for this role. It counts for every skill, until another choice is made.
    func answerNone() {
        guard let question = input?.placeQuestion, let need = question.need else { return }
        withAnimation(motion.fade) { input?.placeQuestion = nil }
        choose(nil, for: need)
        question.goOn()
    }

    func choose(_ service: SkillService?, for need: SkillNeed) {
        space.packages.choose(service?.id, for: need.id)
        if let service { space.skillMemory.choose(service) }
    }

    /// A file from the Finder. It is only shown.
    func read(action file: URL) {
        guard let skills else { return notify(Notice(text: say("Skills need AI, which is off"))) }
        openGallery(.part(.added))
        skills.open(file)
    }

    func makeSkill(_ name: String = "") {
        openGallery()
        skills?.draft = Skills.Draft(text: SkillText(name))
    }

    var canMakeSkillOfChat: Bool {
        chats?.core != nil && chat.map { !$0.isRunning && $0.entries.contains(where: \.isAnswer) } == true
    }

    func makeSkillOfChat() {
        guard let skills, let chat, let core = chats?.core?.core(chat.id) else { return }
        Task {
            guard let engine = try? await center?.open(), let made = try? await engine.skillFromChat(chat: core) else { return }
            openGallery()
            skills.draft = Skills.Draft(text: made.skill, chat: core)
        }
    }
}
