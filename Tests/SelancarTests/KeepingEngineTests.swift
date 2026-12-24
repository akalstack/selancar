import AppKit
import SelancarCore
import SelancarEngine
import Testing

@testable import Selancar

/// An engine that keeps the zoom, the list of visits and the sites that stay awake itself, as Chromium does.
private final class KeepingEngine: BrowserEngine {
    var pages: [ZoomedPage] = []
    var zooms: [String: Double] = [:]
    var awake: [[String]] = []
    var places: [Bool] = []
    var deleted: [DeletedVisits] = []
    var keepsZoom: Bool { true }
    var keepsPermissions: Bool { true }
    var permissionsChanged: () -> Void = {}
    var kept: [String: [PagePermission: Bool]] = [:]
    func permissions() async -> [String: [PagePermission: Bool]] { kept }
    func setPermission(_ isAllowed: Bool?, _ permission: PagePermission, for site: String) {
        kept[site, default: [:]][permission] = isAllowed
        permissionsChanged()
    }

    func makePage() -> any PageEngine {
        let page = ZoomedPage()
        pages.append(page)
        return page
    }
    func clearData(since time: Date?) async {}
    func clearData(ofSite site: String) async {}
    func setZoom(_ zoom: Double, ofHost host: String) { zooms[host] = zoom }
    func setAwakeSites(_ sites: [String]) { awake.append(sites) }
    func setDownloads(folder: URL, asksWhere: Bool) { places.append(asksWhere) }
    func deleteVisits(_ visits: DeletedVisits) { deleted.append(visits) }
}

private final class ZoomedPage: BlankPage {
    /// What was answered for a page that hangs.
    var answers: [String] = []
    override func waitLonger() { answers.append("wait") }
    override func end() { answers.append("end") }
    /// Every size the shell asked for.
    var asked: [Double] = []
    override var zoom: Double {
        get { asked.last ?? 1 }
        set { asked.append(newValue) }
    }
}

extension AppTests {
    @Suite struct KeepingEngineTests {
        private let engine = KeepingEngine()
        private let shell: ShellModel

        init() {
            let motion = MotionSettings()
            shell = ShellModel(store: BrowserStore(space: .temporary(engine: engine), motion: motion), motion: motion)
        }

        /// The zoom of the next site must not reach the page that is still shown.
        @Test func `opening a site leaves the zoom to an engine that keeps it`() throws {
            let id = shell.store.open(URL(string: "https://news.example/a")!, from: .keyboard)
            shell.store.load(URL(string: "https://other.example/")!, in: id)
            #expect(try #require(engine.pages.first).asked.isEmpty)
        }

        @Test func `zooming goes on from the size the engine has, and is kept only there`() throws {
            _ = shell.store.open(URL(string: "https://news.example/a")!, from: .keyboard)
            let page = try #require(engine.pages.first)
            page.asked = [1.5]
            shell.zoom(1)
            shell.zoom(0)
            #expect(page.asked == [1.5, 1.75, 1] && shell.space.sites.rules.zooms.isEmpty)
        }

        @Test func `a page that hangs says so while it is in view, and can wait or stop`() async throws {
            let first = shell.store.open(URL(string: "https://slow.example/")!, from: .keyboard)
            let page = try #require(engine.pages.first)
            page.state.isHanging = true
            shell.store.pageDidChange(page)
            try await until("the notice") { shell.notice?.kind == "hanging" }
            _ = shell.store.open(URL(string: "https://other.example/")!, from: .keyboard)
            #expect(shell.notice == nil, "the other tab is fine")
            shell.store.select(first, from: .keyboard)
            try #require(shell.notice?.other).run()
            try #require(shell.notice?.action).run()
            #expect(page.answers == ["wait", "end"])
            page.state.isHanging = false
            shell.store.pageDidChange(page)
            try await until("the notice to go") { shell.notice == nil }
        }

