import Foundation
import SelancarCore
import SwiftUI

/// Brings new bookmarks and history from Chrome once an hour, when the person turned that on. It only reads Chrome's
/// files. What was deleted here stays deleted.
@Observable
final class ChromeFollower {
    nonisolated struct Following: Codable, Equatable, Sendable {
        /// Someone's part of Chrome.
        var source: OtherBrowser.Profile
        /// Where it goes.
        var target: Profile.ID
        var cursor = ImportCursor()
        var last: Date?
    }

    static let browser = OtherBrowser.chrome
    private(set) var following: Following?
    private(set) var isUpdating = false
    /// macOS keeps Chrome's folder closed, also when it was open before. Only the person can open it.
    private(set) var isRefused = false
    @ObservationIgnored private let file = SavedFile<Following?>(AppFolders.root.appending(path: "chrome.json"))
    @ObservationIgnored private weak var center: WindowCenter?
    @ObservationIgnored private var loop: Task<Void, Never>?

    init(center: WindowCenter) { self.center = center }

    func start() {
        loop = Task { [weak self] in
            if let saved = await self?.file.load(), self?.following == nil { self?.following = saved }
            // The start belongs to the person's own tabs.
            try? await Task.sleep(for: .seconds(20))
            while !Task.isCancelled {
                // Nobody looks at bookmarks without a window. They come with the next hour that has one.
                if self?.center?.background.isActive == false { await self?.update() }
                try? await Task.sleep(for: .seconds(3600), tolerance: .seconds(300))
            }
        }
    }

    func follow(_ source: OtherBrowser.Profile, into target: Profile.ID) {
        following = Following(source: source, target: target)
        file.save(following)
        Task { await update() }
    }

    func stop() {
        following = nil
        file.save(nil)
    }

    func update() async {
        guard let now = following, let center, !isUpdating else { return }
        guard let profile = center.profiles[now.target] else { return stop() }
        isUpdating = true
        defer { isUpdating = false }
        // A closed folder looks empty, and must not count as an update.
        isRefused = await Importer.access(to: Self.browser) == .refused
        guard !isRefused else { return }
        let (data, cursor) = await Importer.read(Self.browser, now.source, [.bookmarks, .history], after: now.cursor)
        // Turned off, or changed to another one, in the meantime.
        guard following?.source == now.source, following?.target == now.target else { return }
        _ = await center.space(of: profile).take(data)
        following?.cursor = cursor
        following?.last = .now
        file.save(following)
    }

    func flush() async { await file.flush() }
}
