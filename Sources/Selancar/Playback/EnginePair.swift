import AppKit
import SelancarEngine

/// Our own engine, and beside it the one that belongs to the system, for sites that only play there. Everybody else sees
/// one engine: a tab only knows its page, and what is cleared is cleared in both.
///
/// The second one is made when the first page needs it. Its data is on the disk from before, though, so clearing makes it.
final class EnginePair: BrowserEngine {
    let main: any BrowserEngine
    private let makeSystem: () -> any BrowserEngine
    private var madeSystem: (any BrowserEngine)?
    private var proxy: EngineProxy?
    private var windows: [ObjectIdentifier: () -> NSWindow?] = [:]

    init(main: any BrowserEngine, system: @escaping () -> any BrowserEngine) {
        self.main = main
        makeSystem = system
    }

    private var system: any BrowserEngine {
        if let madeSystem { return madeSystem }
        let engine = makeSystem()
        madeSystem = engine
        engine.delegate = main.delegate
        // Before its first page.
        engine.setProxy(proxy) {}
        for window in windows.values { if let window = window() { engine.attach(to: window) } }
        return engine
    }

    func makeProtectedPage() -> any PageEngine { system.makePage() }
    func engine(of page: any PageEngine) -> any BrowserEngine { page.playsProtected ? system : main }

    var delegate: (any BrowserEngineDelegate)? {
        get { main.delegate }
        set {
            main.delegate = newValue
            madeSystem?.delegate = newValue
        }
    }

    // MARK: Both

    func clearData(since time: Date?) async {
        await main.clearData(since: time)
        await system.clearData(since: time)
    }

    func clearData(ofSite site: String) async {
        await main.clearData(ofSite: site)
        await system.clearData(ofSite: site)
    }

    /// The wider of the two, because that is what the person has to know.
    func reach(ofSite site: String) async -> String? {
        let reaches = [await main.reach(ofSite: site), await system.reach(ofSite: site)]
        return reaches.compactMap(\.self).min { $0.count < $1.count }
    }

    func deleteProfile() async {
        await main.deleteProfile()
        await system.deleteProfile()
    }

    /// Each engine only hears about its own pages. For the other ones there is nothing in it.
    func arrange(_ pages: [any PageEngine], pinnedCount: Int, active: (any PageEngine)?, in window: NSWindow) {
        func tell(_ engine: any BrowserEngine, _ isMine: (any PageEngine) -> Bool) {
            engine.arrange(
                pages.filter(isMine), pinnedCount: pages.prefix(pinnedCount).filter(isMine).count,
                active: active.flatMap { isMine($0) ? $0 : nil }, in: window)
        }
        tell(main) { !$0.playsProtected }
        if let madeSystem { tell(madeSystem) { $0.playsProtected } }
    }

    /// Only for extensions, and those live in the first engine.
    func setGroups(_ groups: [EngineTabGroup], in window: NSWindow) {
        main.setGroups(
            groups.map {
                var group = $0
                group.pages.removeAll(where: \.playsProtected)
                return group
            }, in: window)
    }

    func attach(to window: NSWindow) {
        windows[ObjectIdentifier(window)] = { [weak window] in window }
        main.attach(to: window)
        madeSystem?.attach(to: window)
    }

    func detach(from window: NSWindow) {
        windows[ObjectIdentifier(window)] = nil
        main.detach(from: window)
        madeSystem?.detach(from: window)
    }

    func setProxy(_ proxy: EngineProxy?, done: @escaping () -> Void) {
        self.proxy = proxy
        guard let madeSystem else { return main.setProxy(proxy, done: done) }
        main.setProxy(proxy) { madeSystem.setProxy(proxy, done: done) }
    }

    func text(of url: URL, limit: Int) async -> Data? { await main.text(of: url, limit: limit) }

    func setDownloads(folder: URL, asksWhere: Bool) {
        main.setDownloads(folder: folder, asksWhere: asksWhere)
        madeSystem?.setDownloads(folder: folder, asksWhere: asksWhere)
    }

    func recordWork(_ isOn: Bool) { main.recordWork(isOn) }
    func recordedWork() -> [EngineWork] { main.recordedWork() }
    func quit() { main.quit() }

    // MARK: Ours alone

    var extensions: (any ExtensionEngine)? { main.extensions }
    var passwords: (any PasswordEngine)? { main.passwords }
    var forms: (any FormEngine)? { main.forms }
    var blocking: (any BlockingEngine)? { main.blocking }
    func makePage() -> any PageEngine { main.makePage() }
    func sibling(folder: String) -> (any BrowserEngine)? { main.sibling(folder: folder) }
    func privateSibling() -> (any BrowserEngine)? { main.privateSibling() }
    var hasMemorySaver: Bool { main.hasMemorySaver }
    func setMemorySaver(_ level: MemorySaver) { main.setMemorySaver(level) }
    var keepsZoom: Bool { main.keepsZoom }
    func setZoom(_ zoom: Double, ofHost host: String) { main.setZoom(zoom, ofHost: host) }
    var keepsPermissions: Bool { main.keepsPermissions }
    func permissions() async -> [String: [PagePermission: Bool]] { await main.permissions() }
    func setPermission(_ isAllowed: Bool?, _ permission: PagePermission, for site: String) {
        main.setPermission(isAllowed, permission, for: site)
    }
    var permissionsChanged: () -> Void {
        get { main.permissionsChanged }
        set { main.permissionsChanged = newValue }
    }
    func devices() async -> PageDevices? { await main.devices() }
    func chooseDevice(_ id: String) { main.chooseDevice(id) }
    func chooseDevice(_ id: String, _ kind: PageDeviceKind, for site: String) { main.chooseDevice(id, kind, for: site) }
    var choices: (any EngineChoices)? { main.choices }
    func setAwakeSites(_ sites: [String]) { main.setAwakeSites(sites) }
    func forgetDownloads(_ downloads: DeletedVisits) { main.forgetDownloads(downloads) }
    func deleteVisits(_ visits: DeletedVisits) { main.deleteVisits(visits) }
}
