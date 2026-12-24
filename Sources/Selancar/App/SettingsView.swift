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
            case .search, .quickLinks, .start, .downloads, .importing, .updates: .general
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

extension SettingsPlace {
    /// Nothing of its page is above it.
    fileprivate var isFirst: Bool {
        switch self {
        case .search, .appearance, .tabs, .privacy, .passwords, .extensions, .ai, .profiles, .shortcuts: true
        default: false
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
    static let column: CGFloat = 660
    static let list: CGFloat = 200
    private static let gap: CGFloat = 28

    var body: some View {
        let _ = WorkCount.built("SettingsView")
        let query = model.query.trimmingCharacters(in: .whitespaces)
        GeometryReader { area in
            let isNarrow = area.size.width < Self.roomForList
            // One layout that changes, so nothing typed is lost while the window gets narrower.
            let layout = isNarrow ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
            // Both stand in the middle together, so in a large window they stay beside each other.
            let lead = max(0, (area.size.width - Self.list - Self.gap * 2 - Self.column) / 2)
            layout {
                SettingsList(model: model, isNarrow: isNarrow).padding(.leading, isNarrow ? 0 : lead)
                ScrollViewReader { scroll in
                    FadingScroll {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(query.isEmpty ? model.page.title : "Search").words(20, .semibold)
                                .foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                                .padding(.leading, 14).padding(.top, isNarrow ? 16 : 22)
                            if query.isEmpty {
                                SettingsForm(page: model.page, query: nil) { content(of: model.page) }.id(model.page)
                            } else {
                                ForEach(SettingsPage.allCases) { page in
                                    SettingsForm(page: page, query: query) { content(of: page, isSearch: true) }
                                }
                                if found == 0 {
                                    Text("Nothing found for “\(query)”. Try another word.").words(13)
                                        .foregroundStyle(Theme.quiet).padding(.leading, 14).padding(.top, 18)
                                }
                            }
                        }
                        .onPreferenceChange(FoundSettings.self) { count in MainActor.assumeIsolated { found = count } }
                        .frame(maxWidth: Self.column, alignment: .leading)
                        .padding(.horizontal, isNarrow ? 16 : Self.gap).padding(.bottom, 40)
                        .frame(maxWidth: .infinity, alignment: isNarrow ? .center : .leading)
                        .id("top")
                    }
                    .onChange(of: model.page) { scroll.scrollTo("top", anchor: .top) }
                    .task(id: model.place) {
                        guard let place = model.place else { return }
                        // The page has to be laid out first.
                        try? await Task.sleep(for: .milliseconds(50))
                        // The first part of a page is the page itself, with its title.
                        if place.isFirst { scroll.scrollTo("top", anchor: .top) } else { scroll.scrollTo(place, anchor: .top) }
                        model.place = nil
                    }
                }
            }
        }
        .buttonStyle(.quiet)
        .pageGround()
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
        case .passwords: PasswordSettings(shell: shell, center: center).keepingPeopleSafe()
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
                Sign("magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.symbol)
                    .accessibilityHidden(true)
                PromptField("Search settings", text: $model.query, prompt: "Search")
                    .textFieldStyle(.plain).words(13).foregroundStyle(Theme.ink).autocorrectionDisabled()
                    .labelsHidden().accessibilityLabel("Search settings")
                    .focused($isSearching)
                    .onExitCommand { model.query = "" }
            }
            .padding(.horizontal, 10).frame(height: 32)
            .background(Rounded(Theme.buttonRadius).fill(Theme.field))
            if isNarrow {
                ChoiceMenu("Part of Settings", selection: Binding(get: { model.page }, set: { model.open($0) })) {
                    ForEach(SettingsPage.allCases) { Text($0.title).tag($0) }
                }
            } else {
                pages
            }
        }
        .padding(.leading, isNarrow ? 16 : 14).padding(.trailing, isNarrow ? 16 : 0).padding(.top, isNarrow ? 12 : 20)
        .frame(width: isNarrow ? nil : SettingsView.list)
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
        let shape = Rounded(Theme.buttonRadius)
        Button(action: action) {
            HStack(spacing: 10) {
                Sign(page.symbol).font(.system(size: 13)).frame(width: 18)
                    .foregroundStyle(isChosen ? Theme.ink : Theme.symbol)
                Text(page.title).words(13, isChosen ? .medium : .regular).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).frame(height: 32)
            .background(shape.fill(isChosen ? Theme.field : isHovering ? Theme.hover : .clear))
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
        SearchEngineSettings(shell: shell)
        QuickLinkSettings(shell: shell)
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
                    PictureChoice(name: choice.rawValue.capitalized, isChosen: look.appearance == choice) {
                        look.set(choice)
                    } picture: {
                        SlantedWindow(sides: choice)
                    }
                }
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain).accessibilityLabel("Light or dark")
            .setting("Automatic Light Dark")
        }
        .settings(.appearance)
        Section {
            if shell.space.look.isFixed {
                Text("A private window always has the same dark look.").words(13).foregroundStyle(Theme.quiet)
            } else {
                ThemeGrid(look: shell.space.look).padding(.vertical, 8)
                    .setting("Theme Color " + ReadyTheme.allCases.map(\.name).joined(separator: " "))
                ColorRow(look: shell.space.look).setting("Your colors gradient direction")
                SettingRow("New tab") { Button("Customize…") { shell.customize(from: .pointer) } }
            }
        } header: {
            Text("Theme")
        } footer: {
            Text("For \(shell.space.profile.displayName) only. Each profile has its own.").modifier(SettingsFooter())
        }
        .settings(.appearance)
        Section("App icon") {
            AppIconChoice(look: shell.space.look).padding(.vertical, 8)
                .setting("App icon Dock " + IconChoice.allCases.map(\.name).joined(separator: " "))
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

/// The button as it stands in the toolbar, with its name.
private struct ToolbarChoice: View {
    let button: ToolbarButton
    let isOn: Bool
    let set: (Bool) -> Void
    @State private var isHovering = false

    var body: some View {
        let shape = Rounded(Theme.buttonRadius)
        Button {
            set(!isOn)
        } label: {
            HStack(spacing: 8) {
                Sign(button.command.symbol).font(.system(size: 13)).frame(width: 18)
                    .foregroundStyle(isOn ? Theme.accent : Theme.symbol)
                Text(button.title).words(13, isOn ? .medium : .regular).lineLimit(1)
                    .foregroundStyle(isOn ? Theme.ink : Theme.quiet)
                Spacer(minLength: 0)
                // Not only by its color.
                Sign("checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.accent)
                    .opacity(isOn ? 1 : 0)
            }
            .padding(.horizontal, 11).frame(height: 34)
            .background(shape.fill(isOn ? Theme.highlight : isHovering ? Theme.hover : .clear))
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
            SettingPicker("Tabs", selection: Binding(get: { look.tabs }, set: { look.set($0) }), isSideBySide: true) {
                Text("In the sidebar").tag(TabLayout.vertical)
                Text("On top").tag(TabLayout.horizontal)
            }
            SettingPicker("Size", selection: Binding(get: { look.tabSize }, set: { look.set($0) }), isSideBySide: true) {
                ForEach(TabSize.allCases) { Text($0.rawValue.capitalized).tag($0) }
            }
        }
        .settings(.tabs)
        if look.tabs == .vertical {
            Section {
                SettingPicker("Side", selection: Binding(get: { look.side }, set: { look.set($0) }), isSideBySide: true) {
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
                Text(message ?? "Click the keys of a command to change them.").words(12).foregroundStyle(Theme.quiet)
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
                        Sign("arrow.counterclockwise")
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
    @State private var isHovering = false

    var body: some View {
        Button(action: toggle) {
            Group {
                if let label, !isRecording {
                    KeyCaps(keys: label)
                } else {
                    Text(isRecording ? "Press keys" : "None").words(12, isRecording ? .medium : .regular)
                        .foregroundStyle(isRecording ? Theme.accent : Theme.quiet)
                }
            }
            .padding(.horizontal, isRecording ? 8 : 4).frame(minWidth: 40, minHeight: 28, alignment: .trailing)
            .background(Rounded(Theme.buttonRadius).fill(isRecording ? Theme.selected : isHovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .onHover { isHovering = $0 }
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
