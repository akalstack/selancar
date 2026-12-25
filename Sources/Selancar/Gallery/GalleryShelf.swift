import SelancarAI
import SelancarCore
import SwiftUI

/// One thing in the Gallery, whether it can be added, was added from there, or is the person's own.
struct GalleryEntry: Identifiable {
    /// Of the reviewed list. Nil for what came from elsewhere.
    var item: GalleryItem?
    var skill: Skill?
    var connector: Connector?

    var address: GalleryAddress {
        if let item { return .item(item.id) }
        if let connector { return .connector(connector.id) }
        return .skill(skill?.id ?? "")
    }
    var id: String { address.url.absoluteString }

    var isConnector: Bool { if case .connector? = item?.what { true } else { connector != nil } }
    /// In small letters behind its name, where all kinds stand together.
    var kind: String { isMacro ? say("Macro") : isConnector ? say("App") : say("Skill") }
    /// In a list, of one that cannot be connected.
    var closedLine: String? { isWebsite ? say("Works on its website while you are signed in") : nil }
    var isMacro: Bool { if case .macro? = item?.what { true } else { false } }
    var isAdded: Bool { skill != nil || connector != nil }

    /// What the person called it counts.
    var title: String { skill?.skill.title ?? connector?.name ?? item?.title ?? "" }
    var about: String { skill?.skill.description ?? item?.description ?? "" }
    /// What it does. When AI should use it is for the AI, and stands on its page.
    var line: String {
        let when = [" Use ", " \(say("Use", meaning: "before when to use a skill")) "]
        let line = when.reduce(about) { $0.components(separatedBy: $1).first ?? $0 }
        return line.isEmpty && isConnector ? say("Added by you") : line
    }
    var sites: [String] { skill?.skill.sites ?? item?.sites ?? [] }
    /// As the list writes it, in English.
    var category: String { item?.category ?? "Yours" }
    var maker: String { [item?.maker, skill?.skill.maker].compactMap { $0 }.first { !$0.isEmpty } ?? say("You") }
    /// The name of the service it belongs to.
    var service: String? {
        isConnector ? item.flatMap { ServiceMark.service(ofItem: $0.id) } : ServiceMark.service(ofSites: sites)
    }
    /// As a package names it.
    var part: PackagePart? { item.map { isConnector ? .connector($0.id) : .skill($0.id) } }
    /// A key or an app of the person comes first, so its page opens instead.
    var signIn: ConnectorSignIn? { if case .connector(_, let signIn, _, _, _)? = item?.what { signIn } else { nil } }
    var asksForMore: Bool { signIn == .key || signIn == .app }
    /// It cannot be connected, and works on its website.
    var isWebsite: Bool { signIn == .website && connector == nil }
    var website: URL? {
        guard isWebsite, case .connector(let address, _, _, _, _)? = item?.what else { return nil }
        return URL(string: address)
    }
    var note: String { if case .connector(_, _, _, let note, _)? = item?.what { note } else { "" } }
    var isBeta: Bool { if case .connector(_, _, _, _, let isBeta)? = item?.what { isBeta && !isWebsite } else { false } }

    enum State: Equatable {
        case new, website, connecting, signingIn, needsSignIn, needsApp, failed(String), update, off, ready

        /// It cannot be used before the person did something.
        var needsPerson: Bool {
            switch self {
            case .needsSignIn, .needsApp, .failed, .update: true
            default: false
            }
        }
    }
}

/// Everything there is for this window's profile, in one list.
struct GalleryShelf {
    let entries: [GalleryEntry]
    let discover: Discover

    init(items: [GalleryItem], discover: Discover, skills: [Skill], connectors: [Connector]) {
        var skillOf: [String: Skill] = [:], connectorAt: [String: Connector] = [:]
        for skill in skills where !skill.galleryID.isEmpty { skillOf[skill.galleryID] = skillOf[skill.galleryID] ?? skill }
        for connector in connectors {
            if case .web(let address, _) = connector.place { connectorAt[address] = connectorAt[address] ?? connector }
        }
        var used: Set<String> = []
        var entries = items.map { item in
            var entry = GalleryEntry(item: item)
            switch item.what {
            case .skill: entry.skill = skillOf[item.id]
            case .connector(_, .website, _, _, _): break
            case .connector(let address, _, _, _, _): entry.connector = connectorAt[address]
            case .macro: break
            }
            used.formUnion([entry.skill?.id, entry.connector?.id].compactMap { $0 })
            return entry
        }
        entries += connectors.filter { !used.contains($0.id) }.map { GalleryEntry(connector: $0) }
        entries += skills.filter { !used.contains($0.id) }.map { GalleryEntry(skill: $0) }
        (self.entries, self.discover) = (entries, discover)
    }

    subscript(_ address: GalleryAddress) -> GalleryEntry? {
        switch address {
        case .item(let id): entries.first { $0.item?.id == id }
        case .skill(let id): entries.first { $0.skill?.id == id }
        case .connector(let id): entries.first { $0.connector?.id == id }
        case .part, .yours, .app, .theme, .macro: nil
        }
    }

    func items(_ ids: [String]) -> [GalleryEntry] { ids.compactMap { self[.item($0)] } }

