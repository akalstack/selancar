import AppKit
import Foundation

/// Everything the shell knows about a page. The engine sends a new value on every change.
public struct PageState {
    public enum Failure: Equatable {
        case couldNotLoad(URL?, reason: String)
        /// Stopped before it was shown. Only the person can go past it.
        case stopped(URL?, PageWarning)
        case crashed
    }

    public var url: URL?
    public var title = ""
    public var isLoading = false
    /// 0 to 1.
    public var progress = 0.0
    public var canGoBack = false
    public var canGoForward = false
    public var favicon: NSImage?
    /// Where the icon came from. Some sites show news only by changing it.
    public var faviconURL: URL?
    public var failure: Failure?
    /// Unloaded from memory. It loads again when it is shown.
    public var isAsleep = false
    /// In bytes, while asleep.
    public var memorySaved: UInt64 = 0
    /// What it does right now, as far as the engine says so by itself.
    public var isPlaying = false
    public var usesCamera = false
    public var usesMicrophone = false
    public var sharesScreen = false
    /// It does not answer. `waitLonger` gives it time, `end` stops it.
    public var isHanging = false
    /// It wanted to play something protected, which its engine cannot do. It may only have looked whether that works.
    public var wantsProtection = false
    /// It wanted that right after the person pressed something.
    public var needsProtection = false
    /// What the server said about the page that is there now.
    public var answer = SiteAnswer()
    /// What it wanted to open on top of a click, and was held back, the last one last. Empty again when the page is left.
    public var held: [StoppedPage] = []
    /// An extension that controls it, or wants to again.
    public var driver: PageDriver?
    public var isDriven: Bool { driver?.state == .began }

    public init() {}
}

/// What a server says before any page: whether it lets the visit in, and how long to wait.
public struct SiteAnswer: Equatable, Sendable {
    /// Such as 200. 0 when it said nothing.
    public var status = 0
    /// In seconds.
    public var retryAfter: Double?
    /// How often the page heard "too many requests" for something it loaded by itself.
    public var refusedParts = 0

    public init(status: Int = 0, retryAfter: Double? = nil, refusedParts: Int = 0) {
        self.status = status
        self.retryAfter = retryAfter
        self.refusedParts = refusedParts
    }
}

/// A page that somebody else than the person wanted to open.
public struct StoppedPage: Equatable, Sendable {
    /// Nil for a window that would have got its address later.
    public let url: URL?
    /// False: the page itself wanted to go there.
    public let isWindow: Bool

    public init(url: URL?, isWindow: Bool) { (self.url, self.isWindow) = (url, isWindow) }
}

/// Why a page should be left alone, asked before a tab is put away.
public struct PageActivity: Equatable, Sendable {
    public var isPlayingMedia = false
    /// Uses the camera or the microphone.
    public var isCapturing = false
    public var hasUnsentText = false
    public var isBusy: Bool { isPlayingMedia || isCapturing || hasUnsentText }

    public init() {}
}

/// What a page may ask the person for.
public enum PagePermission: String, CaseIterable, Sendable {
    case camera, cameraMovement, microphone, location, notifications
    // Only Chromium asks for these.
    case clipboard, downloads, localNetwork, thisMac, screens, music, fonts, presence, pointer, keyboard, embedded
}

/// What a search in the page found.
public struct FindResult: Equatable, Sendable {
    public var isFound: Bool
    /// How often it is on the page. Nil when the engine does not count.
    public var count: Int?
    /// Which of them is marked, from 1. Nil when the engine does not know.
    public var current: Int?

    public init(isFound: Bool, count: Int? = nil, current: Int? = nil) {
        self.isFound = isFound
        self.count = count
        self.current = current
    }
}

/// Where a link opens.
public enum LinkPlacement: Sendable {
    case foreground, background
    /// In split view with the page the link is on.
    case beside
    /// Over the page the link is on, for a look at it.
    case peek
}

