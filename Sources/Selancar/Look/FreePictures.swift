import Foundation
import SelancarCore
import SelancarEngine

/// Asks Wikimedia Commons, after the person chose it. No cookies and nothing about the person goes along.
nonisolated enum FreePictures {
    enum Problem: Error {
        case nothing, notReachable

        var words: String {
            switch self {
            case .nothing: "No free picture was found for this. Say it in other words."
            case .notReachable: "Wikimedia Commons did not answer. Try again later."
            }
        }
    }

    static func search(_ words: String, isWide: Bool, through proxy: EngineProxy?) async throws -> [FreePicture] {
        guard let address = FreePicture.search(words) else { throw Problem.nothing }
        return FreePicture.read(try await fetch(address, most: 4_000_000, through: proxy), isWide: isWide)
    }

    static func load(_ picture: FreePicture, through proxy: EngineProxy?) async throws -> Data {
        try await fetch(picture.file, most: 60_000_000, through: proxy)
    }

    private static func fetch(_ address: URL, most: Int, through proxy: EngineProxy?) async throws -> Data {
        let settings = URLSessionConfiguration.ephemeral
        settings.proxyConfigurations = proxy.map { [$0.configuration] } ?? []
        settings.httpCookieStorage = nil
        settings.httpShouldSetCookies = false
        settings.urlCredentialStorage = nil
        settings.urlCache = nil
        settings.timeoutIntervalForRequest = 30
        settings.timeoutIntervalForResource = 120
        // Their rules ask every program for its name and a page about it.
        settings.httpAdditionalHeaders = ["User-Agent": "Selancar (https://selancar.akalstack.com/)", "Accept-Language": "en"]
        let session = URLSession(configuration: settings, delegate: SameHost(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (file, response) = try await session.download(from: address)
            defer { try? FileManager.default.removeItem(at: file) }
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? .max
            guard (response as? HTTPURLResponse)?.statusCode == 200, size <= most else { throw Problem.notReachable }
            return try Data(contentsOf: file)
        } catch is CancellationError {
            throw CancellationError()
        } catch { throw Problem.notReachable }
    }
}
