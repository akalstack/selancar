import SelancarCore
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, appearance, tabs, privacy, passwords, extensions, ai, profiles, shortcuts
    var id: Self { self }

    /// They stand together without a heading.
    static let groups: [[Self]] = [
        [.general, .appearance, .tabs], [.privacy, .passwords, .extensions], [.ai], [.profiles, .shortcuts],
    ]

    /// What the command bar found is on one of these.
    init(_ place: SettingsPlace) {
        self =
            switch place {
            case .tabs, .sidebar, .earlier, .sleep: .tabs
            case .privacy, .permissions: .privacy
            case .passwords: .passwords
            case .extensions: .extensions
            case .profiles: .profiles
            case .appearance, .toolbar, .motion: .appearance
            case .start, .downloads, .importing, .updates: .general
            case .shortcuts: .shortcuts
            case .ai: .ai
            }
    }

    init?(_ url: URL) {
        guard let name = SettingsAddress.page(in: url), let page = Self(rawValue: name) else { return nil }
        self = page
    }

    var address: URL { SettingsAddress.of(rawValue) }

    /// Settings opens where it was used last.
    static var last: Self {
        get { Preferences.store.string(forKey: "settingsPage").flatMap(Self.init(rawValue:)) ?? .general }
        set { Preferences.store.set(newValue.rawValue, forKey: "settingsPage") }
    }

    var title: String { self == .ai ? "AI" : rawValue.capitalized }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "circle.lefthalf.filled"
        case .tabs: "square.on.square"
        case .privacy: "hand.raised"
        case .passwords: "key"
        case .extensions: "puzzlepiece.extension"
        case .ai: Destination.Kind.ask.symbol
        case .profiles: "person.crop.circle"
        case .shortcuts: "keyboard"
        }
    }
}

struct SettingsView: View {
    let shell: ShellModel
    let center: WindowCenter
    let model: SettingsModel
    @State private var found = 1

    /// Narrower than this, the list of pages becomes a menu.
    static let roomForList: CGFloat = 620
    static let column: CGFloat = 760

    var body: some View {
        let _ = WorkCount.built("SettingsView")
        let query = model.query.trimmingCharacters(in: .whitespaces)
        GeometryReader { area in
            let isNarrow = area.size.width < Self.roomForList
            // One layout that changes, so nothing typed is lost while the window gets narrower.
            let layout = isNarrow ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
            layout {
                SettingsList(model: model, isNarrow: isNarrow)
                ScrollViewReader { scroll in
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(query.isEmpty ? model.page.title : "Search").font(.system(size: 26, weight: .semibold))
                                .foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                                .padding(.top, isNarrow ? 12 : 24)
                            if query.isEmpty {
                                SettingsForm(page: model.page, query: nil) { content(of: model.page) }.id(model.page)
                            } else {
                                ForEach(SettingsPage.allCases) { page in
                                    SettingsForm(page: page, query: query) { content(of: page, isSearch: true) }
                                }
                                if found == 0 {
                                    Text("Nothing found for “\(query)”. Try another word.").font(.system(size: 13))
                                        .foregroundStyle(Theme.quiet).padding(.top, 18)
                                }
                            }
                        }
                        .onPreferenceChange(FoundSettings.self) { count in MainActor.assumeIsolated { found = count } }
                        .frame(maxWidth: Self.column, alignment: .leading)
                        .padding(.horizontal, isNarrow ? 18 : 28).padding(.bottom, 40)
                        .frame(maxWidth: .infinity)
                        .id("top")
                    }
                    .onChange(of: model.page) { scroll.scrollTo("top", anchor: .top) }
                    .task(id: model.place) {
                        guard let place = model.place else { return }
                        // The page has to be laid out first.
                        try? await Task.sleep(for: .milliseconds(50))
                        scroll.scrollTo(place, anchor: .top)
                        model.place = nil
                    }
                }
            }
        }
        .buttonStyle(.quiet)
        .background(Theme.surface)
        .tint(Theme.accent)
        // Changing the page is instant.
        .transaction(value: model.page) { $0.animation = nil }
    }

    @ViewBuilder private func content(of page: SettingsPage, isSearch: Bool = false) -> some View {
        switch page {
        case .general: GeneralSettings(shell: shell, center: center)
        case .appearance: AppearanceSettings(shell: shell)
        case .tabs:
            TabSettings(shell: shell)
            SleepSettings(look: shell.look, sites: shell.space.sites, hasClock: shell.space.engine.hasMemorySaver)
        case .privacy:
            PrivacySettings(shell: shell, center: center)
            if isSearch, shell.space.engine.choices != nil { EngineSettingRows(shell: shell) }
        case .passwords: PasswordSettings(shell: shell, center: center)
        case .extensions: ExtensionSettings(shell: shell, center: center)
        case .profiles: ProfileSettings(shell: shell, center: center)
        case .shortcuts: ShortcutSettings(shell: shell)
        case .ai: AISettingsView(shell: shell)
        }
    }
}