/// One web page. Nothing here may mention a type from a specific engine.
public protocol PageEngine: AnyObject {
    /// The view that shows the page. The shell decides its size and clips it.
    var view: NSView { get }
    var state: PageState { get }
    var delegate: (any PageEngineDelegate)? { get set }
    /// Asked first about every link that is dragged over the page.
    var linkCatcher: (any PageLinkCatcher)? { get set }

    func load(_ url: URL)
    func goBack()
    func goForward()
    func reload()
    /// Past the warning, after a press of the person. AI never gets here.
    func openAnyway()
    func stopLoading()
    /// Gives the page the keyboard.
    func focus()
    /// For a page that hangs.
    func waitLonger()
    /// Ends it like a crash. The rest goes on.
    func end()
    /// It is of the engine that belongs to the system, which has the system's way of playing protected video and music.
    var playsProtected: Bool { get }
    /// The engine has tools for people who build sites.
    var hasDeveloperTools: Bool { get }
    /// Does nothing on a page of the browser itself. Only the person gets here, never AI.
    func openTools(_ entry: ToolsEntry)
    /// Opens them when they are not.
    func placeTools(_ place: ToolsPlace)
    /// Their view while they stand beside the page.
    var tools: NSView? { get }
    /// Where the page itself is in `view`, from the upper left. All of it but for its tools.
    var contentPlace: CGRect { get }
    /// The text the page is made of, in a new tab.
    func showSource()
    /// Unloads a page that is not shown. Returns why the engine refused, or nil.
    func sleep() async -> String?

    /// The page as it looks now, or nil when it cannot be captured.
    func snapshot() async -> CGImage?
    /// The same, or only its upper part, as wide as the page. For the color it has there.
    func topEdge() async -> CGImage?
    /// Returns once the page has drawn itself at the size its view has now.
    func didRenderCurrentSize() async
    func activity() async -> PageActivity
    /// The color behind everything on the page. Shown where the page has not grown to yet. Nil when the engine cannot tell.
    var ground: NSColor? { get }

    /// It plays on without a sound. Holds for every address the page goes to.
    var isMuted: Bool { get set }
    /// 1 is the usual size.
    var zoom: Double { get set }
    /// Marks the next place with this text and scrolls there. After the last one it begins again.
    func find(_ text: String, forward: Bool) async -> FindResult
    /// Takes the mark away.
    func endFind()
    /// Shows the print dialog of macOS.
    func printPage()

    /// Where the page is: its history, how far it is scrolled, and what is typed in it, as far as the engine keeps that.
    /// Asked before a tab sleeps or Selancar quits.
    func savedState() -> Data?
    /// Loads the page again as it was. Used once, instead of `load`.
    func restore(_ state: Data, url: URL)
    /// What the page needs right now, in bytes. Nil when nobody can tell.
    func memoryUse() -> Int?
    /// How many requests for ads and trackers were blocked on the page that is open. Nil when the engine blocks none.
    func blockedCount() -> Int?
    /// The process that draws it. Pages of one site can share it. Nil while there is none.
    var process: Int32? { get }
    /// From its top to its end, also what is not in view. For the person alone.
    func wholePicture() async -> CGImage?
    /// Ends the page for good. The engine may free everything it holds.
    func close()
}

