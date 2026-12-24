import Foundation
import SelancarCore

/// Selancar's list of players that need protected playback: the copy in the app, or a newer one from the repository. The
/// same file for everybody, so nobody learns which sites a person opens.
@Observable
final class PlaybackLists {
    static let shared = PlaybackLists(
        address: AppFolders.usesScratch ? nil : address, folder: AppFolders.usesScratch ? nil : AppFolders.root)

    /// The only place it ever comes from.
    static let address = URL(string: "https://raw.githubusercontent.com/akalstack/selancar/main/lists/protected-playback.json")!

    /// Where a person can suggest a site. The form holds its name and the system, and they send it themselves.
    static func form(for place: String) -> URL? {
        var parts = URLComponents(string: "https://github.com/akalstack/selancar/issues/new")
        parts?.queryItems = [
            URLQueryItem(name: "template", value: "protected_site.yml"),
            URLQueryItem(name: "title", value: "Protected playback: \(place)"),
            URLQueryItem(name: "site", value: place), URLQueryItem(name: "system", value: "macOS"),
        ]
        return parts?.url
    }

    private(set) var list: PlaybackList
    @ObservationIgnored private let address: URL?
    @ObservationIgnored private let file: URL?

    /// - Parameters:
    ///   - address: Nil never looks.
    ///   - folder: For the newer copy. Nil keeps none.
    init(address: URL?, folder: URL?, bundled: Data? = PlaybackLists.bundled) {
        self.address = address
        file = folder?.appending(path: "protected-playback.json")
        list = bundled.flatMap { try? PlaybackList($0) } ?? PlaybackList()
        if let data = file.flatMap({ try? Data(contentsOf: $0) }) { take(data) }
    }

    nonisolated static var bundled: Data? {
        let name = "protected-playback"
        let inApp = Bundle.main.url(forResource: name, withExtension: "json")
        // Tests and a build without its app read the file itself.
        let inSources = URL(filePath: #filePath).appending(path: "../../../../lists/\(name).json").standardized
        return try? Data(contentsOf: inApp ?? inSources)
    }

    /// The newest one counts, wherever it came from.
    @discardableResult
    private func take(_ data: Data) -> Bool {
        guard let found = try? PlaybackList(data), found.number > list.number else { return false }
        list = found
        return true
    }

    // MARK: Newer ones

    static var isOn: Bool {
        get { Preferences.store.object(forKey: "updatesPlaybackList") as? Bool ?? true }
        set { Preferences.store.set(newValue, forKey: "updatesPlaybackList") }
    }

    /// As long as the app runs.
    func keepUpToDate() {
        guard address != nil else { return }
        Task(priority: .utility) {
            while true {
                await lookForNewer()
                try? await Task.sleep(for: .seconds(3_600), tolerance: .seconds(600))
            }
        }
    }

    /// At most once a day, also when it fails.
    func lookForNewer(now: Date = .now) async {
        guard let address, Self.isOn else { return }
        let last = Preferences.store.object(forKey: "playbackListLooked") as? Date
        if let last, now.timeIntervalSince(last) < 86_400, last <= now { return }
        Preferences.store.set(now, forKey: "playbackListLooked")
        guard let data = await Self.fetch(address), take(data), let file else { return }
        try? data.write(to: file, options: .atomic)
    }

    /// Asks for the file and says nothing else: no cookies, no language, no version.
    private static func fetch(_ address: URL) async -> Data? {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpCookieStorage = nil
        settings.httpShouldSetCookies = false
        settings.urlCredentialStorage = nil
        settings.urlCache = nil
        settings.timeoutIntervalForRequest = 20
        settings.timeoutIntervalForResource = 40
        settings.httpAdditionalHeaders = ["User-Agent": "Selancar", "Accept-Language": "*", "Accept": "application/json"]
        let session = URLSession(configuration: settings, delegate: SameHost(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        guard let (bytes, response) = try? await session.bytes(from: address), (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count > PlaybackList.maximumSize { return nil }
            }
        } catch { return nil }
        return data
    }
}

/// Whoever answers cannot send us somewhere else.
private final class SameHost: NSObject, URLSessionTaskDelegate {
    // With a closure: the compiler of Xcode 27 crashes on the async one here.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        let first = task.originalRequest?.url, next = request.url
        let stays = next?.scheme == first?.scheme && next?.host() == first?.host() && next?.port == first?.port
        completionHandler(stays ? request : nil)
    }
}
