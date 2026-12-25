import AppKit
import SelancarCore
import SwiftUI

/// Where choices are kept.
enum Preferences {
    private(set) static var store = AppFolders.usesScratch ? emptyScratch() : .standard
    /// Of the store, for what was chosen in there and does not come from macOS.
    private(set) static var name = AppFolders.usesScratch ? scratchFile : Bundle.main.bundleIdentifier ?? "Selancar"
    private static var scratchFile: String { AppFolders.root.appending(path: "Preferences").path }

    /// The benchmark and the tests begin with nothing chosen and nothing open, and never touch what the person has.
    static func useScratch() {
        AppFolders.forgetWindows()
        (store, name) = (emptyScratch(), scratchFile)
    }

    private static func emptyScratch() -> UserDefaults {
        try? FileManager.default.createDirectory(at: AppFolders.root, withIntermediateDirectories: true)
        // A path instead of a name keeps the file there. Every run left one behind in the person's Library otherwise.
        let file = scratchFile
        let store = UserDefaults(suiteName: file)!
        store.removePersistentDomain(forName: file)
        return store
    }

    /// Choices that belong to a folder of test data. They stay for the next run with it.
    static func use(_ folder: URL) {
        name = "com.akalstack.selancar.data.\(folder.standardizedFileURL.path.fingerprint)"
        store = UserDefaults(suiteName: name)!
    }

    /// Small values that are saved as a whole.
    static func load<Value: Decodable>(_ key: String, _ value: Value) -> Value {
        store.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) } ?? value
    }

    static func save(_ value: some Encodable, _ key: String) { store.set(try? JSONEncoder().encode(value), forKey: key) }

    static func remove(_ key: String) { store.removeObject(forKey: key) }

    static var hasSeenSetup: Bool {
        get { store.bool(forKey: "hasSeenSetup") }
        set { store.set(newValue, forKey: "hasSeenSetup") }
    }
}

extension Preferences {
    /// How articles look in the reader view.
    static var reader: ReaderLook {
        get { store.data(forKey: "reader").flatMap { try? JSONDecoder().decode(ReaderLook.self, from: $0) } ?? ReaderLook() }
        set { store.set(try? JSONEncoder().encode(newValue), forKey: "reader") }
    }

    static var startChoice: StartChoice {
        get { store.string(forKey: "start").flatMap(StartChoice.init) ?? .lastTabs }
        set { store.set(newValue.rawValue, forKey: "start") }
    }
}

/// The one place that decides which AI is on. Everything of AI in the interface asks `isOn`.
@Observable
final class AISettings {
    private var own: AIFeatures
    @ObservationIgnored let didChange = Signal()
    /// False in a private window: AI is off there until it is turned on, and that is not remembered.
    @ObservationIgnored private let saves: Bool

    init() {
        let saved = Preferences.store.stringArray(forKey: "ai")
        // Before there was such a list, there were these four.
        let known = Preferences.store.stringArray(forKey: "aiKnown") ?? ["chat", "browsing", "writing", "tidy"]
        own = saved.map { AIFeatures(saved: $0, known: known) } ?? .all
        saves = true
    }

    init(forPrivateWindow features: AIFeatures) {
        own = features
        saves = false
    }

    var features: AIFeatures { own }
    func isOn(_ feature: AIFeature) -> Bool { features.isOn(feature) }

    func set(_ feature: AIFeature, _ isOn: Bool) {
        var next = own
        next.set(feature, isOn)
        set(next)
    }

    func set(_ next: AIFeatures) {
        guard next != own else { return }
        own = next
        if saves {
            Preferences.store.set(next.chosen.map(\.rawValue).sorted(), forKey: "ai")
            Preferences.store.set(AIFeature.allCases.map(\.rawValue), forKey: "aiKnown")
        }
        didChange()
    }
}