extension PageEngine {
    public var process: Int32? { nil }
    public func blockedCount() -> Int? { nil }
    public func wholePicture() async -> CGImage? { await snapshot() }
    public func topEdge() async -> CGImage? { await snapshot() }
    public var ground: NSColor? { nil }
    public var playsProtected: Bool { false }
    public func waitLonger() {}
    public func openAnyway() {}
    public func end() {}
    public var hasDeveloperTools: Bool { false }
    public func openTools(_ entry: ToolsEntry) {}
    public func placeTools(_ place: ToolsPlace) {}
    public var tools: NSView? { nil }
    public var contentPlace: CGRect { CGRect(origin: .zero, size: view.bounds.size) }
    /// From a point of the window, in the points of the page and from its upper left. Nil beside it.
    public func onPage(_ point: CGPoint) -> CGPoint? {
        let place = view.convert(point, from: nil)
        let down = CGPoint(x: place.x, y: view.isFlipped ? place.y : view.bounds.height - place.y)
        let page = contentPlace
        return page.contains(down) ? CGPoint(x: down.x - page.minX, y: down.y - page.minY) : nil
    }
    /// What a page says about itself, in `view`.
    public func inView(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: contentPlace.minX, dy: contentPlace.minY) }
    public func showSource() {}
    public func focus() { view.window?.makeFirstResponder(view) }
    public func sleep() async -> String? { "This engine cannot unload a page." }
}

public protocol PageEngineDelegate: AnyObject {
    func pageDidChange(_ page: any PageEngine)
    /// A link or script asked for a new window. The page already exists, because scripts may need
    /// the connection to the page that opened it.
    func page(_ page: any PageEngine, didOpen newPage: any PageEngine, placement: LinkPlacement)
    /// A page that was just reported with `didOpen` belongs into split view with the one that opened it.
    func page(_ page: any PageEngine, goesBeside newPage: any PageEngine)
    /// The person clicked an ordinary link. True opens it in a tab of its own, as if the site had asked for one.
    func page(_ page: any PageEngine, opensApart url: URL) -> Bool
    /// The person clicked a link. True opened it somewhere else, and the page stays. Never asked for a form, for an address a
    /// page goes to by itself, or where AI works.
    func page(_ page: any PageEngine, takesElsewhere url: URL) -> Bool
    /// The page goes to this address now, by a link, a script or a redirect. True opens it in another engine, in the same tab.
    func page(_ page: any PageEngine, changesEngineFor url: URL) async -> Bool
    /// Other places for a link, for the menu of a right click on it.
    func placesForLink(in page: any PageEngine) -> [(title: String, open: (URL) -> Void)]
    /// A script closed its own window, an extension closed the page, or a new page turned out to be only a download.
    func pageDidClose(_ page: any PageEngine)
    /// What Selancar adds to the menu of a right click on selected text.
    func menuForSelection(in page: any PageEngine) -> [NSMenuItem]
    /// The same where there is neither a link nor selected text.
    func menuForPage(_ page: any PageEngine) -> [NSMenuItem]
    /// The site wants something that needs a yes. The page waits for the answer.
    /// - Parameter site: Its scheme, host and port.
    /// - Returns: Nil when nobody answered. Then it is refused this time, and asked again the next.
    func page(_ page: any PageEngine, asksFor permissions: [PagePermission], site: URL) async -> Bool?
    func page(_ page: any PageEngine, didStart download: any PageDownload)
    /// An extension chose this page.
    func pageDidActivate(_ page: any PageEngine)
    /// An extension moved or pinned this page. The index counts all tabs, pinned ones first.
    func page(_ page: any PageEngine, didMoveTo index: Int, isPinned: Bool)
    func page(_ page: any PageEngine, _ event: PasswordEvent)
    /// What plays in it, or its cover, is another one now.
    func pageMediaDidChange(_ page: any PageEngine)
    /// A camera, microphone or speaker it was using is gone, and it goes on with another one.
    /// - Parameter now: Empty for the speaker of the system.
    func page(_ page: any PageEngine, lostDevice gone: String, usesNow now: String)
    /// The site wants to see a tab, a window or the screen. The question needs one answer.
    func page(_ page: any PageEngine, asksToSee question: ShareQuestion)
    /// It does from now on, until `share` is over.
    func page(_ page: any PageEngine, sees share: PageShare)
    /// One more page is in `held` of its state.
    func pageDidHold(_ page: any PageEngine)
}

