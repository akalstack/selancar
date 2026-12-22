import SelancarCore
import SwiftUI

struct SettingsView: View {
    let shell: ShellModel

    var body: some View {
        @Bindable var motion = shell.motion
        Form {
            Section("Look") {
                Picker("Tabs", selection: Binding(get: { shell.look.tabs }, set: { shell.look.set($0) })) {
                    Text("In the sidebar").tag(TabLayout.vertical)
                    Text("On top").tag(TabLayout.horizontal)
                }
                Picker("Appearance", selection: Binding(get: { shell.look.appearance }, set: { shell.look.set($0) })) {
                    ForEach(Appearance.allCases) { Text($0.rawValue.capitalized).tag($0) }
                }
            }
            // The one place where AI is still named when it is off: here it can be turned on again.
            Section {
                AISwitches(ai: shell.ai)
            } header: {
                Text("AI")
            } footer: {
                Text("On means ready, not running. Answers are a demo for now: no AI is connected.").modifier(Footer())
            }
            Section {
                Picker("Motion", selection: $motion.choice) {
                    ForEach(MotionSettings.Choice.allCases) { Text($0.rawValue.capitalized).tag($0) }
                }
                SwitchRow(title: "Slow motion", detail: "Plays every movement six times slower", isOn: motion.isSlow) {
                    motion.isSlow = $0
                }
            } footer: {
                Text(
                    motion.systemReducesMotion
                        ? "Reduce Motion is on in System Settings, so Selancar fades instead of moving."
                        : "Automatic uses full motion, and lighter effects on Intel Macs."
                )
                .modifier(Footer())
            }
            Section {
                LabeledContent("Setup and import") {
                    Button("Show Setup Again") { shell.openSetup() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 660)
        .tint(Theme.accent)
    }
}

/// Below a group, on the same left edge as its titles.
private struct Footer: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
