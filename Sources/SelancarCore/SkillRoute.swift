import Foundation

/// What the reviewed list knows about the services people use, and what each of them is for.
public struct ServiceBook: Equatable, Sendable {
    public struct Role: Identifiable, Hashable, Sendable {
        public let id: String
        public var title: String
        /// "Where are your tickets?"
        public var question: String
        public var services: [String]

        public init(id: String, title: String, question: String, services: [String]) {
            (self.id, self.title, self.question, self.services) = (id, title, question, services)
        }
    }

    public var services: [SkillService]
    public var roles: [Role]

    public init(services: [SkillService] = [], roles: [Role] = []) { (self.services, self.roles) = (services, roles) }

    public subscript(service id: String) -> SkillService? { services.first { $0.id == id } }
    public subscript(role id: String) -> Role? { roles.first { $0.id == id } }
}

/// One thing a skill works with: a service, one of several, or whatever the person uses for a role.
public struct SkillNeed: Identifiable, Hashable, Sendable {
    public let id: String
    public var title: String
    /// What is asked when nothing says which service is meant.
    public var question: String
    public var services: [SkillService]
    /// Its answer counts for every skill with that role, and it can be "none".
    public var isRole: Bool
    /// The skill cannot do without it.
    public var isNeeded: Bool

    public init(
        id: String, title: String, question: String = say("Where should it work?"), services: [SkillService],
        isRole: Bool = false,
        isNeeded: Bool = false
    ) {
        (self.id, self.title, self.question, self.services) = (id, title, question, services)
        (self.isRole, self.isNeeded) = (isRole, isNeeded)
    }
}

extension SkillItem {
    /// With what it works with, for a skill that names connectors or roles. Any other keeps to its sites alone.
    public func filled(from book: ServiceBook) -> SkillItem {
        guard !connectors.isEmpty || !roles.isEmpty else { return self }
        var item = self
        let own = services
        var named = connectors.map { id -> SkillService in
            guard var service = book.services.first(where: { $0.connector == id }) else {
                return SkillService(id: id, name: id.capitalized, sites: [], start: SkillService.nowhere, connector: id)
            }
            let sites = own.filter { $0.isSame(as: service) }.flatMap(\.sites)
            if !sites.isEmpty { service.sites = sites }
            if let start = starts.first(where: service.has) { service.start = start }
            return service
        }
        named += own.filter { service in !named.contains(where: service.isSame) }
        let parts = roles.map { id -> SkillNeed in
            let role = book[role: id]
            return SkillNeed(
                id: id, title: role?.title ?? id.capitalized, question: role?.question ?? say("Where should it work?"),
                services: role?.services.compactMap { book[service: $0] } ?? [], isRole: true)
        }
        if opensAll {
            item.needs = named.map { SkillNeed(id: $0.id, title: $0.name, services: [$0]) } + parts
            for place in item.needs.indices {
                let need = item.needs[place], names = Set(necessary)
                item.needs[place].isNeeded =
                    names.contains(need.id)
                    || !need.isRole && need.services.contains { !names.isDisjoint(with: $0.sites + [$0.connector ?? ""]) }
            }
        } else if named.isEmpty, parts.count == 1 {
            item.needs = parts
        } else {
            var all = named
            for service in parts.flatMap(\.services) where !all.contains(where: service.isSame) { all.append(service) }
            item.needs = [
                SkillNeed(
                    id: all.count == 1 ? all[0].id : "one", title: say(oneOf: all.map(\.name)),
                    question: SkillService.question(all), services: all)
            ]
        }
        if !opensAll { item.needs[0].isNeeded = true }
        return item
    }
}

/// How a skill reaches one of the things it works with, for one message.
public struct SkillRoute: Identifiable, Hashable, Sendable {
    public enum Way: Hashable, Sendable {
        /// By the id the person's connector has.
        case connector(String)
        case page
        /// Nothing leads there, so the skill goes on without it and says so.
        case missing
        /// The person left it out of this message.
        case off
    }

    public var need: SkillNeed
    /// Nil when the person has none for it.
    public var service: SkillService?
    public var way: Way
    /// Already open. A connector gets one along only when the person has it in view or added it.
    public var tab: TabID?

    public var id: String { need.id }
    public var name: String { service?.name ?? need.title }
    public var isUsed: Bool { way != .missing && way != .off }
}

extension [SkillRoute] {
    public var tabs: [TabID] { compactMap { $0.isUsed ? $0.tab : nil } }

    /// The first page is opened when nothing else leads anywhere. AI opens the others.
    public var opens: URL? {
        guard tabs.isEmpty, !contains(where: { if case .connector = $0.way { true } else { false } }) else { return nil }
        return first { $0.way == .page }?.service?.start
    }
}

extension SkillPlace {
    /// For a skill that names connectors or roles. A connector that is ready counts before the page of the same service.
    static func routes(_ skill: SkillItem, _ known: Known) -> SkillPlace {
        var routes: [SkillRoute] = []
        for need in skill.needs {
            if known.off.contains(need.id) {
                routes.append(SkillRoute(need: need, way: .off))
                continue
            }
            if need.isRole, let choice = known.roles[need.id] {
                // None is an answer too.
                routes.append(route(need, need.services.first { $0.id == choice }, known))
                continue
            }
            let within = need.services.filter { route(need, $0, known).isUsed }
            guard within.count > 1 else {
                routes.append(route(need, within.first ?? (need.services.count == 1 ? need.services[0] : nil), known))
                continue
            }
            guard let service = pick(within, known) else { return .asks(need) }
            routes.append(route(need, service, known))
        }
        let gone = routes.filter { $0.need.isNeeded && !$0.isUsed }
        if !gone.isEmpty { return .missing(gone.map(\.name)) }
        if !routes.contains(where: \.isUsed) { return .missing(routes.map(\.name)) }
        return .uses(routes)
    }

    /// What the person chose for this message, has in view, added, is signed in to, has open, chose before, visited last.
    private static func pick(_ services: [SkillService], _ known: Known) -> SkillService? {
        let at = { (id: TabID?) in
            known.tabs.first { $0.id == id }.flatMap { tab in services.first { $0.has(tab.url) } }
        }
        switch known.chosen {
        case .tab(let id): if let service = at(id) { return service }
        case .opens(let url): if let service = services.first(where: { $0.start == url }) { return service }
        default: break
        }
        if let service = at(known.inView) ?? known.added.lazy.compactMap(at).first { return service }
        let ready = services.filter { $0.connector.flatMap { known.connectors[$0] } != nil }
        if ready.count == 1 { return ready[0] }
        if let open = known.tabs.lazy.compactMap({ at($0.id) }).first { return open }
        return (known.chosenBefore + known.visited).lazy.compactMap { id in services.first { $0.id == id } }.first
    }

    private static func route(_ need: SkillNeed, _ service: SkillService?, _ known: Known) -> SkillRoute {
        var route = SkillRoute(need: need, service: service, way: .missing)
        guard let service else { return route }
        let open = known.tabs.filter { service.has($0.url) }.map(\.id)
        if case .tab(let id) = known.chosen, open.contains(id) {
            (route.way, route.tab) = (.page, id)
        } else if let connector = service.connector.flatMap({ known.connectors[$0] }) {
            route.way = .connector(connector)
            route.tab = open.first { $0 == known.inView } ?? open.first(where: known.added.contains)
        } else if let tab = open.first(where: { $0 == known.inView }) ?? open.first(where: known.added.contains) ?? open.first {
            (route.way, route.tab) = (.page, tab)
        } else if known.mayOpen, !service.sites.isEmpty {
            route.way = .page
        }
        return route
    }
}