        @Test func `a page that sees the person has a mark, the screen before the camera`() async throws {
            _ = shell.store.open(URL(string: "https://meet.example/")!, from: .keyboard)
            let page = try #require(engine.pages.first)
            (page.state.usesMicrophone, page.state.usesCamera) = (true, true)
            shell.store.pageDidChange(page)
            try await until("the camera") { shell.store.activePage?.use == .camera }
            page.state.sharesScreen = true
            shell.store.pageDidChange(page)
            try await until("the screen") { shell.store.activePage?.use == .screen }
        }

        @Test func `answers to sites are kept by the engine only, and shown from there`() async throws {
            let id = shell.store.open(URL(string: "https://meet.example/")!, from: .keyboard)
            let page = try #require(engine.pages.first), site = URL(string: "https://meet.example/")!
            let answer = Task { await shell.store.page(page, asksFor: [.clipboard], site: site) }
            try await until("the question") { shell.question != nil }
            #expect(shell.question?.text.contains("read what you copied") == true)
            shell.answer(try #require(shell.question), true)
            #expect(await answer.value == true && engine.kept.isEmpty, "the page's own answer tells the engine")
            // As Chromium does after the yes.
            engine.setPermission(true, .clipboard, for: "https://meet.example")
            try await until("the answer") { shell.space.sites.permissions["https://meet.example"] == [.clipboard: true] }
            shell.space.sites.setPermission(nil, [.clipboard], for: "https://meet.example")
            #expect(shell.space.sites.permissions.isEmpty && engine.kept["https://meet.example"]?.isEmpty == true)
            #expect(shell.space.sites.rules.permissions.isEmpty, "never kept twice")
            shell.store.close(id, from: .keyboard)
        }

        @Test func `answers from before move into the engine once`() async throws {
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            var rules = SiteRules()
            rules.set(false, [.camera], for: "https://meet.example")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(rules).write(to: folder.appending(path: "sites.json"))
            for isFirst in [true, false] {
                let engine = KeepingEngine()
                let space = Space(profile: ProfileList().first, isPrivate: false, engine: engine, folder: folder)
                try await until("the engine to hear about awake sites") { !engine.awake.isEmpty }
                await space.flush()
                #expect(engine.kept == (isFirst ? ["https://meet.example": [.camera: false]] : [:]))
            }
        }

        @Test func `a private window takes nothing out of the engine of its profile`() async throws {
            let engine = KeepingEngine()
            let space = Space(profile: ProfileList().first, isPrivate: true, engine: engine, folder: nil)
            await space.library.deleteHistory(since: nil)
            #expect(engine.deleted.isEmpty && engine.awake.isEmpty)
        }

        @Test func `the engine hears which sites stay awake, and every change of it`() async throws {
            for _ in 0..<500 where engine.awake.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
            shell.space.sites.change { _ = $0.keepAwake("music.example") }
            shell.space.sites.change { _ = $0.changeZoom(of: URL(string: "https://a.example"), 1) }
            #expect(engine.awake == [[], ["music.example"]])
        }

        @Test func `the engine hears where files go, at the start and after a change`() {
            let asks = DownloadCenter.asksWhere
            DownloadCenter.asksWhere = !asks
            DownloadCenter.asksWhere = asks
            #expect(engine.places == [asks, !asks, asks])
        }

        @Test func `what is taken out of the history is taken out of the engine too`() async throws {
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            let engine = KeepingEngine()
            let space = Space(profile: ProfileList().first, isPrivate: false, engine: engine, folder: folder)
            let library = space.library, page = URL(string: "https://news.example/a")!
            _ = await library.add([HistoryEntry(url: page, title: "News", visits: 1, last: .now)])
            await library.deleteHistory(of: "news.example")
            await library.delete([page])
            await library.deleteHistory(since: nil)
            #expect(engine.deleted == [.pages([page]), .pages([page]), .since(nil)])
        }
    }
}
