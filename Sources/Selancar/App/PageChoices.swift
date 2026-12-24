import SelancarCore
import SelancarEngine
import SwiftUI

/// How pages are shown, for all profiles. Only an engine with `choices` can do it.
enum PageChoices {
    static let changed = Signal()

    static var checksSpelling: Bool {
        get { Preferences.store.object(forKey: "checksSpelling") as? Bool ?? true }
        set {
            Preferences.store.set(newValue, forKey: "checksSpelling")
            changed()
        }
    }

    /// In points. 0 for as small as the site wants.
    static var smallestText: Int {
        get { Preferences.store.integer(forKey: "smallestText") }
        set {
            Preferences.store.set(newValue, forKey: "smallestText")
            changed()
        }
    }

    static var secureFirst: SecureFirst {
        get { (Preferences.store.object(forKey: "secureFirst") as? Int).flatMap(SecureFirst.init) ?? .unusual }
        set {
            Preferences.store.set(newValue.rawValue, forKey: "secureFirst")
            changed()
        }
    }

    static var names: NameChoice {
        get {
            Preferences.store.data(forKey: "secureNames").flatMap { try? JSONDecoder().decode(NameChoice.self, from: $0) }
                ?? NameChoice()
        }
        set {
            Preferences.store.set(try? JSONEncoder().encode(newValue), forKey: "secureNames")
            changed()
        }
    }

    static func tell(_ engine: (any BrowserEngine)?) {
        guard let choices = engine?.choices else { return }
        choices.setSpelling(checksSpelling)
        choices.setSmallestText(smallestText)
        choices.setSecureFirst(secureFirst)
        _ = choices.setSecureNames(names.names)
    }
}

/// Part of General.
struct PageSettings: View {
    let engine: any BrowserEngine
    @State private var checksSpelling = PageChoices.checksSpelling
    @State private var smallest = PageChoices.smallestText

    var body: some View {
        if engine.choices != nil {
            Section("Pages") {
                SwitchRow(title: "Check spelling", detail: "Marks wrong words while you type", isOn: checksSpelling) {
                    checksSpelling = $0
                    PageChoices.checksSpelling = $0
                }
                SettingPicker("Smallest text", selection: $smallest) {
                    Text("As the site wants").tag(0)
                    ForEach([10, 12, 14, 16, 18, 20], id: \.self) { Text("\($0) points").tag($0) }
                }
                .onChange(of: smallest) { PageChoices.smallestText = smallest }
            }
        }
    }
}

/// Part of Privacy.
struct WarningSettings: View {
    let engine: any BrowserEngine
    @State private var first = PageChoices.secureFirst

    var body: some View {
        if engine.choices != nil {
            Section {
                SettingPicker("Before a page without encryption", selection: $first) {
                    Text("Ask when it is unusual").tag(SecureFirst.unusual)
                    Text("Always ask").tag(SecureFirst.always)
                    Text("Do not ask").tag(SecureFirst.never)
                }
                .onChange(of: first) { PageChoices.secureFirst = first }
                SettingRow(
                    "Dangerous sites and files",
                    SafeBrowsing.hasKey
                        ? "Compared on this Mac with Google's list. Addresses are not sent"
                        : "This build of Selancar has no list, so it cannot warn of them"
                ) {
                    Text(SafeBrowsing.hasKey ? "Stopped" : "Off").foregroundStyle(Theme.quiet)
                }
            }
        }
    }
}

/// Which camera and microphone pages get. Part of Privacy.
struct DeviceSettings: View {
    let engine: any BrowserEngine
    @State private var devices = PageDevices()

    var body: some View {
        Section {
            picker("Camera", \.cameras)
            picker("Microphone", \.microphones)
        }
        .task(id: ObjectIdentifier(engine)) {
            // One can be plugged in while this is open.
            while !Task.isCancelled {
                devices = await engine.devices() ?? PageDevices()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    @ViewBuilder
    private func picker(_ title: String, _ list: WritableKeyPath<PageDevices, [PageDevices.Device]>) -> some View {
        // Nothing to choose with one, and nothing to say without any.
        if devices[keyPath: list].count > 1 {
            SettingPicker(title, selection: Binding(get: { devices[keyPath: list].first?.id ?? "" }, set: { choose($0, list) })) {
                ForEach(devices[keyPath: list]) { Text($0.name).tag($0.id) }
            }
        }
    }

    /// The first one is the one pages get.
    private func choose(_ id: String, _ list: WritableKeyPath<PageDevices, [PageDevices.Device]>) {
        engine.chooseDevice(id)
        devices[keyPath: list].sort { a, b in a.id == id && b.id != id }
    }
}
