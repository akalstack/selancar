import Foundation
import SelancarAI
import SelancarCore

/// The packages of a profile: what was set up, and which service the person has for each role. Kept only on this Mac.
@Observable
final class Packages {
    private(set) var shelf: PackageShelf
    /// Services that seem to be used, for roles without a choice. Never written down.
    var guess: [String: String] = [:]
    @ObservationIgnored private let file: SavedFile<PackageShelf>
    /// A private window reads it and keeps nothing.
    @ObservationIgnored private let keeps: Bool

    init(file url: URL? = nil, copying other: Packages? = nil) {
        file = SavedFile(url)
        keeps = other == nil
        let saved = url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(PackageShelf.self, from: $0) }
        shelf = other?.shelf ?? saved ?? PackageShelf()
    }

    func choose(_ service: String?, for role: String) { change { $0.choose(service, for: role) } }
    func start(_ skill: String) { change { $0.start(skill) } }

    @discardableResult
    func change<Result>(_ body: (inout PackageShelf) -> Result) -> Result {
        var new = shelf
        let result = body(&new)
        guard new != shelf else { return result }
        shelf = new
        if keeps { file.save(new) }
        return result
    }
}

extension ShellModel {
    func package(_ id: String) -> Package? {
        space.packages.shelf.own.first { $0.id == id } ?? skills?.package(id)
    }

    /// Those of the Gallery, and those the person brought.
    var allPackages: [Package] { (skills?.packages ?? []) + space.packages.shelf.own }

    /// The service the package uses for each of its parts: its own, and those chosen for its roles.
    func services(of package: Package) -> [SkillService] {
        guard let book = skills?.book else { return [] }
        let chosen = package.roles.compactMap { role in space.packages.shelf.roles[role] ?? guess[role] }
        return (package.services + chosen).reduce(into: []) { all, id in
            if let service = book[service: id], !all.contains(service) { all.append(service) }
        }
    }

    /// Everything the package has here: its skills, and the connectors of its services.
    func parts(of package: Package) -> [PackagePart] {
        package.skills.map(PackagePart.skill)
            + (ai.isOn(.connectors) ? services(of: package).compactMap(\.connector).map(PackagePart.connector) : [])
            + (ai.isOn(.connectors) ? package.connectors.map(PackagePart.connector) : [])
    }

    /// Parts that can be used in this profile now.
    func ready(_ parts: [PackagePart]) -> Set<PackagePart> {
        let connectors = readyConnectors
        return Set(
            parts.filter { part in
                switch part {
                case .skill(let id): skill(ofGallery: id).map { !$0.offIn.contains(profile.id) } == true
                case .connector(let id): connectors[id] != nil || center?.connectors.isReady(id) == true
                }
            })
    }

    /// Or one from elsewhere, by its own id.
    func skill(ofGallery id: String) -> Skill? { skills?.all.first { $0.galleryID == id } ?? skills?[id] }

    /// Also a connector that still waits for its sign-in.
    private func isHere(_ part: PackagePart) -> Bool {
        switch part {
        case .skill: !ready([part]).isEmpty
        case .connector(let id): connector(ofGallery: id) != nil
        }
    }

    func connector(ofGallery id: String) -> Connector? {
        guard case .connector(let address, _, _, _, _)? = skills?.gallery.first(where: { $0.id == id })?.what else {
            return center?.connectors[id]
        }
        return center?.connectors.at(address)
    }

    func state(of package: Package) -> PackageShelf.State {
        let parts = parts(of: package)
        return space.packages.shelf.state(of: package.id, all: parts, ready: ready(parts))
    }

    // MARK: What the person seems to use

    /// For roles nobody chose a service for yet. Only this Mac looks, and AI never hears of it.
    private var guess: [String: String] { space.packages.guess }

    /// A connector that is ready, a pinned site, a site visited last. Nothing in a private window.
    func guessServices(for package: Package) async {
        guard !space.isPrivate, let book = skills?.book else { return }
        let ready = readyConnectors, pinned = store.tabs.pinned.compactMap(\.url)
        for id in package.roles where space.packages.shelf.roles[id] == nil && space.packages.guess[id] == nil {
            let services = book[role: id]?.services.compactMap { book[service: $0] } ?? []
            var found =
                services.first { $0.connector.flatMap { ready[$0] } != nil }
                ?? services.first { service in pinned.contains { service.has($0) } }
            if found == nil {
                var last: Date?
                for service in services {
                    guard let visit = await space.library.history.lastVisit(on: service.sites) else { continue }
                    if last.map({ visit > $0 }) ?? true { (last, found) = (visit, service) }
                }
            }
            if let found { space.packages.guess[id] = found.id }
        }
    }

    /// For all packages and skills. When this one is set up already, the connector of the new service joins it.
    func choose(_ service: SkillService?, for role: String, in package: Package) {
        let before = Set(parts(of: package))
        space.packages.choose(service?.id, for: role)
        if let service { space.skillMemory.choose(service) }
        guard state(of: package) != .new else { return }
        let after = Set(parts(of: package))
        for part in before.subtracting(after) { want(part, false, in: package) }
        for part in after.subtracting(before) { want(part, true, in: package) }
    }

    func want(_ part: PackagePart, _ isWanted: Bool, in package: Package) {
        space.packages.change { $0.want(part, isWanted, in: package.id, isHere: isHere(part)) }
    }

    /// The switch of a skill on its page.
    func turn(_ part: PackagePart, _ isOn: Bool, in package: Package) async {
        want(part, isOn, in: package)
        guard case .skill(let id) = part, let skills else { return }
        if let skill = skill(ofGallery: id) {
            skills.set(skill.id, isOn: isOn, in: profile.id)
        } else if isOn, await !skills.addForPackage(id) {
            space.packages.change { $0.didNotAdd(part, to: package.id) }
            notify(Notice(text: skills.problem ?? say("It could not be added")))
        }
    }

