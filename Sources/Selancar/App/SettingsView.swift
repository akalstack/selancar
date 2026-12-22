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
                Text("On means ready, not running. Answers are a demo for now: no AI is connected.").font(.caption)
                    .foregroundStyle(.secondary)
            }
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
            Section {
                LabeledContent("Setup and import") {
                    Button("Show Setup Again") { shell.openSetup() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 620)
        .tint(Theme.accent)
    }
}

/// The switches, in Settings and in setup.
struct AISwitches: View {
    let ai: AISettings

    var body: some View {
        ForEach(AIFeature.allCases) { feature in
            // What needs chat leaves with it.
            if feature.needs.map(ai.isOn) ?? true {
                Toggle(isOn: Binding(get: { ai.isOn(feature) }, set: { ai.set(feature, $0) })) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(feature.title)
                        Text(feature.isBuilt ? feature.summary : "\(feature.summary). Comes later, your choice is kept.")
                            .font(.system(size: 11)).foregroundStyle(Theme.quiet)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
    }
}