extension PageEngineDelegate {
    /// A page without a tab has nobody to ask.
    public func page(_ page: any PageEngine, _ event: PasswordEvent) {}
    public func menuForPage(_ page: any PageEngine) -> [NSMenuItem] { [] }
    public func pageMediaDidChange(_ page: any PageEngine) {}
    public func page(_ page: any PageEngine, lostDevice gone: String, usesNow now: String) {}
    public func page(_ page: any PageEngine, asksToSee question: ShareQuestion) { question.answer(.no) }
    public func page(_ page: any PageEngine, sees share: PageShare) {}
    public func pageDidHold(_ page: any PageEngine) {}
}

/// A file on its way.
public protocol PageDownload: AnyObject {
    var source: URL? { get }
    var delegate: (any PageDownloadDelegate)? { get set }
    /// The engine puts the file where `setDownloads` said, and takes away what is left of one that failed. It tells
    /// everything with `didChange`, and can do what comes after `cancel`.
    var isKeptByEngine: Bool { get }
    func cancel()
    func pause()
    /// Goes on after a pause, or after a failure when the news said it can.
    func resume()
    /// The person has read the warning and wants a file that is held back. Never for anybody else, such as AI.
    func keep()
}

extension PageDownload {
    public var isKeptByEngine: Bool { false }
    public func pause() {}
    public func resume() {}
    public func keep() {}
}

/// Everything about a file that the engine keeps.
public struct PageDownloadNews: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case running, paused, done, cancelled
        case failed(String, canResume: Bool)
        /// Under another name, until the person says yes with `keep` or no with `cancel`.
        case held(Danger)
    }
    public enum Danger: String, Sendable {
        /// It can change the Mac, or few people have it.
        case unusual
        /// It came without encryption.
        case insecure
        /// It, or its site, is known to do harm.
        case harmful
    }
    /// Where it will be once it is done.
    public var file: URL
    public var received: Int64
    /// Nil when the site does not say.
    public var total: Int64?
    public var phase: Phase

    public init(file: URL, received: Int64 = 0, total: Int64? = nil, phase: Phase = .running) {
        (self.file, self.received, self.total, self.phase) = (file, received, total, phase)
    }
}

public protocol PageDownloadDelegate: AnyObject {
    /// - Returns: A file that does not exist yet, or nil to stop.
    func download(_ download: any PageDownload, placeFor name: String) async -> URL?
    /// - Parameter total: Nil when the site does not say.
    func download(_ download: any PageDownload, didReceive received: Int64, of total: Int64?)
    /// - Parameter problem: Nil when the file is complete.
    func downloadDidEnd(_ download: any PageDownload, problem: String?)
    /// Only from an engine that keeps the file, in place of the three others.
    func download(_ download: any PageDownload, didChange news: PageDownloadNews)
}

/// Takes a link that is held at the side of a page, before the page itself gets it.
public protocol PageLinkCatcher: AnyObject {
    /// - Parameter point: In the coordinates of the window.
    /// - Returns: False when the page should have it.
    func holdLink(_ url: URL, over page: any PageEngine, at point: NSPoint) -> Bool
    /// The link left the page, or was let go somewhere else.
    func releaseLink()
    /// - Returns: False when nothing was waiting for it.
    func dropLink() -> Bool
}

/// What a person may miss on a page, depending on its engine.
public enum EngineAbility: CaseIterable, Sendable {
    case askAI, extensions, passwords, passkeys
}

/// Keeps requests for ads and trackers from leaving, in the pages of one profile or its private windows.
public protocol BlockingEngine: AnyObject {
    /// For pages that open from now on, and before the first one.
    /// - Parameters:
    ///   - off: Sites where nothing is blocked, such as "news.example" with everything below it.
    ///   - opens: Sites that may open pages the person did not click, named the same way. Counts at once.
    func setBlocking(isOn: Bool, off: [String], opens: [String])
    /// The rules, for all profiles. The ones from before count until these are ready, also after a restart.
    /// - Parameter version: Another one for other rules.
    func useBlockingRules(path: String, version: String)
    /// The version that is ready, or "".
    func blockingVersion() async -> String
}

