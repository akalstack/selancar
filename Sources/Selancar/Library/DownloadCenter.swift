import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// The downloads of a profile. The engine brings the file, this decides where it goes and shows how far it is.
@Observable
final class DownloadCenter: PageDownloadDelegate {
    private(set) var list = Downloads()
    /// Something was downloaded in this run, so the button is there.
    private(set) var isUsed = false
    @ObservationIgnored let began = Signal()
    @ObservationIgnored let file: SavedFile<Downloads>
    @ObservationIgnored private var active: [ObjectIdentifier: (download: any PageDownload, id: UUID)] = [:]
    /// Names that were given out, but are not on the disk yet.
    @ObservationIgnored private var promised: Set<String> = []
    /// A private window can close while its file is still coming.
    @ObservationIgnored private static var busy: [ObjectIdentifier: DownloadCenter] = [:]
    /// What just ended, for a word at the bottom of the window.
    @ObservationIgnored let ended = Signal()
    @ObservationIgnored private(set) var last: Download?

    init(file: URL?) {
        self.file = SavedFile(file)
        Task {
            guard var saved = await self.file.load() else { return }
            saved.endAll()
            for download in list.all.reversed() { saved.add(download) }
            list = saved
        }
    }

    static var folder: URL {
        get {
            guard let path = Preferences.store.string(forKey: "downloadFolder"), FileManager.default.fileExists(atPath: path)
            else {
                return AppFolders.downloads
            }
            return URL(filePath: path, directoryHint: .isDirectory)
        }
        set { Preferences.store.set(newValue.path, forKey: "downloadFolder") }
    }

    static var asksWhere: Bool {
        get { Preferences.store.bool(forKey: "asksWhereToSave") }
        set { Preferences.store.set(newValue, forKey: "asksWhereToSave") }
    }

    private func change(_ body: (inout Downloads) -> Void) {
        body(&list)
        file.save(list)
    }

    // MARK: From the engine

    func begin(_ download: any PageDownload) {
        let entry = Download(name: download.source?.lastPathComponent ?? "Download", source: download.source)
        active[ObjectIdentifier(download)] = (download, entry.id)
        Self.busy[ObjectIdentifier(self)] = self
        isUsed = true
        download.delegate = self
        change { $0.add(entry) }
        began()
    }

    func download(_ download: any PageDownload, placeFor name: String) async -> URL? {
        guard let id = active[ObjectIdentifier(download)]?.id else { return nil }
        let folder = Self.folder
        let taken = await Self.names(in: folder)
        // Two files with the same name can arrive at once, so the name is taken without waiting in between.
        let free = Downloads.freeName(name) { taken.contains($0.lowercased()) || promised.contains($0.lowercased()) }
        promised.insert(free.lowercased())
        var place = folder.appending(path: free)
        if Self.asksWhere {
            let panel = NSSavePanel()
            panel.directoryURL = folder
            panel.nameFieldStringValue = free
            guard await panel.begin() == .OK, let chosen = panel.url else { return nil }
            place = chosen
            // The dialog asked whether to replace it.
            await Self.remove(chosen)
        }
        change {
            $0.update(id) {
                $0.name = place.lastPathComponent
                $0.file = place
            }
        }
        return place
    }

    func download(_ download: any PageDownload, didReceive received: Int64, of total: Int64?) {
        guard let id = active[ObjectIdentifier(download)]?.id, list[id]?.received != received || list[id]?.total != total else {
            return
        }
        // Not written each time: after a restart it is not running anyway.
        list.update(id) {
            $0.received = received
            $0.total = total
        }
    }

    func downloadDidEnd(_ download: any PageDownload, problem: String?) {
        guard let id = active.removeValue(forKey: ObjectIdentifier(download))?.id else { return }
        if active.isEmpty { Self.busy[ObjectIdentifier(self)] = nil }
        change {
            $0.update(id) { if $0.isRunning { $0.state = problem.map(Download.State.failed) ?? .done } }
        }
        guard let entry = list[id] else { return }
        promised.remove(entry.name.lowercased())
        // Half a file helps nobody, and looks like a whole one.
        if entry.state != .done, let file = entry.file { Task { await Self.remove(file) } }
        last = entry
        if entry.state == .done, let file = entry.file {
            // The Downloads folder in the Dock jumps.
            DistributedNotificationCenter.default().post(name: .init("com.apple.DownloadFileFinished"), object: file.path)
        }
        ended()
    }

    /// A file that was made here and not on the web.
    /// - Returns: Nil when it could not be written.
    func keep(_ data: Data, as name: String) async -> Download? {
        let folder = Self.folder
        let taken = await Self.names(in: folder)
        let free = Downloads.freeName(name) { taken.contains($0.lowercased()) || promised.contains($0.lowercased()) }
        promised.insert(free.lowercased())
        defer { promised.remove(free.lowercased()) }
        let place = folder.appending(path: free)
        guard await Self.write(data, to: place) else { return nil }
        var entry = Download(name: free, source: nil)
        (entry.file, entry.received, entry.total, entry.state) = (place, Int64(data.count), Int64(data.count), .done)
        isUsed = true
        change { $0.add(entry) }
        return entry
    }

    @concurrent private static func write(_ data: Data, to place: URL) async -> Bool {
        (try? data.write(to: place, options: .withoutOverwriting)) != nil
    }

    @concurrent private static func names(in folder: URL) async -> Set<String> {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The disk of a Mac usually takes "A" and "a" for the same.
        return Set(((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).map { $0.lowercased() })
    }

    @concurrent private static func remove(_ file: URL) async { try? FileManager.default.removeItem(at: file) }

    // MARK: From the person

    static var isBusy: Bool { !busy.isEmpty }

    func cancel(_ id: UUID) {
        change { $0.update(id) { if $0.isRunning { $0.state = .cancelled } } }
        active.values.first { $0.id == id }?.download.cancel()
    }

    func open(_ download: Download) {
        guard download.state == .done, let file = download.file else { return }
        if !NSWorkspace.shared.open(file) { show(download) }
    }

    func show(_ download: Download) {
        if let file = download.file { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    }

    func remove(_ ids: Set<UUID>) { change { $0.remove(ids) } }
    func clear(since start: Date? = nil) { change { $0.removeFinished(since: start) } }
}
