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

/// How the window looks.
@Observable
final class LookSettings {
    private(set) var tabs: TabLayout
    private(set) var appearance: Appearance
    @ObservationIgnored var didChangeTabs: () -> Void = {}

    init() {
        tabs = Preferences.store.string(forKey: "tabs").flatMap(TabLayout.init) ?? .vertical
        appearance = Preferences.store.string(forKey: "appearance").flatMap(Appearance.init) ?? .automatic
    }

    func set(_ tabs: TabLayout) {
        guard tabs != self.tabs else { return }
        self.tabs = tabs
        Preferences.store.set(tabs.rawValue, forKey: "tabs")
        didChangeTabs()
    }

    func set(_ appearance: Appearance) {
        self.appearance = appearance
        Preferences.store.set(appearance.rawValue, forKey: "appearance")
        appearance.apply()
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
