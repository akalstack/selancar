import Foundation

/// The Gallery is a page in a tab too, so each part of it has an address: "selancar:gallery/skills". Like Settings it has
/// no host, so nothing that is kept for sites can take it for one.
public enum GalleryAddress: Hashable, Sendable {
    public enum Part: String, CaseIterable, Sendable { case discover, packages, skills, connectors, macros, themes, added }

    case part(Part)
    /// A package: everything for one app, or for a kind of work.
    case app(String)
    /// An entry of the Gallery, the same before and after it is added.
    case item(String)
    /// One of the person's own that is not in the Gallery.
    case skill(String)
    case connector(String)
    case theme(String)

    private static let start = "selancar:gallery"

    public init?(_ url: URL?) {
        guard let text = url?.absoluteString, text.lowercased().hasPrefix(Self.start) else { return nil }
        let rest = text.dropFirst(Self.start.count)
        guard rest.isEmpty || rest.hasPrefix("/") else { return nil }
        let parts = rest.split(separator: "/", maxSplits: 1).map { String($0).removingPercentEncoding ?? String($0) }
        guard let first = parts.first else { self = .part(.discover); return }
        guard parts.count == 2, !parts[1].isEmpty else { self = .part(Part(rawValue: first.lowercased()) ?? .discover); return }
        switch first.lowercased() {
        case "app": self = .app(parts[1])
        case "item": self = .item(parts[1])
        case "skill": self = .skill(parts[1])
        case "connector": self = .connector(parts[1])
        case "theme": self = .theme(parts[1])
        default: self = .part(.discover)
        }
    }

    public var url: URL {
        let (name, id): (String, String?) =
            switch self {
            case .part(let part): (part.rawValue, nil)
            case .app(let id): ("app", id)
            case .item(let id): ("item", id)
            case .skill(let id): ("skill", id)
            case .connector(let id): ("connector", id)
            case .theme(let id): ("theme", id)
            }
        let end = id.map { "/" + ($0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "") } ?? ""
        return URL(string: "\(Self.start)/\(name)\(end)")!
    }
}

extension URL {
    public var isGallery: Bool { GalleryAddress(self) != nil }
    /// A page of Selancar itself. It is no website, needs little and never sleeps.
    public var isOwnPage: Bool { isSettings || isGallery }
}
