import SelancarCore
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, tabs, privacy, passwords, extensions, profiles, shortcuts, ai
    var id: Self { self }

    /// What the command bar found is on one of these.
    init(_ place: SettingsPlace) {
        self =
            switch place {
            case .tabs, .sidebar, .earlier, .sleep: .tabs
            case .privacy, .permissions: .privacy
            case .passwords: .passwords
            case .extensions: .extensions
            case .profiles: .profiles
            case .appearance, .toolbar, .motion, .start, .downloads, .importing, .updates: .general
            case .shortcuts: .shortcuts
            case .ai: .ai
            }
    }

    var title: String { self == .ai ? "AI" : rawValue.capitalized }
}

struct SettingsView: View {
    let shell: ShellModel
    let center: WindowCenter

    var body: some View {
        let _ = WorkCount.built("SettingsView")
        @Bindable var shell = shell
        VStack(spacing: 0) {
            Picker("Part of Settings", selection: $shell.settingsPage) {
                ForEach(SettingsPage.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .padding(.top, 16).padding(.bottom, 6)
            Form {
                switch shell.settingsPage {
                case .general: GeneralSettings(shell: shell, center: center)
                case .tabs:
                    TabSettings(shell: shell)
                    SleepSettings(
                        look: shell.look, sites: shell.space.sites, hasClock: shell.space.engine.hasMemorySaver)
                case .privacy: PrivacySettings(shell: shell, center: center)
                case .passwords: PasswordSettings(shell: shell, center: center)
                case .extensions: ExtensionSettings(shell: shell, center: center)
                case .profiles: ProfileSettings(shell: shell, center: center)
                case .shortcuts: ShortcutSettings(shell: shell)
                case .ai: AISettingsView(shell: shell)
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
        }
        .buttonStyle(.quiet)
        .frame(width: 640, height: 600)
        .background(Theme.surface)
        .tint(Theme.accent)
    }
}

private struct GeneralSettings: View {
    let shell: ShellModel
    let center: WindowCenter

    var body: some View {
        @Bindable var motion = shell.motion
        let look = shell.look
        Section {
            Picker("Appearance", selection: Binding(get: { look.appearance }, set: { look.set($0) })) {
                ForEach(Appearance.allCases) { Text($0.rawValue.capitalized).tag($0) }
            }
        }
        UpdateSettings(updates: center.updates)
        PageSettings(engine: shell.space.engine)
        EverydaySettings(shell: shell, center: center)
        Section {
            ForEach(ToolbarButton.allCases) { button in
                Toggle(isOn: Binding(get: { look.toolbar.contains(button) }, set: { look.set(button, $0) })) {
                    Label {
                        Text(button.title)
                    } icon: {
                        Image(systemName: button.command.symbol).foregroundStyle(Theme.quiet).frame(width: 20)
                    }
                }
                .toggleStyle(.checkbox)
            }
        } header: {
            Text("Toolbar buttons")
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
                DisplayNeeds.shared.reducesMotion
                    ? "Reduce Motion is on in System Settings, so Selancar fades instead of moving."
                    : "Automatic uses full motion, and lighter effects on Intel Macs."
            )
            .modifier(SettingsFooter())
        }
        Section {
            LabeledContent("Setup") { Button("Show Setup Again") { shell.openSetup() } }
            if shell.space.engine.choices != nil, let page = URL(string: "chrome://settings") {
                LabeledContent {
                    Button("Open") {
                        shell.store.open(page, from: .pointer)
                        center.windows.last { $0.shell === shell }?.window.makeKeyAndOrderFront(nil)
                    }
                    .accessibilityLabel("Open Chromium’s settings")
                } label: {
                    Text("Chromium’s settings")
                    Text("Languages, proxy, certificates and other rare things")
                }
            }
        }
    }
}

private struct TabSettings: View {
    let shell: ShellModel
    private var look: LookSettings { shell.look }

    var body: some View {
        Section {
            Picker("Tabs", selection: Binding(get: { look.tabs }, set: { look.set($0) })) {
                Text("In the sidebar").tag(TabLayout.vertical)
                Text("On top").tag(TabLayout.horizontal)
            }
            Picker("Size", selection: Binding(get: { look.tabSize }, set: { look.set($0) })) {
                ForEach(TabSize.allCases) { Text($0.rawValue.capitalized).tag($0) }
            }
        }
        if look.tabs == .vertical {
            Section {
                Picker("Side", selection: Binding(get: { look.side }, set: { look.set($0) })) {
                    ForEach(SidebarSide.allCases) { Text($0.rawValue.capitalized).tag($0) }
                }
                SwitchRow(
                    title: "Hide the sidebar", detail: "It slides out when the pointer reaches the edge", isOn: look.hidesSidebar
                ) { look.changeHidesSidebar($0) }
            } header: {
                Text("Sidebar")
            } footer: {
                Text("Drag its edge to change the width. A double click brings back the usual one.").modifier(SettingsFooter())
            }
        }
        Section {
            Picker("Move unused tabs to Earlier", selection: Binding(get: { look.earlierDays }, set: { look.setEarlierDays($0) }))
            {
                ForEach(LookSettings.earlierChoices, id: \.self) { days in
                    Text(days == 0 ? "Never" : days == 1 ? "After 1 day" : "After \(days) days").tag(days)
                }
            }
            SwitchRow(
                title: "Suggest groups", detail: "Offers to group tabs that came from one search or page",
                isOn: look.suggestsGroups
            ) { look.setSuggestsGroups($0) }
            AIItem(.tidy, "automatic tidy", shell.ai) {
                SwitchRow(
                    title: "Tidy new tabs automatically",
                    detail: "AI groups them by topic, from their titles and sites",
                    isOn: look.tidiesItself
                ) { look.setTidiesItself($0) }
            }
        } header: {
            Text("Tidying")
        } footer: {
            Text("Nothing is closed. Pinned tabs, groups you have open and pages that play sound stay where they are.")
                .modifier(SettingsFooter())
        }
    }
}

// MARK: - Shortcuts

private struct ShortcutSettings: View {
    let shell: ShellModel
    /// The command whose new keys are being pressed.
    @State private var recording: BrowserCommand?
    @State private var message: String?

    private var look: LookSettings { shell.look }

    var body: some View {
        Section {
            LabeledContent {
                Button("Reset All") {
                    look.changeShortcuts { $0.resetAll() }
                    message = nil
                }
                .disabled(!look.shortcuts.hasChanges)
            } label: {
                Text(message ?? "Click the keys of a command to change them.").font(.callout).foregroundStyle(Theme.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        ForEach(sections, id: \.self) { section in
            Section(section.rawValue) { ForEach(commands(section), id: \.self) { row($0) } }
        }
    }

    private var sections: [BrowserCommand.Section] { BrowserCommand.Section.allCases.filter { !commands($0).isEmpty } }

    /// Without AI there are no commands for it.
    private func commands(_ section: BrowserCommand.Section) -> [BrowserCommand] {
        BrowserCommand.allCases.filter {
            $0.section == section && $0.feature.map(shell.ai.isOn) ?? true
                && ($0.profileNumber == nil || shell.windows?.hasSeveralProfiles == true)
        }
    }

    private func row(_ command: BrowserCommand) -> some View {
        LabeledContent(command.title) {
            HStack(spacing: 6) {
                if look.shortcuts.isChanged(command) {
                    Button {
                        change(command) { $0.reset(command) }
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.borderless).help("Back to the usual keys").accessibilityLabel("Back to the usual keys")
                }
                ShortcutField(label: look.shortcuts[command]?.label, isRecording: recording == command) {
                    recording = recording == command ? nil : command
                    message = recording == nil ? nil : "Press the new keys. Delete removes them, Escape keeps the old ones."
                } press: { event in
                    take(event, for: command)
                }
                .accessibilityLabel("Keys for \(command.title)")
            }
        }
    }

    private func change(_ command: BrowserCommand, _ body: @escaping (inout ShortcutMap) -> BrowserCommand?) {
        var previous: BrowserCommand?
        look.changeShortcuts { previous = body(&$0) }
        message = previous.map { "“\($0.title)” has no keys now, because “\(command.title)” took them." }
    }

    private func change(_ command: BrowserCommand, _ body: @escaping (inout ShortcutMap) -> Void) {
        look.changeShortcuts(body)
        message = nil
    }

    private func take(_ event: NSEvent, for command: BrowserCommand) {
        let isPlain = event.modifierFlags.isDisjoint(with: [.command, .control, .option])
        if isPlain, event.keyCode == 53 {
            recording = nil
            message = nil
        } else if isPlain, event.keyCode == 51 || event.keyCode == 117 {
            recording = nil
            change(command) { $0.set(nil, for: command) }
        } else if let shortcut = Shortcut(event: event) {
            if let problem = shortcut.problem { return message = problem.text }
            recording = nil
            change(command) { $0.set(shortcut, for: command) }
        }
    }
}

/// Shows keys, and waits for new ones after a click.
struct ShortcutField: View {
    let label: String?
    let isRecording: Bool
    let toggle: () -> Void
    let press: (NSEvent) -> Void

    var body: some View {
        Button(action: toggle) {
            Text(isRecording ? "Press keys" : label ?? "None")
                .font(.system(size: 12, weight: .medium)).monospacedDigit()
                .foregroundStyle(isRecording ? Theme.accent : label == nil ? Theme.quiet : Theme.ink)
                .padding(.horizontal, 8).frame(minWidth: 64, minHeight: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isRecording ? Theme.selected : Theme.field)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background { if isRecording { KeyCatcher(press: press) } }
        .accessibilityValue(isRecording ? "Waiting for keys" : label ?? "None")
    }
}

/// Takes the next keys before the menu bar can run them.
private struct KeyCatcher: NSViewRepresentable {
    let press: (NSEvent) -> Void

    final class Coordinator {
        var press: (NSEvent) -> Void = { _ in }
        var monitor: Any?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let coordinator = context.coordinator
        coordinator.press = press
        coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak coordinator] event in
            coordinator?.press(event)
            return nil
        }
        return NSView()
    }

    func updateNSView(_ view: NSView, context: Context) { context.coordinator.press = press }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        if let monitor = coordinator.monitor { NSEvent.removeMonitor(monitor) }
    }
}
