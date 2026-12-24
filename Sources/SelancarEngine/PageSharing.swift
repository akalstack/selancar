import CoreGraphics
import Foundation
import Observation

/// What a site can be shown.
public enum ShareKind: Int, CaseIterable, Sendable { case tab, window, screen }

/// A window or a screen.
public struct ShareSource: Equatable, Sendable, Codable, Identifiable {
    public let id: String
    public let name: String
    /// Of a window, as macOS counts them.
    public let number: String

    public init(id: String, name: String, number: String) { (self.id, self.name, self.number) = (id, name, number) }
}

/// A site wants to see something, and its page waits. Only the person answers, with something they chose themselves.
@Observable
public final class ShareQuestion {
    /// Who asks, as the engine names it. It can be a part of the page from somewhere else.
    public let site: String
    public let kinds: [ShareKind]
    /// The site can take the sound of a tab.
    public let takesSound: Bool
    /// And the one of a window or a screen.
    public let takesScreenSound: Bool
    public var sources: [ShareKind: [ShareSource]] = [:]
    /// How they look right now.
    public var pictures: [String: CGImage] = [:]
    /// The page is gone, or it has its answer.
    public private(set) var isOver = false

    @ObservationIgnored private let lists: (ShareKind) -> Void
    @ObservationIgnored private let answers: (Answer) -> Void
    public enum Answer {
        case no
        case source(ShareSource, sound: Bool)
        case tab(any PageEngine, sound: Bool)
    }

    public init(
        site: String, kinds: [ShareKind], takesSound: Bool, takesScreenSound: Bool,
        list: @escaping (ShareKind) -> Void, answer: @escaping (Answer) -> Void
    ) {
        (self.site, self.kinds, self.takesSound, self.takesScreenSound) = (site, kinds, takesSound, takesScreenSound)
        (lists, answers) = (list, answer)
    }

    /// Begins to look for windows or screens. macOS may ask for a permission then.
    public func list(_ kind: ShareKind) { if !isOver { lists(kind) } }

    public func answer(_ answer: Answer) {
        guard !isOver else { return }
        isOver = true
        answers(answer)
    }

    public func end() { isOver = true }
}

/// Something a site sees right now.
@Observable
public final class PageShare: Identifiable {
    public let id: UInt64
    public let kind: ShareKind
    /// The page that sees it.
    @ObservationIgnored public weak var page: (any PageEngine)?
    /// The page that is seen, when it is one.
    @ObservationIgnored public weak var tab: (any PageEngine)?
    public private(set) var isOver = false
    @ObservationIgnored private let stops: () -> Void

    public init(
        id: UInt64, kind: ShareKind, page: (any PageEngine)?, tab: (any PageEngine)?, stop: @escaping () -> Void
    ) {
        (self.id, self.kind, self.page, self.tab, stops) = (id, kind, page, tab, stop)
    }

    public func stop() { stops() }
    public func end() { isOver = true }
}