    // MARK: Setting up

    /// Its skills first, which work by themselves. Then one sign-in after the other, and each can be skipped.
    func setUp(_ package: Package, wanted: Set<PackagePart>) async {
        guard let skills else { return }
        let parts = parts(of: package), here = Set(parts.filter(isHere))
        for role in package.roles where space.packages.shelf.roles[role] == nil {
            // What stood there when the person said yes counts from now on. Without any, the first skill asks.
            if let service = guess[role] { space.packages.choose(service, for: role) }
        }
        space.packages.change { $0.setUp(package.id, wanted: wanted, all: Set(parts), here: here) }
        for case .skill(let id) in parts where wanted.contains(.skill(id)) && !here.contains(.skill(id)) {
            if let skill = skill(ofGallery: id) {
                skills.set(skill.id, isOn: true, in: profile.id)
            } else if await !skills.addForPackage(id) {
                space.packages.change { $0.didNotAdd(.skill(id), to: package.id) }
                notify(Notice(text: skills.problem ?? say("A skill could not be added")))
            }
        }
        await signInOneByOne(package)
    }

    /// The next one begins when the last is done and the person is back at the page. A key is typed in its row.
    func signInOneByOne(_ package: Package) async {
        for connector in missingConnectors(of: package) where !needsKey(connector) {
            guard gallery?.address == .app(package.id), missingConnectors(of: package).contains(connector) else {
                continue
            }
            await signIn(connector, in: package)
            guard readyConnectors[connector] != nil else { return }
        }
    }

    /// The connectors that wait for the person, in the order of the page.
    func missingConnectors(of package: Package) -> [String] {
        let parts = parts(of: package)
        return space.packages.shelf.missing(in: package.id, all: parts, ready: ready(parts)).compactMap {
            if case .connector(let id) = $0 { id } else { nil }
        }
    }

    func needsKey(_ connector: String) -> Bool {
        guard case .connector(_, let signIn, _, _, _)? = skills?.gallery.first(where: { $0.id == connector })?.what else {
            return false
        }
        return signIn == .key
    }

    func signIn(_ connector: String, key: String = "", in package: Package) async {
        guard ai.isOn(.connectors), let connectors = center?.connectors,
            let item = skills?.gallery.first(where: { $0.id == connector }),
            case .connector(let address, _, _, _, _) = item.what
        else { return }
        space.packages.change { $0.unskip(.connector(connector), in: package.id) }
        if let known = connectors.at(address), key.isEmpty { return await connectors.goOn(known.id) }
        if let known = connectors.at(address) { connectors.remove(known.id) }
        if let problem = await connectors.connect(name: item.title, address: address, key: key) {
            space.packages.change { $0.didNotAdd(.connector(connector), to: package.id) }
            notify(Notice(text: problem))
        }
    }

    func skip(_ connector: String, in package: Package) {
        space.packages.change { $0.skip(.connector(connector), in: package.id) }
    }

    /// Neither what was there before it, nor what another package uses.
    func remove(_ package: Package) {
        let gone = space.packages.change { $0.remove(package.id) }
        let isAlone = (windows?.skillProfiles.count ?? 1) < 2
        for part in gone {
            switch part {
            case .skill(let id):
                guard let skill = skill(ofGallery: id) else { continue }
                // Skills are there for all profiles, and another one may use it.
                if isAlone { skills?.remove(skill.id) } else { skills?.set(skill.id, isOn: false, in: profile.id) }
            case .connector(let id): if let connector = connector(ofGallery: id) { center?.connectors.remove(connector.id) }
            }
        }
        notify(Notice(text: say("\(package.title) removed")))
    }

    /// What goes and what stays, before the person says yes.
    func wordsForRemoving(_ package: Package) -> String {
        let gone = space.packages.shelf.goes(with: package.id).count
        return gone == 0
            ? say("Its skills and apps stay, because you had them before or use them elsewhere.")
            : say(
                gone, "1 part goes with it. What you had before stays, and so does what another package uses.",
                "\(gone) parts go with it. What you had before stays, and so does what another package uses.")
    }
}

extension ShellModel {
    /// What the person read and ticked. It is marked as not reviewed for good.
    func add(_ found: FoundPackage, from source: String, without left: Set<Int>) async -> Bool {
        guard let skills else { return false }
        var package = Package(id: UUID().uuidString, title: found.title, line: found.description, skills: [])
        (package.source, package.maker) = (source, found.maker)
        var new: Set<PackagePart> = []
        for (index, draft) in found.skills.enumerated() where !left.contains(index) {
            guard let added = await skills.addRead(draft) else { return false }
            package.skills.append(added.id)
            new.insert(.skill(added.id))
        }
        if ai.isOn(.connectors), let connectors = center?.connectors {
            for (index, one) in found.connectors.enumerated() where !left.contains(found.skills.count + index) {
                guard case .web(let address, _) = one.place else { continue }
                if let known = connectors.at(address) {
                    package.connectors.append(known.id)
                } else if let id = try? await connectors.add(one) {
                    package.connectors.append(id)
                    new.insert(.connector(id))
                }
            }
        }
        space.packages.change { $0.add(package, new: new) }
        openGallery(.app(package.id))
        return true
    }
}

extension Skills {
    var packages: [Package] {
        discover.packages.map {
            Package(
                id: $0.id, title: $0.title, line: $0.line, isWork: $0.isWork, services: $0.services, roles: $0.roles,
                skills: $0.skills)
        }
    }

    func package(_ id: String) -> Package? { packages.first { $0.id == id } }
}
