/// Which frames of other sites a kept picture may show.
public enum FrameCovers {
    public struct Frame: Sendable {
        var site: String
        var isPrivate: Bool
        /// The ways of the frames in it. An empty one is something that nobody can ask, such as a plugin.
        var inside: [String]

        /// - Parameter isPrivate: Something private is in it, or it did not answer.
        public init(site: String, isPrivate: Bool, inside: [String] = []) {
            (self.site, self.isPrivate, self.inside) = (site, isPrivate, inside)
        }
    }

    /// - Parameter frames: By the way from the page down to them, such as "0/2".
    /// - Returns: The ways of those with nothing private in them, in what stands inside them, or in another frame of the
    ///   same site.
    public static func open(_ frames: [String: Frame]) -> Set<String> {
        var closed = Set(frames.filter(\.value.isPrivate).keys)
        while true {
            let sites = Set(closed.compactMap { frames[$0].map { family($0.site) } })
            let more = frames.filter { way, frame in
                // One without an address can belong to anybody.
                !closed.contains(way)
                    && (sites.contains(family(frame.site)) || !sites.isEmpty && frame.site.isEmpty
                        || frame.inside.contains { frames[$0] == nil || closed.contains($0) }
                        || closed.contains { $0.hasPrefix(way + "/") })
            }
            if more.isEmpty { return Set(frames.keys).subtracting(closed) }
            closed.formUnion(more.keys)
        }
    }

    /// "pay.example.com" and "card.example.com" are one. Two that only share an ending such as "co.uk" are taken for one
    /// too, which covers more and never less.
    static func family(_ host: String) -> String { host.lowercased().split(separator: ".").suffix(2).joined(separator: ".") }
}
