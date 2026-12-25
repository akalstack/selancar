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
    let look: ProfileLook
    let maker: ThemeMaker
    let sites: SiteSettings
    let sharing = Sharing()
    let search: SearchSettings
    let quickLinks: QuickLinks
    let skillMemory: SkillMemory
    let macros: Macros
    let packages: Packages
    let downloads: DownloadCenter
    let icons: IconShelf
    let passwords: Passwords
    let proxy: ProfileProxy
    let blocking: Blocking
    /// What its pinned sites say at a glance. A test puts one with made-up calendars here.
    @ObservationIgnored var glances: Glances
    let extensions: Extensions
    @ObservationIgnored let archive: PageArchive
    /// Nil when there is only one engine.
    let playback: Playback?

    /// - Parameters:
    ///   - folder: Nil keeps nothing on the disk.
    ///   - bookmarks: A private window shows the ones of its profile. It keeps no list of its own.
    ///   - passwords: The same.
    init(
        profile: Profile, isPrivate: Bool, engine: any BrowserEngine, folder: URL?, bookmarks: BookmarkShelf? = nil,
        passwords: Passwords? = nil, extensions: Extensions? = nil, downloads: DownloadCenter? = nil,
        playback: PlaybackChoices? = nil, search: SearchSettings? = nil, quickLinks: QuickLinks? = nil,
        skillMemory: SkillMemory? = nil, packages: Packages? = nil, macros: Macros? = nil, proxy: ProfileProxy? = nil,
        blocking: Blocking? = nil
    ) {
        self.profile = profile
        self.isPrivate = isPrivate
        self.engine = engine
        library = Library(folder: folder, bookmarks: bookmarks)
        look = ProfileLook(file: folder?.appending(path: "look.json"), isPrivate: isPrivate)
        maker = ThemeMaker(look)
        sites = SiteSettings(file: folder?.appending(path: "sites.json"))
        self.search = search ?? SearchSettings(file: folder?.appending(path: "search.json"))
        self.quickLinks = quickLinks ?? QuickLinks(file: folder?.appending(path: "quicklinks.json"))
        self.skillMemory = skillMemory ?? SkillMemory(file: folder?.appending(path: "skillplaces.json"))
        self.macros =
            macros ?? Macros(library: folder == nil ? MacroLibrary() : .shared, file: folder?.appending(path: "macros.json"))
        self.packages = packages ?? Packages(file: folder?.appending(path: "packages.json"))
        self.downloads = downloads ?? DownloadCenter(file: folder?.appending(path: "downloads.json"))
        icons = IconShelf(folder: folder?.appending(path: "Icons", directoryHint: .isDirectory))
        self.passwords =
            passwords
            ?? Passwords(
                engine: engine.passwords, file: folder?.appending(path: "passwords.json"), forAI: .of(profile, folder: folder))
        self.extensions = extensions ?? Extensions(engine: engine.extensions, file: folder?.appending(path: "extensions.json"))
        self.playback = (engine as? EnginePair).map {
            Playback(engines: $0, file: folder?.appending(path: "playback.json"), choices: playback)
        }
        self.proxy = proxy ?? .of(profile, folder: folder)
        self.proxy.lead(engine)
        self.blocking =
            blocking ?? Blocking(engine: engine.blocking, file: folder?.appending(path: "blocking.json"), isPrivate: isPrivate)
        glances = Glances(file: folder?.appending(path: "glance.json"), isPrivate: isPrivate)
        maker.proxy = { [proxy = self.proxy] in proxy.engineProxy }
        archive = PageArchive(folder: folder?.appending(path: "Pages", directoryHint: .isDirectory))
        sites.tellPermissions(engine, isPrivate: isPrivate)
        sites.tellDevices(engine)
        // Not for private windows: their engine can share these lists with the one of the profile.
        if !isPrivate {
            self.downloads.didForget = { [weak engine] in engine?.forgetDownloads($0) }
            sites.tell(engine)
            library.didDelete = { [weak engine, links = self.quickLinks, skills = self.skillMemory] in
                engine?.deleteVisits($0)
                links.forget($0)
                skills.forget($0)
            }
            library.didForget = { [links = self.quickLinks] site in links.change { $0.forget(site: site) } }
        }
        let place = { [weak engine] () -> Void in
            engine?.setDownloads(folder: DownloadCenter.folder, asksWhere: DownloadCenter.asksWhere)
        }
        DownloadCenter.placeChanged.listen(self, place)
        place()
        let choose = { [weak engine] () -> Void in PageChoices.tell(engine) }
        PageChoices.changed.listen(self, choose)
        choose()
    }

    /// - Parameter engine: Nil for the one of the system alone.
    static func make(
        _ profile: Profile, engine: (any BrowserEngine)? = nil, search: SearchChoice = SearchChoice()
    ) -> Space {
        // Tests must not leave data of sites behind.
        let storage: WebKitEngine.Storage =
            AppFolders.usesScratch && LaunchOptions.dataFolder == nil ? .memory : .profile(profile.id.value)
        // The same data in both cases, so nobody who used the engine of the system before has to sign in there again.
        let folder = AppFolders.profile(profile.id)
        return Space(
            profile: profile, isPrivate: false,
            engine: engine.map { EnginePair(main: $0) { WebKitEngine(storage) } } ?? WebKitEngine(storage),
            folder: folder, search: SearchSettings(file: folder.appending(path: "search.json"), beginning: search))
    }

    /// Nothing of it is written anywhere. Bookmarks are the ones of the profile, because saving one is on purpose.
    static func makePrivate(from space: Space) -> Space {
        let engine: any BrowserEngine =
            space.engine.privateSibling().map { EnginePair(main: $0) { WebKitEngine(.memory) } } ?? WebKitEngine(.memory)
        space.passwords.add(engine.passwords)
        return Space(
            profile: space.profile, isPrivate: true, engine: engine, folder: nil, bookmarks: space.library.shelf,
            passwords: space.passwords, extensions: space.extensions, playback: space.playback?.choices,
            search: space.search, quickLinks: QuickLinks(copying: space.quickLinks),
            skillMemory: SkillMemory(copying: space.skillMemory),
            packages: Packages(copying: space.packages), macros: Macros(copying: space.macros), proxy: space.proxy,
            blocking: space.blocking.ofPrivateWindow(engine.blocking))
    }

    /// For tests: in memory, with any engine. Own pictures need a folder.
    static func temporary(engine: any BrowserEngine, folder: URL? = nil) -> Space {
        Space(profile: ProfileList().first, isPrivate: false, engine: engine, folder: folder)
    }

    /// Returns once everything is on the disk.
    func flush() async {
        await library.shelf.file.flush()
        await sites.file.flush()
        await search.flush()
        await quickLinks.flush()
        await macros.library.flush()
        await macros.flush()
        await look.flush()
        await downloads.file.flush()
        await passwords.file.flush()
        await extensions.file.flush()
        await playback?.file.flush()
    }

    // MARK: Clearing

    enum Clearing: CaseIterable, Identifiable {
        case history, siteData, downloads
        var id: Self { self }

        var title: String {
            switch self {
            case .history: say("History")
            case .siteData: say("Cookies and site data")
            case .downloads: say("List of downloads")
            }
        }
    }

    func clear(_ kinds: Set<Clearing>, _ range: HistoryRange) async {
        let start = range.start()
        if kinds.contains(.history) {
            await library.deleteHistory(since: start)
            if range == .all { await icons.removeAll() }
            macros.habits = MacroHabits()
        }
        if kinds.contains(.siteData) { await engine.clearData(since: start) }
        if kinds.contains(.downloads) { downloads.clear(since: start) }
    }
}