/// The search and the pages below it. With little room the pages are a menu beside the search.
private struct SettingsList: View {
    @Bindable var model: SettingsModel
    let isNarrow: Bool
    @FocusState private var isSearching: Bool
    @FocusState private var isInList: Bool

    var body: some View {
        let layout = isNarrow ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        layout {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet)
                    .accessibilityHidden(true)
                PromptField("Search settings", text: $model.query, prompt: "Search")
                    .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.ink).autocorrectionDisabled()
                    .labelsHidden().accessibilityLabel("Search settings")
                    .focused($isSearching)
                    .onExitCommand { model.query = "" }
            }
            .padding(.horizontal, 9).frame(height: 31)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.field))
            if isNarrow {
                Picker("Part of Settings", selection: Binding(get: { model.page }, set: { model.open($0) })) {
                    ForEach(SettingsPage.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().fixedSize()
            } else {
                pages
            }
        }
        .padding(.leading, isNarrow ? 18 : 14).padding(.trailing, isNarrow ? 18 : 6).padding(.top, isNarrow ? 12 : 20)
        .frame(width: isNarrow ? nil : 200)
        .onChange(of: model.searches) { isSearching = true }
    }

    private var pages: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(SettingsPage.groups.enumerated()), id: \.offset) { index, group in
                if index > 0 { Color.clear.frame(height: 11).accessibilityHidden(true) }
                ForEach(group) { page in
                    SettingsPageButton(
                        page: page, isChosen: model.page == page && model.query.isEmpty,
                        hasRing: isInList && KeyboardRing.shared.isShown
                    ) {
                        model.open(page)
                    }
                }
            }
        }
        .focusable().focusEffectDisabled().focused($isInList)
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            let all = SettingsPage.allCases, now = all.firstIndex(of: model.page) ?? 0
            let next = now + (press.key == .downArrow ? 1 : -1)
            if all.indices.contains(next) { model.open(all[next]) }
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Parts of Settings")
    }
}

private struct SettingsPageButton: View {
    let page: SettingsPage
    let isChosen: Bool
    /// The keyboard is in the list, and was used to move there.
    let hasRing: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: page.symbol).font(.system(size: 13)).frame(width: 18)
                    .foregroundStyle(isChosen ? Theme.accent : Theme.quiet)
                Text(page.title).font(.system(size: 13, weight: isChosen ? .semibold : .regular)).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).frame(height: 32)
            .background(shape.fill(isChosen ? Theme.selected : isHovering ? Theme.hover : .clear))
            .overlay { if isChosen, hasRing { shape.strokeBorder(Theme.accent, lineWidth: 2) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct GeneralSettings: View {
    let shell: ShellModel
    let center: WindowCenter

    var body: some View {
        EverydaySettings(shell: shell, center: center)
        PageSettings(engine: shell.space.engine)
        UpdateSettings(updates: center.updates)
        Section { SettingRow("Setup") { Button("Show Setup Again") { shell.openSetup() } } }
    }
}

private struct AppearanceSettings: View {
    let shell: ShellModel

    var body: some View {
        @Bindable var motion = shell.motion
        let look = shell.look
        Section("Look") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120, maximum: 180), spacing: 14)], alignment: .leading, spacing: 14) {
                ForEach(Appearance.allCases) { choice in
                    LookPicture(look: choice, isChosen: look.appearance == choice) { look.set(choice) }
                }
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain).accessibilityLabel("Light or dark")
            .setting("Automatic Light Dark")
        }
        .settings(.appearance)
        Section("Toolbar") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(ToolbarButton.allCases) { button in
                    ToolbarChoice(button: button, isOn: look.toolbar.contains(button)) { look.set(button, $0) }
                }
            }
            .padding(.vertical, 8)
            .setting(ToolbarButton.allCases.map(\.title).joined(separator: " "))
        }
        .settings(.toolbar)
        Section {
            SettingPicker("Movement", selection: $motion.choice) {
                ForEach(MotionSettings.Choice.allCases) { Text($0.rawValue.capitalized).tag($0) }
            }
            SwitchRow(title: "Slow motion", detail: "Plays every movement six times slower", isOn: motion.isSlow) {
                motion.isSlow = $0
            }
        } header: {
            Text("Motion")
        } footer: {
            Text(
                DisplayNeeds.shared.reducesMotion
                    ? "Reduce Motion is on in System Settings, so Selancar fades instead of moving."
                    : "Automatic uses full motion, and lighter effects on Intel Macs."
            )
            .modifier(SettingsFooter())
        }
        .settings(.motion)
    }
}