/// Makes the pages of one profile, or of one private window. They share cookies and everything else sites keep, and
/// nothing with the pages of another engine.
public protocol BrowserEngine: AnyObject {
    var delegate: (any BrowserEngineDelegate)? { get set }
    /// Nil when the engine has no extensions.
    var extensions: (any ExtensionEngine)? { get }
    /// Nil when the engine cannot keep any.
    var passwords: (any PasswordEngine)? { get }
    /// Nil when the engine cannot block ads and trackers.
    var blocking: (any BlockingEngine)? { get }
    /// Addresses and cards that it fills into forms.
    var forms: (any FormEngine)? { get }

    /// What works on its pages. Shown where two engines stand beside each other.
    var abilities: Set<EngineAbility> { get }

    func makePage() -> any PageEngine
    /// The one a page is of, when several stand behind this one.
    func engine(of page: any PageEngine) -> any BrowserEngine
    /// Whether a site left cookies. Nobody sees what is in them.
    func hasCookies(for url: URL) async -> Bool
    /// Deletes what sites keep: cookies, storage and files.
    /// - Parameter time: Nil deletes everything.
    func clearData(since time: Date?) async
    /// - Parameter site: Such as "example.com", with all of its parts.
    func clearData(ofSite site: String) async
    /// What `clearData(ofSite:)` really clears: "example.com" for "mail.example.com", because sites share a sign-in between
    /// their parts. Nil when the engine cannot tell.
    func reach(ofSite site: String) async -> String?
    /// The tabs of a window in order, told after every change. Extensions see the same order.
    func arrange(_ pages: [any PageEngine], pinnedCount: Int, active: (any PageEngine)?, in window: NSWindow)
    /// The groups of these pages, for extensions. Counts from the next `arrange` on.
    func setGroups(_ groups: [EngineTabGroup], in window: NSWindow)
    /// This window shows pages, and is the one in front now.
    func attach(to window: NSWindow)
    /// The window is closing. Its pages are closed already.
    func detach(from window: NSWindow)
    /// An engine for another profile, whose data lies in a folder with this name. Nil when the engine cannot tell profiles
    /// apart.
    func sibling(folder: String) -> (any BrowserEngine)?
    /// For the private windows of this profile. What sites keep there is gone with the last of them.
    func privateSibling() -> (any BrowserEngine)?
    /// Deletes everything of the profile. It cannot be used any more.
    func deleteProfile() async
    /// The engine unloads tabs that were not used for long by itself, and `sleep` keeps their page. Otherwise the shell
    /// decides, and ends the page.
    var hasMemorySaver: Bool { get }
    func setMemorySaver(_ level: MemorySaver)
    /// The engine remembers the zoom of each site and gives it to every page by itself. Otherwise the shell does.
    var keepsZoom: Bool { get }
    /// For what was chosen before this engine kept it.
    func setZoom(_ zoom: Double, ofHost host: String)
    /// The engine remembers what the person allowed each site, and asks only when it does not know. Otherwise the shell does.
    var keepsPermissions: Bool { get }
    /// By the site as the engine names it, such as "https://meet.example".
    func permissions() async -> [String: [PagePermission: Bool]]
    /// - Parameter isAllowed: Nil asks again next time.
    func setPermission(_ isAllowed: Bool?, _ permission: PagePermission, for site: String)
    /// Something in `permissions` is different now. Also when an answer came from a page.
    var permissionsChanged: () -> Void { get set }
    /// Cameras and microphones, the one pages get first. Nil when the engine leaves that to macOS.
    func devices() async -> PageDevices?
    func chooseDevice(_ id: String)
    /// The same for one site, by its scheme, host and port. An empty id is the one of all sites.
    func chooseDevice(_ id: String, _ kind: PageDeviceKind, for site: String)
    /// Settings that only this engine has. Nil when it cannot do that.
    var choices: (any EngineChoices)? { get }
    /// Sites that its memory saver leaves alone, such as "example.com". In place of all from before.
    func setAwakeSites(_ sites: [String])
    /// Where files go, for an engine that keeps them, and whether it asks for each one.
    func setDownloads(folder: URL, asksWhere: Bool)
    /// All pages from now on go through it, also when it does not work. Nil goes straight to the network. `done` comes when
    /// nothing is left on the old way.
    func setProxy(_ proxy: EngineProxy?, done: @escaping () -> Void)
    /// What stands at an address, for the suggestions of a search engine. Takes the same way as the pages of the profile, but
    /// without its cookies and sign-ins, keeps nothing and follows to no other address. Nil when there is no answer.
    func text(of url: URL, limit: Int) async -> Data?
    /// They are out of the list. The files stay.
    func forgetDownloads(_ downloads: DeletedVisits)
    /// The person took these out of the history. The engine may have a list of its own.
    func deleteVisits(_ visits: DeletedVisits)
    /// Measures how long the engine keeps the main thread, for the motion bench.
    func recordWork(_ isOn: Bool)
    func recordedWork() -> [EngineWork]
    /// Ends the app, once everything is saved.
    func quit()
}