    func of(_ part: GalleryAddress.Part) -> [GalleryEntry] {
        switch part {
        case .discover: entries
        case .themes, .packages, .macros: []
        case .skills: entries.filter { !$0.isConnector && $0.item != nil }
        case .connectors: entries.filter { $0.isConnector && $0.item != nil }
        case .added: entries.filter(\.isAdded).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
    }

    /// For the same service. Without one, of the same kind.
    func like(_ entry: GalleryEntry) -> [GalleryEntry] {
        let others = entries.filter { $0.item != nil && $0.id != entry.id }
        if let service = entry.service {
            let same = others.filter { $0.service == service }
            if !same.isEmpty { return Array(same.prefix(4)) }
        }
        return Array(others.filter { $0.isConnector == entry.isConnector && $0.category == entry.category }.prefix(4))
    }

    /// The best match first. Words of the description count as well, after those of the title.
    func search(_ query: String) -> [GalleryEntry] {
        let byID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let all = entries.map {
            SkillItem(id: $0.id, name: $0.skill?.name ?? $0.item?.id ?? $0.category, title: $0.title, sites: $0.sites)
        }
        let named = SkillItem.search(all, query: query).compactMap { byID[$0.id] }, ids = Set(named.map(\.id))
        return named
            + entries.filter {
                !ids.contains($0.id)
                    && "\($0.about) \($0.maker) \(GalleryCategory.title($0.category))".localizedCaseInsensitiveContains(query)
            }
    }
}

extension ShellModel {
    /// Without AI only what works without it is there, and without connectors none of them. Themes and macros are no entries.
    var galleryShelf: GalleryShelf {
        guard let skills = gallerySkills else {
            return GalleryShelf(items: [], discover: .empty, skills: [], connectors: [])
        }
        let hasAI = ai.isOn(.chat), hasConnectors = hasAI && ai.isOn(.connectors)
        let items = skills.gallery.filter { item in
            if case .connector = item.what { return hasConnectors }
            return hasAI || item.worksWithoutAI
        }
        return GalleryShelf(
            items: items, discover: skills.discover, skills: hasAI ? skills.all : [],
            connectors: hasConnectors ? center?.connectors.all ?? [] : [])
    }

    func state(of entry: GalleryEntry) -> GalleryEntry.State {
        if let skill = entry.skill {
            if let item = entry.item, skills?.hasUpdate(item) == true { return .update }
            return skill.offIn.contains(profile.id) ? .off : .ready
        }
        guard let id = entry.connector?.id, let connectors = center?.connectors else { return entry.isWebsite ? .website : .new }
        switch connectors.work[id] {
        case .looking: return .connecting
        case .signingIn: return .signingIn
        case nil: break
        }
        if connectors.needApp.contains(id) { return .needsApp }
        if connectors.needSignIn.contains(id) { return .needsSignIn }
        if let problem = connectors.problems[id] { return .failed(problem) }
        return .ready
    }

    /// The one button of a row, and the large one of its page.
    func press(_ entry: GalleryEntry, _ state: GalleryEntry.State, in model: GalleryModel, from row: String? = nil) {
        claimGallery(model)
        let page = { model.open(entry.address, from: row) }
        switch state {
        case .new:
            guard let item = entry.item else { return }
            if case .connector(let address, _, _, _, _) = item.what {
                // Its key or its app is entered on its page.
                if entry.asksForMore, model.address != entry.address { return page() }
                connect(item, at: address)
            } else {
                Task { await skills?.addFromGallery(item, in: self) }
            }
        case .website: if let site = entry.website { store.open(site, from: .pointer) }
        case .needsApp: page()
        case .needsSignIn: if let id = entry.connector?.id { center?.connectors.signIn(id) }
        case .failed: if let id = entry.connector?.id { center?.connectors.look(at: id) }
        case .update: if let item = entry.item { skills?.look(at: item) }
        case .off: if let id = entry.skill?.id { skills?.set(id, isOn: true, in: profile.id) }
        case .ready:
            if let skill = entry.skill { return useInNewTab(skill.item, from: .pointer) }
            guard let id = entry.connector?.id else { return }
            perform(.newTab, from: .pointer)
            input?.connectors = Array(Set(usualConnectors + [id])).sorted()
            stage?.focusInput(selectingAll: false)
        case .connecting, .signingIn: break
        }
    }

    /// Says what AI will be able to do, before anything opens.
    func connect(_ item: GalleryItem, at address: String, key: String = "") {
        guard let connectors = center?.connectors, ai.isOn(.connectors) else { return }
        notify(Notice(text: say("AI will look things up in \(item.title), and ask before it changes anything"), kind: "connect"))
        Task {
            if let problem = await connectors.connect(name: item.title, address: address, key: key) {
                notify(Notice(text: problem))
            }
        }
    }

    /// The skills are the same in all windows. Their sheets open only where the person was last.
    func claimGallery(_ model: GalleryModel?) { if let model { gallerySkills?.shownIn = model } }
}

/// The kinds of skills and connectors, which the list names in English.
enum GalleryCategory {
    static func title(_ name: String) -> String {
        switch name {
        case "Reading": say("Reading", meaning: "a kind of skill")
        case "Writing": say("Writing")
        case "Shopping": say("Shopping")
        case "Daily life": say("Daily life")
        case "Learning": say("Learning")
        case "Work": say("Work")
        case "Mail": say("Mail")
        case "Yours": say("Yours")
        default: name
        }
    }
}

extension Discover {
    static let empty = Discover(start: [], services: [], roles: [], packages: [], lists: [], themes: [])
}