/// The Selancar window in small, in the real colors of that look.
private struct LookPicture: View {
    let look: Appearance
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    if look != .dark { window.environment(\.colorScheme, .light) }
                    if look != .light { window.environment(\.colorScheme, .dark).clipShape(Slanted(isWhole: look == .dark)) }
                }
                .frame(height: 84).clipShape(shape).overlay(shape.strokeBorder(Theme.hairline))
                .padding(3)
                .overlay {
                    if isChosen {
                        RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2)
                    }
                }
                Text(look.rawValue.capitalized).font(.system(size: 13, weight: isChosen ? .semibold : .regular))
                    .foregroundStyle(isChosen ? Theme.ink : Theme.quiet).padding(.leading, 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(OneOfSeveral(name: look.rawValue.capitalized, isChosen: isChosen, choose: choose))
    }

    private var window: some View {
        HStack(spacing: 5) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(0..<3) { row in
                    Capsule().fill(row == 1 ? Theme.accent : Theme.quiet.opacity(0.35)).frame(height: 5)
                }
                Spacer(minLength: 0)
            }
            .padding(6).frame(width: 40).background(RoundedRectangle(cornerRadius: 5).fill(Theme.panel))
            RoundedRectangle(cornerRadius: 5).fill(Theme.surface)
        }
        .padding(6).background(Theme.chrome)
    }

    /// The right part, cut at a slant, so both looks are seen at once.
    nonisolated private struct Slanted: Shape {
        let isWhole: Bool
        func path(in area: CGRect) -> Path {
            guard !isWhole else { return Path(area) }
            return Path { path in
                path.move(to: CGPoint(x: area.width * 0.58, y: 0))
                path.addLine(to: CGPoint(x: area.maxX, y: 0))
                path.addLine(to: CGPoint(x: area.maxX, y: area.maxY))
                path.addLine(to: CGPoint(x: area.width * 0.42, y: area.maxY))
                path.closeSubpath()
            }
        }
    }
}

/// A picture that is a radio button for VoiceOver.
private struct OneOfSeveral: ViewModifier {
    let name: String
    let isChosen: Bool
    let choose: () -> Void

    func body(content: Content) -> some View {
        content.accessibilityRepresentation {
            Picker(name, selection: Binding(get: { isChosen }, set: { if $0 { choose() } })) { Text(name).tag(true) }
                .pickerStyle(.radioGroup).labelsHidden()
        }
    }
}

/// The button as it stands in the toolbar, with its name.
private struct ToolbarChoice: View {
    let button: ToolbarButton
    let isOn: Bool
    let set: (Bool) -> Void
    @State private var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        Button {
            set(!isOn)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: button.command.symbol).font(.system(size: 13)).frame(width: 18)
                    .foregroundStyle(isOn ? Theme.accent : Theme.quiet)
                Text(button.title).font(.system(size: 13, weight: isOn ? .medium : .regular)).lineLimit(1)
                    .foregroundStyle(isOn ? Theme.ink : Theme.quiet)
                Spacer(minLength: 0)
                // Not only by its color.
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.accent)
                    .opacity(isOn ? 1 : 0)
            }
            .padding(.horizontal, 11).frame(height: 34)
            .background(shape.fill(isOn ? Theme.selected : isHovering ? Theme.hover : Theme.field))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityRepresentation { Toggle(button.title, isOn: Binding(get: { isOn }, set: set)) }
    }
}

private struct TabSettings: View {
    let shell: ShellModel
    private var look: LookSettings { shell.look }

    var body: some View {
        Section {
            SettingPicker("Tabs", selection: Binding(get: { look.tabs }, set: { look.set($0) })) {
                Text("In the sidebar").tag(TabLayout.vertical)
                Text("On top").tag(TabLayout.horizontal)
            }
            SettingPicker("Size", selection: Binding(get: { look.tabSize }, set: { look.set($0) })) {
                ForEach(TabSize.allCases) { Text($0.rawValue.capitalized).tag($0) }
            }
        }
        .settings(.tabs)
        if look.tabs == .vertical {
            Section {
                SettingPicker("Side", selection: Binding(get: { look.side }, set: { look.set($0) })) {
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
            .settings(.sidebar)
        }
        Section {
            SettingPicker(
                "Move unused tabs to Earlier", selection: Binding(get: { look.earlierDays }, set: { look.setEarlierDays($0) })
            ) {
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
        .settings(.earlier)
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
        SettingRow(command.title) {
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