extension BrowserEngine {
    public var delegate: (any BrowserEngineDelegate)? {
        get { nil }
        set {}
    }
    /// An engine that has them all.
    public var abilities: Set<EngineAbility> { Set(EngineAbility.allCases) }
    public var extensions: (any ExtensionEngine)? { nil }
    public var passwords: (any PasswordEngine)? { nil }
    public var blocking: (any BlockingEngine)? { nil }
    public var forms: (any FormEngine)? { nil }
    public func arrange(_ pages: [any PageEngine], pinnedCount: Int, active: (any PageEngine)?, in window: NSWindow) {}
    public func setGroups(_ groups: [EngineTabGroup], in window: NSWindow) {}
    public func attach(to window: NSWindow) {}
    public func detach(from window: NSWindow) {}
    public func sibling(folder: String) -> (any BrowserEngine)? { nil }
    public func privateSibling() -> (any BrowserEngine)? { nil }
    public func deleteProfile() async { await clearData(since: nil) }
    public func reach(ofSite site: String) async -> String? { nil }
    public func engine(of page: any PageEngine) -> any BrowserEngine { self }
    public func hasCookies(for url: URL) async -> Bool { false }
    public var hasMemorySaver: Bool { false }
    public func setMemorySaver(_ level: MemorySaver) {}
    public var keepsZoom: Bool { false }
    public func setZoom(_ zoom: Double, ofHost host: String) {}
    public func devices() async -> PageDevices? { nil }
    public func chooseDevice(_ id: String) {}
    public func chooseDevice(_ id: String, _ kind: PageDeviceKind, for site: String) {}
    public var choices: (any EngineChoices)? { nil }
    public var keepsPermissions: Bool { false }
    public func permissions() async -> [String: [PagePermission: Bool]] { [:] }
    public func setPermission(_ isAllowed: Bool?, _ permission: PagePermission, for site: String) {}
    public var permissionsChanged: () -> Void {
        get { {} }
        set {}
    }
    public func setAwakeSites(_ sites: [String]) {}
    public func deleteVisits(_ visits: DeletedVisits) {}
    public func setDownloads(folder: URL, asksWhere: Bool) {}
    /// Only for pretended ones, which never open anything.
    public func setProxy(_ proxy: EngineProxy?, done: @escaping () -> Void) { done() }
    public func forgetDownloads(_ downloads: DeletedVisits) {}
    public func text(of url: URL, limit: Int) async -> Data? { nil }
    public func recordWork(_ isOn: Bool) {}
    public func recordedWork() -> [EngineWork] { [] }
    public func quit() { NSApp.terminate(nil) }
}