/// Choices for single sites, kept with the profile.
@Observable
final class SiteSettings {
    private(set) var rules = SiteRules()
    /// What sites may use, by "https://meet.example". From the engine, when it remembers the answers itself.
    var permissions: [String: [SitePermission: Bool]] { known ?? rules.permissions }
    /// A copy to look at, and never written to the disk. Nil when the engine does not remember them.
    private var known: [String: [SitePermission: Bool]]?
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

    /// Which camera, microphone and speaker single sites get. A private window begins without any.
    func tellDevices(_ engine: any BrowserEngine) {
        chooser = engine
        Task {
            await reading?.value
            for (site, all) in rules.devices {
                for (kind, device) in all { engine.chooseDevice(device.id, kind.known, for: site) }
            }
        }
    }
    @ObservationIgnored private weak var chooser: (any BrowserEngine)?

    func choose(_ device: SiteDevice?, _ kind: SiteDevice.Kind, for site: String) {
        guard rules.devices[site]?[kind] != device else { return }
        change { $0.choose(device, kind, for: site) }
        chooser?.chooseDevice(device?.id ?? "", kind.known, for: site)
    }

    /// Also for a private window, whose answers are gone with it.
    func tellPermissions(_ engine: any BrowserEngine, isPrivate: Bool) {
        guard engine.keepsPermissions else { return }
        keeper = engine
        known = [:]
        engine.permissionsChanged = { [weak self] in self?.look() }
        Task {
            await reading?.value
            if !isPrivate {
                let old = rules.takePermissions()
                for (site, answers) in old { for (kind, isAllowed) in answers { send(isAllowed, kind, site) } }
                if !old.isEmpty { file.save(rules) }
            }
            look()
        }
    }
    /// The engine that remembers what sites may use.
    @ObservationIgnored private weak var keeper: (any BrowserEngine)?
    @ObservationIgnored private var looking: Task<Void, Never>?

    /// Several changes come together.
    private func look() {
        guard looking == nil else { return }
        looking = Task { [weak self] in
            // Set back first: a change from now on needs another look.
            self?.looking = nil
            guard let found = await self?.keeper?.permissions() else { return }
            self?.known = found.mapValues { answers in
                Dictionary(
                    answers.compactMap { kind, isAllowed in SitePermission(rawValue: kind.rawValue).map { ($0, isAllowed) } },
                    uniquingKeysWith: { first, _ in first })
            }
        }
    }

    private func send(_ isAllowed: Bool?, _ kind: SitePermission, _ site: String) {
        if let kind = PagePermission(rawValue: kind.rawValue) { keeper?.setPermission(isAllowed, kind, for: site) }
    }

    /// - Parameter isAllowed: Nil asks again next time.
    func setPermission(_ isAllowed: Bool?, _ kinds: [SitePermission], for site: String) {
        guard known != nil else { return change { $0.set(isAllowed, kinds, for: site) } }
        for kind in kinds {
            known?[site, default: [:]][kind] = isAllowed
            send(isAllowed, kind, site)
        }
        if known?[site]?.isEmpty == true { known?[site] = nil }
    }

    /// What the person said to a page. An engine that remembers it hears it with the answer.
    /// - Parameter byEngine: The page is of the engine that remembers it.
    func remember(_ isAllowed: Bool, _ kinds: [SitePermission], for site: String, byEngine: Bool = true) {
        if known == nil || !byEngine { setPermission(isAllowed, kinds, for: site) }
    }

    /// Nil when it has to be asked. An engine that remembers asks only then.
    func answer(_ site: String, _ kinds: [SitePermission], byEngine: Bool = true) -> Bool? {
        known == nil || !byEngine ? SiteRules.answer(permissions[site], kinds) : nil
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
