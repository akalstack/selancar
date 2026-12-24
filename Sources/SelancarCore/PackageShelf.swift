import Foundation

/// Something a package brings: a skill of the Gallery or a connector, by its id there.
public enum PackagePart: Hashable, Codable, Sendable {
    case skill(String)
    case connector(String)
}

/// Skills and tools that are set up in one go, for one app or for a kind of work. It gives no permission by itself, and
/// holds nothing that its parts do not have.
public struct Package: Identifiable, Hashable, Sendable {
    public let id: String
    public var title: String
    public var line: String
    public var isWork: Bool
    /// Services it always works with, and roles the person chooses a service for.
    public var services: [String]
    public var roles: [String]
    public var skills: [String]

    public init(
        id: String, title: String, line: String, isWork: Bool = false, services: [String] = [], roles: [String] = [],
        skills: [String]
    ) {
        (self.id, self.title, self.line, self.isWork) = (id, title, line, isWork)
        (self.services, self.roles, self.skills) = (services, roles, skills)
    }
}

/// What the person set up in one profile. It only remembers: the core keeps the skills and the connectors themselves.
public struct PackageShelf: Codable, Equatable, Sendable {
    struct Kept: Codable, Equatable, Sendable {
        /// Those the person wants.
        var wanted: Set<PackagePart> = []
        /// Everything it had when the person last said yes, so a new part is noticed.
        var seen: Set<PackagePart> = []
        /// Those that were not there before. Only these go with it.
        var added: Set<PackagePart> = []
        /// Sign-ins the person does not want now.
        var skipped: Set<PackagePart> = []
    }

    public enum State: Equatable, Sendable {
        case new
        /// Something is missing, or was not signed in to.
        case unfinished
        /// It has new parts, and they wait for a yes.
        case update([PackagePart])
        case ready
    }

    private var packages: [String: Kept] = [:]
    /// The service for each role, for every package and skill. An empty one means none.
    public private(set) var roles: [String: String] = [:]
    /// Skills with several services that were started once. The first time, the person sees what they will use.
    public private(set) var started: Set<String> = []

    public init() {}

    public var ids: Set<String> { Set(packages.keys) }

    /// - Parameter service: Nil means none.
    public mutating func choose(_ service: String?, for role: String) { roles[role] = service ?? "" }

    public mutating func start(_ skill: String) { started.insert(skill) }

    // MARK: Setting up

    /// - Parameter here: What was there before.
    public mutating func setUp(_ id: String, wanted: Set<PackagePart>, all: Set<PackagePart>, here: Set<PackagePart>) {
        var kept = packages[id] ?? Kept()
        kept.wanted = wanted
        kept.seen.formUnion(all)
        kept.skipped.formIntersection(wanted)
        kept.added.formUnion(wanted.subtracting(here))
        packages[id] = kept
    }

    /// One that could not be added is not taken away later.
    public mutating func didNotAdd(_ part: PackagePart, to id: String) { packages[id]?.added.remove(part) }

    /// Another service was chosen for one of its roles.
    public mutating func want(_ part: PackagePart, _ isWanted: Bool, in id: String, isHere: Bool) {
        guard packages[id] != nil else { return }
        packages[id]?.seen.insert(part)
        if isWanted {
            packages[id]?.wanted.insert(part)
            packages[id]?.skipped.remove(part)
            if !isHere { packages[id]?.added.insert(part) }
        } else {
            packages[id]?.wanted.remove(part)
        }
    }

    public mutating func skip(_ part: PackagePart, in id: String) { packages[id]?.skipped.insert(part) }
    public mutating func unskip(_ part: PackagePart, in id: String) { packages[id]?.skipped.remove(part) }

    public func isSkipped(_ part: PackagePart, in id: String) -> Bool { packages[id]?.skipped.contains(part) == true }
    public func isWanted(_ part: PackagePart, in id: String) -> Bool? { packages[id]?.wanted.contains(part) }

    // MARK: How it is

    /// - Parameters:
    ///   - all: What it has now, with the services of its roles.
    ///   - ready: Parts that are here and can be used.
    public func state(of id: String, all: [PackagePart], ready: Set<PackagePart>) -> State {
        guard let kept = packages[id] else { return .new }
        let new = all.filter { !kept.seen.contains($0) && !ready.contains($0) }
        if !new.isEmpty { return .update(new) }
        return all.contains { kept.wanted.contains($0) && !ready.contains($0) && !kept.skipped.contains($0) }
            ? .unfinished : .ready
    }

    /// What it still waits for, in its order.
    public func missing(in id: String, all: [PackagePart], ready: Set<PackagePart>) -> [PackagePart] {
        guard let kept = packages[id] else { return [] }
        return all.filter { kept.wanted.contains($0) && !ready.contains($0) && !kept.skipped.contains($0) }
    }

    // MARK: Taking it away

    /// What goes with it: neither what was there before, nor what another package uses.
    public func goes(with id: String) -> Set<PackagePart> {
        guard let kept = packages[id] else { return [] }
        return kept.added.subtracting(packages.filter { $0.key != id }.values.flatMap(\.wanted))
    }

    /// What another package uses goes with that one from now on.
    public mutating func remove(_ id: String) -> Set<PackagePart> {
        let gone = goes(with: id)
        for part in packages.removeValue(forKey: id)?.added.subtracting(gone) ?? [] {
            if let other = packages.keys.sorted().first(where: { packages[$0]?.wanted.contains(part) == true }) {
                packages[other]?.added.insert(part)
            }
        }
        return gone
    }
}
