import AppKit
import SelancarCore
import SwiftUI

/// Where choices are kept.
enum Preferences {
    private(set) static var store = UserDefaults.standard

    /// The benchmark and the tests begin with nothing chosen, and never touch what the person chose.
    static func useScratch() {
        AppFolders.usesScratch = true
        let name = "com.akalstack.selancar.scratch.\(ProcessInfo.processInfo.processIdentifier)"
        store = UserDefaults(suiteName: name)!
        store.removePersistentDomain(forName: name)
    }

    /// Choices that belong to a folder of test data. They stay for the next run with it.
    static func use(_ folder: URL) {
        store = UserDefaults(suiteName: "com.akalstack.selancar.data.\(folder.standardizedFileURL.path.fingerprint)")!
    }

    static func forgetScratch() {
        store.removePersistentDomain(forName: "com.akalstack.selancar.scratch.\(ProcessInfo.processInfo.processIdentifier)")
    }

    /// Small values that are saved as a whole.
    static func load<Value: Decodable>(_ key: String, _ value: Value) -> Value {
        store.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) } ?? value
    }

    static func save(_ value: some Encodable, _ key: String) { store.set(try? JSONEncoder().encode(value), forKey: key) }

    static var hasSeenSetup: Bool {
        get { store.bool(forKey: "hasSeenSetup") }
        set { store.set(newValue, forKey: "hasSeenSetup") }
    }
}

extension Preferences {
    static var startChoice: StartChoice {
        get { store.string(forKey: "start").flatMap(StartChoice.init) ?? .lastTabs }
        set { store.set(newValue.rawValue, forKey: "start") }
    }
}

/// The one place that decides which AI is on. Everything of AI in the interface asks `isOn`.
@Observable
final class AISettings {
    private var own: AIFeatures
    /// The person's choice, that every window follows.
    @ObservationIgnored private let shared: AISettings?
    /// AI is in one window at a time, because its chats and its programs belong together.
    private(set) var isHere = true
    @ObservationIgnored let didChange = Signal()
    /// False in a private window: AI is off there until it is turned on, and that is not remembered.
    @ObservationIgnored private let saves: Bool

    init() {
        let saved = Preferences.store.stringArray(forKey: "ai")
        // Before there was such a list, there were these four.
        let known = Preferences.store.stringArray(forKey: "aiKnown") ?? ["chat", "browsing", "writing", "tidy"]
        own = saved.map { AIFeatures(saved: $0, known: known) } ?? .all
        shared = nil
        saves = true
    }

    init(forPrivateWindow features: AIFeatures) {
        own = features
        shared = nil
        saves = false
    }

    /// For one window.
    init(following shared: AISettings, isHere: Bool) {
        own = .none
        self.shared = shared
        self.isHere = isHere
        saves = false
        shared.didChange.listen(self) { [weak self] in self?.didChange() }
    }

    var features: AIFeatures { isHere ? shared?.features ?? own : .none }

    func move(here: Bool) {
        guard here != isHere else { return }
        isHere = here
        didChange()
    }

    func isOn(_ feature: AIFeature) -> Bool { features.isOn(feature) }

    func set(_ feature: AIFeature, _ isOn: Bool) {
        var next = shared?.features ?? own
        next.set(feature, isOn)
        set(next)
    }

    func set(_ next: AIFeatures) {
        if let shared { return shared.set(next) }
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
    /// Hidden, it slides out over the page when the pointer reaches the edge.
    private(set) var hidesSidebar: Bool
    private(set) var toolbar: Set<ToolbarButton>
    private(set) var shortcuts: ShortcutMap
    /// Days until an unused tab goes to Earlier. 0 is never.
    private(set) var earlierDays: Int
    private(set) var suggestsGroups: Bool
    /// Automatic Tidy.
    private(set) var tidiesItself: Bool
    private(set) var memorySaving: MemorySaving

    static let earlierChoices = [1, 3, 7, 30, 0]

    // Every window listens to these.
    @ObservationIgnored let didChangeTabs = Signal()
    /// The sidebar, the tab size or the toolbar.
    @ObservationIgnored let didChangeFrame = Signal()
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
        sidebarWidth = store.object(forKey: "sidebarWidth") as? Double ?? ShellLayout.sidebarWidth
        hidesSidebar = store.bool(forKey: "hidesSidebar")
        toolbar = store.stringArray(forKey: "toolbar").map { Set($0.compactMap(ToolbarButton.init)) } ?? ToolbarButton.defaults
        shortcuts = ShortcutMap(saved: store.dictionary(forKey: "shortcuts") as? [String: String] ?? [:])
        earlierDays = store.object(forKey: "earlierDays") as? Int ?? 3
        tidiesItself = store.bool(forKey: "tidiesItself")
        suggestsGroups = store.object(forKey: "suggestsGroups") as? Bool ?? true
        memorySaving = saved("memorySaving", .balanced)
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

    func set(_ side: SidebarSide) {
        guard side != self.side else { return }
        self.side = side
        Preferences.store.set(side.rawValue, forKey: "sidebarSide")
        didChangeFrame()
    }

    /// While the edge is dragged it is not saved with every step.
    func setSidebarWidth(_ width: CGFloat, saves: Bool = true) {
        sidebarWidth = width
        if saves { Preferences.store.set(Double(width), forKey: "sidebarWidth") }
    }

    /// The shell calls this. It also moves the sidebar.
    func setHidesSidebar(_ hides: Bool) {
        hidesSidebar = hides
        Preferences.store.set(hides, forKey: "hidesSidebar")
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

    func setSuggestsGroups(_ suggests: Bool) {
        suggestsGroups = suggests
        Preferences.store.set(suggests, forKey: "suggestsGroups")
        didChangeEarlier()
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case automatic, light, dark
    var id: Self { self }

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
