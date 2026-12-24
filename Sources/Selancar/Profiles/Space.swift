import AppKit
import SelancarCore
import SelancarEngine
import SelancarWebKit
import SwiftUI

/// Everything that belongs to one profile, or to one private window: the engine with the data of its sites, history,
/// bookmarks, downloads and choices for sites. Windows of the same profile share it.
@Observable
final class Space {
    /// The profile a private window was opened from.
    var profile: Profile
    let isPrivate: Bool
    @ObservationIgnored let engine: any BrowserEngine
    let library: Library
    let sites: SiteSettings
    let downloads: DownloadCenter
    let icons: IconShelf
    let passwords: Passwords
    let extensions: Extensions
    @ObservationIgnored let archive: PageArchive

    /// - Parameters:
    ///   - folder: Nil keeps nothing on the disk.
    ///   - bookmarks: A private window shows the ones of its profile. It keeps no list of its own.
    ///   - passwords: The same.
    init(
        profile: Profile, isPrivate: Bool, engine: any BrowserEngine, folder: URL?, bookmarks: BookmarkShelf? = nil,
        passwords: Passwords? = nil, extensions: Extensions? = nil, downloads: DownloadCenter? = nil
    ) {
        self.profile = profile
        self.isPrivate = isPrivate
        self.engine = engine
        library = Library(folder: folder, bookmarks: bookmarks)
        sites = SiteSettings(file: folder?.appending(path: "sites.json"))
        self.downloads = downloads ?? DownloadCenter(file: folder?.appending(path: "downloads.json"))
        icons = IconShelf(folder: folder?.appending(path: "Icons", directoryHint: .isDirectory))
        self.passwords = passwords ?? Passwords(engine: engine.passwords, file: folder?.appending(path: "passwords.json"))
        self.extensions = extensions ?? Extensions(engine: engine.extensions, file: folder?.appending(path: "extensions.json"))
        archive = PageArchive(folder: folder?.appending(path: "Pages", directoryHint: .isDirectory))
        // Not for private windows: their engine can share these lists with the one of the profile.
        if !isPrivate {
            self.downloads.didForget = { [weak engine] in engine?.forgetDownloads($0) }
            sites.tell(engine)
            library.didDelete = { [weak engine] in engine?.deleteVisits($0) }
        }
        let place = { [weak engine] () -> Void in
            engine?.setDownloads(folder: DownloadCenter.folder, asksWhere: DownloadCenter.asksWhere)
        }
        DownloadCenter.placeChanged.listen(self, place)
        place()
    }

    /// - Parameter engine: Nil for WebKit.
    static func make(_ profile: Profile, engine: (any BrowserEngine)? = nil) -> Space {
        Space(
            profile: profile, isPrivate: false,
            // Tests must not leave data of sites behind.
            engine: engine
                ?? WebKitEngine(
                    AppFolders.usesScratch && LaunchOptions.dataFolder == nil ? .memory : .profile(profile.id.value)),
            folder: AppFolders.profile(profile.id))
    }

    /// Nothing of it is written anywhere. Bookmarks are the ones of the profile, because saving one is on purpose.
    static func makePrivate(from space: Space) -> Space {
        let engine = space.engine.privateSibling() ?? WebKitEngine(.memory)
        space.passwords.add(engine.passwords)
        return Space(
            profile: space.profile, isPrivate: true, engine: engine, folder: nil, bookmarks: space.library.shelf,
            passwords: space.passwords, extensions: space.extensions)
    }

    /// For tests: in memory, with any engine.
    static func temporary(engine: any BrowserEngine) -> Space {
        Space(profile: ProfileList().first, isPrivate: false, engine: engine, folder: nil)
    }

    /// Returns once everything is on the disk.
    func flush() async {
        await library.shelf.file.flush()
        await sites.file.flush()
        await downloads.file.flush()
        await passwords.file.flush()
        await extensions.file.flush()
    }

    // MARK: Clearing

    enum Clearing: String, CaseIterable, Identifiable {
        case history = "History", siteData = "Cookies and site data", downloads = "List of downloads"
        var id: Self { self }
    }

    func clear(_ kinds: Set<Clearing>, _ range: HistoryRange) async {
        let start = range.start()
        if kinds.contains(.history) {
            await library.deleteHistory(since: start)
            if range == .all { await icons.removeAll() }
        }
        if kinds.contains(.siteData) { await engine.clearData(since: start) }
        if kinds.contains(.downloads) { downloads.clear(since: start) }
    }
}

/// Choices for single sites, kept with the profile.
@Observable
final class SiteSettings {
    private(set) var rules = SiteRules()
    @ObservationIgnored let file: SavedFile<SiteRules>
    /// Changed before the file was read. Then the file is older.
    @ObservationIgnored private var isChanged = false

    init(file: URL?) {
        self.file = SavedFile(file)
        reading = Task {
            if let saved = await self.file.load(), !isChanged { rules = saved }
        }
    }
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private weak var engine: (any BrowserEngine)?

    /// Gives an engine what it decides itself, and from now on every change of it.
    func tell(_ engine: any BrowserEngine) {
        self.engine = engine
        Task {
            await reading?.value
            if engine.keepsZoom {
                let zooms = rules.takeZooms()
                for (host, zoom) in zooms { engine.setZoom(zoom, ofHost: host) }
                if !zooms.isEmpty { file.save(rules) }
            }
            engine.setAwakeSites(rules.awake)
        }
    }

    @discardableResult
    func change<Result>(_ body: (inout SiteRules) -> Result) -> Result {
        isChanged = true
        let awake = rules.awake
        let result = body(&rules)
        file.save(rules)
        if awake != rules.awake { engine?.setAwakeSites(rules.awake) }
        return result
    }
}

/// The icons of sites, for tabs that sleep, lists and the steps of a chat. Nothing is fetched for that.
@Observable
final class IconShelf {
    private var images: [String: NSImage] = [:]
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private let shelf: DataShelf

    init(folder: URL?) { shelf = DataShelf(folder: folder) }

    /// The one from the disk arrives a moment later.
    subscript(site: String) -> NSImage? {
        if let image = images[site] { return image }
        if asked.insert(site).inserted {
            Task { if let data = await shelf.data(site), images[site] == nil { images[site] = NSImage(data: data) } }
        }
        return nil
    }

    func keep(_ image: NSImage, for site: String) {
        guard images[site] !== image else { return }
        images[site] = image
        asked.insert(site)
        guard let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        Task { if let data = await Self.png(picture) { await shelf.keep(data, site) } }
    }

    /// From another browser. A site that was opened here keeps the icon it has.
    func add(_ data: [String: Data]) async {
        for (site, data) in data where images[site] == nil {
            await shelf.keep(data, site)
            if let image = NSImage(data: data) { images[site] = image }
        }
    }

    func removeAll() async {
        images = [:]
        await shelf.removeAll()
    }

    @concurrent private static func png(_ image: CGImage) async -> Data? {
        // Some sites have icons of 512 points. Nothing here shows more than 32.
        let side = min(64, max(image.width, image.height))
        guard
            let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }
}