/// How the window looks, and how tabs behave.
@Observable
final class LookSettings {
    private(set) var tabs: TabLayout
    private(set) var tabSize: TabSize
    private(set) var appearance: Appearance
    private(set) var side: SidebarSide
    private(set) var sidebarWidth: CGFloat
    /// The AI panel's.
    private(set) var panelWidth: CGFloat
    /// Hidden, it slides out over the page when the pointer reaches the edge.
    private(set) var hidesSidebar: Bool
    private(set) var toolbar: Set<ToolbarButton>
    /// The bar above a page has the color of its upper edge.
    private(set) var takesPageColor: Bool
    /// There was a pinned tab once, or the hint about them was closed.
    private(set) var knowsPins: Bool
    private(set) var shortcuts: ShortcutMap
    /// Days until an unused tab goes to Earlier. 0 is never.
    private(set) var earlierDays: Int
    private(set) var suggestsGroups: Bool
    /// A video goes on in a small window when its tab is left.
    private(set) var floatsVideos: Bool
    /// A link from another app opens in a small window of its own.
    private(set) var opensLinksSmall: Bool
    /// Automatic Tidy.
    private(set) var tidiesItself: Bool
    private(set) var memorySaving: MemorySaving

    /// With several profiles the sidebar glows in the color of the one in view, and the open tab has it.
    private(set) var glowsInProfileColor: Bool

    /// What Return does while AI works. Command-Return does the other.
    private(set) var sendsWhenDone: Bool
    /// In a chat. Then Command-Return sends.
    private(set) var returnMakesNewLine: Bool

    static let earlierChoices = [1, 3, 7, 30, 0]

    // Every window listens to these.
    @ObservationIgnored let didChangeTabs = Signal()
    /// The sidebar, the tab size or the toolbar.
    @ObservationIgnored let didChangeFrame = Signal()
    /// One window has another width for its sidebar or panel, or hid the sidebar. The others follow, without movement.
    @ObservationIgnored let didChangeSides = Signal()
    /// Moves the rows of the tab list to another size, in the window that is in front.
    @ObservationIgnored var glide: (() -> Void) -> Void = { $0() }
    @ObservationIgnored let didChangeShortcuts = Signal()
    @ObservationIgnored let didChangeEarlier = Signal()

    init() {
        let store = Preferences.store
        func saved<Value: RawRepresentable & Sendable>(_ key: String, _ value: Value) -> Value where Value.RawValue == String {
            store.string(forKey: key).flatMap(Value.init) ?? value
        }
        tabs = saved("tabs", .vertical)
        tabSize = saved("tabSize", .comfortable)
        appearance = saved("appearance", .automatic)
        side = saved("sidebarSide", .left)
        panelWidth = store.object(forKey: "panelWidth") as? Double ?? ShellLayout.assistantWidth
        sidebarWidth = store.object(forKey: "sidebarWidth") as? Double ?? ShellLayout.sidebarWidth
        hidesSidebar = store.bool(forKey: "hidesSidebar")
        takesPageColor = store.object(forKey: "takesPageColor") as? Bool ?? true
        knowsPins = store.bool(forKey: "knowsPins")
        toolbar = store.stringArray(forKey: "toolbar").map { Set($0.compactMap(ToolbarButton.init)) } ?? ToolbarButton.defaults
        shortcuts = ShortcutMap(saved: store.dictionary(forKey: "shortcuts") as? [String: String] ?? [:])
        earlierDays = store.object(forKey: "earlierDays") as? Int ?? 3
        tidiesItself = store.bool(forKey: "tidiesItself")
        suggestsGroups = store.object(forKey: "suggestsGroups") as? Bool ?? true
        floatsVideos = store.object(forKey: "floatsVideos") as? Bool ?? true
        opensLinksSmall = store.object(forKey: "opensLinksSmall") as? Bool ?? true
        memorySaving = saved("memorySaving", .balanced)
        sendsWhenDone = store.bool(forKey: "sendsWhenDone")
        returnMakesNewLine = store.bool(forKey: "returnMakesNewLine")
        glowsInProfileColor = store.object(forKey: "tintsSidebar") as? Bool ?? true
    }

    func setSendsWhenDone(_ waits: Bool) {
        sendsWhenDone = waits
        Preferences.store.set(waits, forKey: "sendsWhenDone")
    }

    func setReturnMakesNewLine(_ makes: Bool) {
        returnMakesNewLine = makes
        Preferences.store.set(makes, forKey: "returnMakesNewLine")
    }

    func setGlowsInProfileColor(_ glows: Bool) {
        glowsInProfileColor = glows
        // The name from when it colored the whole sidebar, so what was chosen stays.
        Preferences.store.set(glows, forKey: "tintsSidebar")
    }

    func set(_ tabs: TabLayout) {
        guard tabs != self.tabs else { return }
        self.tabs = tabs
        Preferences.store.set(tabs.rawValue, forKey: "tabs")
        didChangeTabs()
    }

