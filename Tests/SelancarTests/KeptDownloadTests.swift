import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// A file that the engine keeps, as Chromium does. It writes down what it was asked to do.
final class KeptDownload: PageDownload {
    let source: URL?
    let file: URL
    weak var delegate: (any PageDownloadDelegate)?
    var isKeptByEngine: Bool { true }
    private(set) var asked: [String] = []

    init(_ name: String) {
        source = URL(string: "https://tides.example/\(name)")
        file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appending(path: name)
    }
    func cancel() { asked.append("cancel") }
    func pause() { asked.append("pause") }
    func resume() { asked.append("resume") }
    func keep() { asked.append("keep") }

    func tell(_ phase: PageDownloadNews.Phase, received: Int64 = 0) {
        delegate?.download(self, didChange: PageDownloadNews(file: file, received: received, total: 100, phase: phase))
    }
}

extension AppTests {
    @Suite struct KeptDownloadTests {
        private let center = DownloadCenter(file: nil)
        private let download = KeptDownload("tides.dmg")
        private var entry: Download { get throws { try #require(center.list.all.first) } }

        init() { center.begin(download) }

        /// The whole point: nothing but `keep` may let it through, and only the button calls that.
        @Test func `a file that is held back cannot be opened, and nobody has said yes to it`() throws {
            var asks = 0
            center.asked.listen(download) { asks += 1 }
            download.tell(.held(.harmful), received: 100)
            download.tell(.held(.harmful), received: 100)
            let held = try entry
            #expect(held.isRunning && held.danger == .harmful && center.list.held.map(\.id) == [held.id] && asks == 1)
            center.open(held)
            center.remove([held.id])
            center.clear()
            #expect(download.asked.isEmpty && center.list.all.map(\.id) == [held.id])
            center.cancel(held.id)
            download.tell(.cancelled)
            #expect(try download.asked == ["cancel"] && entry.state == .cancelled && center.list.held.isEmpty)
        }

        @Test func `a yes keeps it`() throws {
            download.tell(.held(.unusual), received: 100)
            center.keep(try entry.id)
            download.tell(.running, received: 100)
            download.tell(.done, received: 100)
            #expect(try download.asked == ["keep"] && entry.state == .done && entry.danger == nil)
        }

        @Test func `it can wait, and go on after a failure`() throws {
            let id = try entry.id
            #expect(center.canPause(id))
            center.pause(id)
            download.tell(.paused, received: 40)
            #expect(try entry.isPaused && entry.detail.hasPrefix("Paused"))
            center.resume(id)
            download.tell(.running, received: 50)
            download.tell(.failed("No connection", canResume: true), received: 60)
            #expect(try !entry.isRunning && entry.canResume && entry.detail == "No connection")
            center.resume(id)
            download.tell(.running, received: 60)
            #expect(try entry.isRunning && !entry.canResume)
            download.tell(.done, received: 100)
            #expect(try download.asked == ["pause", "resume", "resume"] && entry.state == .done)
        }

        @Test func `taking a failed one out of the list also takes away what has arrived`() throws {
            var forgotten: [DeletedVisits] = []
            center.didForget = { forgotten.append($0) }
            download.tell(.failed("No connection", canResume: true))
            center.remove([try entry.id])
            #expect(download.asked == ["cancel"] && center.list.all.isEmpty)
            #expect(forgotten == [.pages([try #require(download.source)])])
        }

        /// The engine already puts it under a free name. What lies there from before is not ours to delete.
        @Test func `a failure leaves the file alone that was there before`() async throws {
            let folder = download.file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            try Data("old".utf8).write(to: download.file)
            download.tell(.running)
            download.tell(.failed("No connection", canResume: false))
            for _ in 0..<20 { await Task.yield() }
            #expect(try Data(contentsOf: download.file) == Data("old".utf8))
        }
    }
}
