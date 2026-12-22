import AppKit
import SelancarCore
import SwiftUI

/// Where choices are kept.
enum Preferences {
    private(set) static var store = UserDefaults.standard

    /// The benchmark and the tests begin with nothing chosen, and never touch what the person chose.
    static func useScratch() {
        let name = "com.akalstack.selancar.scratch.\(ProcessInfo.processInfo.processIdentifier)"
        store = UserDefaults(suiteName: name)!
        store.removePersistentDomain(forName: name)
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

/// The one place that decides which AI is on. Everything of AI in the interface asks `isOn`.
@Observable
final class AISettings {
    private(set) var features: AIFeatures
    @ObservationIgnored var didChange: () -> Void = {}

    init() {
        let saved = Preferences.store.stringArray(forKey: "ai")
        features = saved.map { AIFeatures(Set($0.compactMap(AIFeature.init))) } ?? .all
    }

    func isOn(_ feature: AIFeature) -> Bool { features.isOn(feature) }

    func set(_ feature: AIFeature, _ isOn: Bool) {
        var next = features
        next.set(feature, isOn)
        set(next)
    }

    func set(_ next: AIFeatures) {
        guard next != features else { return }
        features = next
        Preferences.store.set(next.chosen.map(\.rawValue).sorted(), forKey: "ai")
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

    static let earlierChoices = [1, 3, 7, 30, 0]

    @ObservationIgnored var didChangeTabs: () -> Void = {}
    /// The sidebar, the tab size or the toolbar.
    @ObservationIgnored var didChangeFrame: () -> Void = {}
    /// Moves the rows of the tab list to another size.
    @ObservationIgnored var glide: (() -> Void) -> Void = { $0() }
    @ObservationIgnored var didChangeShortcuts: () -> Void = {}
    @ObservationIgnored var didChangeEarlier: () -> Void = {}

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
        suggestsGroups = store.object(forKey: "suggestsGroups") as? Bool ?? true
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

    func setSuggestsGroups(_ suggests: Bool) {
        suggestsGroups = suggests
        Preferences.store.set(suggests, forKey: "suggestsGroups")
        didChangeEarlier()
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case automatic, light, dark
    var id: Self { self }

    func apply() {
        NSApp.appearance =
            switch self {
            case .automatic: nil
            case .light: NSAppearance(named: .aqua)
            case .dark: NSAppearance(named: .darkAqua)
            }
    }
}