    func set(_ size: TabSize) {
        guard size != tabSize else { return }
        glide { tabSize = size }
        Preferences.store.set(size.rawValue, forKey: "tabSize")
        didChangeFrame()
    }

    func set(_ appearance: Appearance) {
        self.appearance = appearance
        Preferences.store.set(appearance.rawValue, forKey: "appearance")
        appearance.apply()
    }

    func setTakesPageColor(_ takes: Bool) {
        guard takes != takesPageColor else { return }
        takesPageColor = takes
        Preferences.store.set(takes, forKey: "takesPageColor")
        didChangeFrame()
    }

    func learnPins() {
        guard !knowsPins else { return }
        knowsPins = true
        Preferences.store.set(true, forKey: "knowsPins")
    }

    /// Only for a check: the hint is there again, as for somebody who never pinned a tab.
    func forgetPins() { knowsPins = false }

    func set(_ side: SidebarSide) {
        guard side != self.side else { return }
        self.side = side
        Preferences.store.set(side.rawValue, forKey: "sidebarSide")
        didChangeFrame()
    }

    /// While the edge is dragged it is not saved with every step.
    func setPanelWidth(_ width: CGFloat, saves: Bool = true) {
        panelWidth = width
        guard saves else { return }
        Preferences.store.set(Double(width), forKey: "panelWidth")
        didChangeSides()
    }

    func setSidebarWidth(_ width: CGFloat, saves: Bool = true) {
        sidebarWidth = width
        guard saves else { return }
        Preferences.store.set(Double(width), forKey: "sidebarWidth")
        didChangeSides()
    }

    /// The shell calls this. It also moves the sidebar.
    func setHidesSidebar(_ hides: Bool) {
        hidesSidebar = hides
        Preferences.store.set(hides, forKey: "hidesSidebar")
        didChangeSides()
    }

    /// From Settings. The shell follows.
    func changeHidesSidebar(_ hides: Bool) {
        guard hides != hidesSidebar else { return }
        setHidesSidebar(hides)
        didChangeFrame()
    }

    func set(_ button: ToolbarButton, _ isShown: Bool) {
        if isShown { toolbar.insert(button) } else { toolbar.remove(button) }
        Preferences.store.set(toolbar.map(\.rawValue).sorted(), forKey: "toolbar")
        didChangeFrame()
    }

    func changeShortcuts(_ change: (inout ShortcutMap) -> Void) {
        change(&shortcuts)
        Preferences.store.set(shortcuts.saved, forKey: "shortcuts")
        didChangeShortcuts()
    }

    func setEarlierDays(_ days: Int) {
        earlierDays = days
        Preferences.store.set(days, forKey: "earlierDays")
        didChangeEarlier()
    }

    func set(_ saving: MemorySaving) {
        memorySaving = saving
        Preferences.store.set(saving.rawValue, forKey: "memorySaving")
    }

    func setTidiesItself(_ tidies: Bool) {
        tidiesItself = tidies
        Preferences.store.set(tidies, forKey: "tidiesItself")
    }

    func setFloatsVideos(_ floats: Bool) {
        floatsVideos = floats
        Preferences.store.set(floats, forKey: "floatsVideos")
    }

    func setOpensLinksSmall(_ isSmall: Bool) {
        opensLinksSmall = isSmall
        Preferences.store.set(isSmall, forKey: "opensLinksSmall")
    }

    func setSuggestsGroups(_ suggests: Bool) {
        suggestsGroups = suggests
        Preferences.store.set(suggests, forKey: "suggestsGroups")
        didChangeEarlier()
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case automatic, light, dark
    var id: Self { self }
    var title: String {
        switch self {
        case .automatic: say("Automatic")
        case .light: say("Light")
        case .dark: say("Dark")
        }
    }

    /// With Increase Contrast there is a stronger version of both, see `Theme`.
    func apply() {
        let isStrong = DisplayNeeds.shared.increasesContrast
        DisplayNeeds.shared.changed = { self.apply() }
        let light = NSAppearance(named: isStrong ? .accessibilityHighContrastAqua : .aqua)
        let dark = NSAppearance(named: isStrong ? .accessibilityHighContrastDarkAqua : .darkAqua)
        switch self {
        case .automatic:
            NSApp.appearance = nil
            if isStrong { NSApp.appearance = NSApp.effectiveAppearance.isDark ? dark : light }
        case .light: NSApp.appearance = light
        case .dark: NSApp.appearance = dark
        }
    }
}
