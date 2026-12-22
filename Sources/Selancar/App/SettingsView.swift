import SwiftUI

struct SettingsView: View {
    @Bindable var motion: MotionSettings
    @AppStorage("appearance") private var appearance = Appearance.automatic

    var body: some View {
        Form {
            Picker("Appearance", selection: $appearance) {
                ForEach(Appearance.allCases) { Text($0.rawValue.capitalized).tag($0) }
            }
            .onChange(of: appearance) { _, new in new.apply() }
            Section {
                Picker("Motion", selection: $motion.choice) {
                    ForEach(MotionSettings.Choice.allCases) { Text($0.rawValue.capitalized).tag($0) }
                }
                Toggle("Slow motion", isOn: $motion.isSlow)
            } footer: {
                Text(
                    motion.systemReducesMotion
                        ? "Reduce Motion is on in System Settings, so Selancar fades instead of moving."
                        : "Automatic uses full motion, and lighter effects on Intel Macs. Slow motion helps you judge a movement."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 260)
    }
}

enum Appearance: String, CaseIterable, Identifiable {
    case automatic, light, dark
    var id: Self { self }

    static var saved: Appearance {
        UserDefaults.standard.string(forKey: "appearance").flatMap(Appearance.init) ?? .automatic
    }

    func apply() {
        NSApp.appearance =
            switch self {
            case .automatic: nil
            case .light: NSAppearance(named: .aqua)
            case .dark: NSAppearance(named: .darkAqua)
            }
    }
}