public struct PageDevices: Equatable, Sendable, Codable {
    public struct Device: Equatable, Sendable, Codable, Identifiable {
        public var id: String
        public var name: String

        public init(id: String, name: String) { (self.id, self.name) = (id, name) }
    }
    public var cameras: [Device] = []
    public var microphones: [Device] = []
    /// The first one is the one of the system. Empty when the engine cannot choose.
    public var speakers: [Device] = []

    public init(cameras: [Device] = [], microphones: [Device] = [], speakers: [Device] = []) {
        (self.cameras, self.microphones, self.speakers) = (cameras, microphones, speakers)
    }
}

public enum PageDeviceKind: Int, CaseIterable, Sendable, Codable { case camera, microphone, speaker }

/// What a page uses right now, by the names the engine has for them.
public struct PageDevicesInUse: Equatable, Sendable, Codable {
    public var cameras: [String] = []
    public var microphones: [String] = []
    /// Empty for the one of the system.
    public var speaker = ""

    public init(cameras: [String] = [], microphones: [String] = [], speaker: String = "") {
        (self.cameras, self.microphones, self.speaker) = (cameras, microphones, speaker)
    }
}

/// A page whose camera, microphone and speaker can change while it goes on.
public protocol PageDeviceChanger: AnyObject {
    func devicesInUse() async -> PageDevicesInUse
    func use(_ device: String, _ kind: PageDeviceKind)
}

/// How the engine shows text.
public protocol EngineChoices: AnyObject {
    /// Marks wrong words while the person types.
    func setSpelling(_ isOn: Bool)
    /// In points. 0 for no limit.
    func setSmallestText(_ size: Int)
    func setSecureFirst(_ first: SecureFirst)
    /// - Returns: False when this is no such server, and then nothing changed.
    func setSecureNames(_ names: SecureNames) -> Bool
}

/// What the person took out of the history.
public enum DeletedVisits: Equatable, Sendable {
    case pages([URL])
    /// Nil for all of it.
    case since(Date?)
}

public enum MemorySaver: Int { case off, light, balanced, maximum }

/// A piece of the engine's own work on the main thread, which it shares with the shell.
public struct EngineWork {
    /// On the clock of `CACurrentMediaTime`.
    public let start: Double
    public let seconds: Double
    /// The place in the engine's source that asked for it.
    public let origin: String

    public init(start: Double, seconds: Double, origin: String) {
        self.start = start
        self.seconds = seconds
        self.origin = origin
    }
}

public protocol BrowserEngineDelegate: AnyObject {
    /// Something other than a page, such as an extension, opened a page.
    func engineDidOpen(_ page: any PageEngine, inBackground: Bool)
    /// The page that asked for it is closed already, or it was no page.
    func engineDidStart(_ download: any PageDownload)
    /// An extension changed the groups of the window. These are all there are now.
    func engineDidGroup(_ groups: [EngineTabGroup])
}

extension BrowserEngineDelegate {
    public func engineDidGroup(_ groups: [EngineTabGroup]) {}
}

/// A group of tabs the way extensions see it.
public struct EngineTabGroup {
    public var id: UUID
    public var name: String
    /// As extensions count them, from 0 to 8.
    public var color: Int
    public var isFolded: Bool
    public var pages: [any PageEngine]

    public init(id: UUID, name: String, color: Int, isFolded: Bool, pages: [any PageEngine]) {
        (self.id, self.name, self.color, self.isFolded, self.pages) = (id, name, color, isFolded, pages)
    }
}

extension PageEngineDelegate {
    public func page(_ page: any PageEngine, takesElsewhere url: URL) -> Bool { false }
    public func page(_ page: any PageEngine, goesBeside newPage: any PageEngine) {}
    public func page(_ page: any PageEngine, changesEngineFor url: URL) async -> Bool { false }
    public func placesForLink(in page: any PageEngine) -> [(title: String, open: (URL) -> Void)] { [] }
}
