import NuaCore
import SwiftUI

enum SettingsPage: String, CaseIterable, Identifiable {
    case general, appearance, tabs, privacy, passwords, extensions, ai, gallery, profiles, shortcuts
    var id: Self { self }

    /// They stand together without a heading.
    static let groups: [[Self]] = [
        [.general, .appearance, .tabs], [.privacy, .passwords, .extensions], [.ai, .gallery], [.profiles, .shortcuts],
    ]

    /// What the command bar found is on one of these.
    init(_ place: SettingsPlace) {
        self =
            switch place {
            case .tabs, .sidebar, .earlier, .glance, .siteApps, .sleep, .tabUse: .tabs
            case .privacy, .permissions: .privacy
            case .passwords: .passwords
            case .extensions: .extensions
            case .profiles: .profiles
            case .appearance, .toolbar, .motion: .appearance
            case .search, .quickLinks, .translation, .start, .downloads, .importing, .updates, .language, .defaultBrowser,
                .terminal:
                .general
            case .shortcuts: .shortcuts
            case .macros: .gallery
            case .ai, .otherApps, .replay: .ai
            }
    }

    init?(_ url: URL) {
        if url.isGallery {
            self = .gallery
            return
        }
        // The macros had a page of their own once.
        if url == GalleryAddress.oldMacros {
            self = .gallery
            return
        }
        guard let name = SettingsAddress.page(in: url), let page = Self(rawValue: name) else { return nil }
        self = page
    }

    var address: URL { self == .gallery ? GalleryAddress.part(.discover).url : SettingsAddress.of(rawValue) }

    /// Settings opens where it was used last.
    static var last: Self {
        get {
            let name = Preferences.store.string(forKey: "settingsPage")
            return name == "macros" ? .gallery : name.flatMap(Self.init(rawValue:)) ?? .general
        }
        set { Preferences.store.set(newValue.rawValue, forKey: "settingsPage") }
    }

    var title: String {
        switch self {
        case .general: say("General")
        case .appearance: say("Appearance")
        case .tabs: say("Tabs")
        case .privacy: say("Privacy")
        case .passwords: say("Passwords")
        case .extensions: say("Extensions")
        case .ai: say("AI")
        case .gallery: say("Gallery")
        case .profiles: say("Profiles")
        case .shortcuts: say("Shortcuts")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "circle.lefthalf.filled"
        case .tabs: "square.on.square"
        case .privacy: "hand.raised"
        case .passwords: "key"
        case .extensions: "puzzlepiece.extension"
        case .ai: Destination.Kind.ask.symbol
        case .gallery: BrowserCommand.showGallery.symbol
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
    var gallery = GalleryModel()
    @State private var found = 1

    /// Narrower than this, the list of pages becomes a menu.
    static let roomForList: CGFloat = 620
    static let column: CGFloat = 660
    static let list: CGFloat = 200
    private static let gap: CGFloat = 28

    var body: some View {
        let _ = WorkCount.built("SettingsView")
        let query = model.sought
        GeometryReader { area in
            let isNarrow = area.size.width < Self.roomForList
            // One layout that changes, so nothing typed is lost while the window gets narrower.
            let layout = isNarrow ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
            // Both stand in the middle together, so in a large window they stay beside each other.
            let lead = max(0, (area.size.width - Self.list - Self.gap * 2 - Self.column) / 2)
            layout {
                SettingsList(model: model, isNarrow: isNarrow).padding(.leading, isNarrow ? 0 : lead)
                if model.page == .gallery, query.isEmpty {
                    // It is wider than the other pages, and the list stays where it is.
                    GalleryView(shell: shell, model: gallery)
                } else {
                    ScrollViewReader { scroll in
                        FadingScroll {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(query.isEmpty ? model.page.title : say("Search")).words(20, .semibold)
                                    .foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                                    .padding(.leading, 14).padding(.top, isNarrow ? 16 : 22)
                                if query.isEmpty {
                                    SettingsForm(page: model.page, query: nil) { content(of: model.page) }.id(model.page)
                                } else {
                                    ForEach(SettingsPage.allCases.prefix(model.reached)) { page in
                                        if page == .gallery {
                                            GalleryFound(shell: shell, model: gallery, query: query)
                                        } else {
                                            SettingsForm(page: page, query: query) { content(of: page, isSearch: true) }
                                        }
                                    }
                                    if found == 0, model.reached == SettingsPage.allCases.count {
                                        Text(say("Nothing found for “\(query)”. Try another word.")).words(13)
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
                            if place.isFirst {
                                scroll.scrollTo("top", anchor: .top)
                            } else {
                                scroll.scrollTo(place, anchor: .top)
                            }
                            model.place = nil
                        }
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
        case .gallery: EmptyView()
        case .general: GeneralSettings(shell: shell, center: center)
        case .appearance: AppearanceSettings(shell: shell)
        case .tabs:
            TabSettings(shell: shell)
            SleepSettings(look: shell.look, sites: shell.space.sites, hasClock: shell.space.engine.hasMemorySaver)
            EnergySettings(engine: shell.space.engine)
            TabUseSettings(shell: shell, center: center)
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
    let model: SettingsModel
    let isNarrow: Bool

    var body: some View {
        let _ = WorkCount.built("SettingsList")
        let layout = isNarrow ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        layout {
            SettingsSearchField(model: model)
            if isNarrow {
                ChoiceMenu(say("Part of Settings"), selection: Binding(get: { model.page }, set: { model.open($0) })) {
                    ForEach(SettingsPage.allCases) { Text($0.title).tag($0) }
                }
            } else {
                pages
            }
        }
        .padding(.leading, isNarrow ? 16 : 14).padding(.trailing, isNarrow ? 16 : 0).padding(.top, isNarrow ? 12 : 20)
        .frame(width: isNarrow ? nil : SettingsView.list)
    }

    private var pages: some View {
        SideList(
            label: say("Parts of Settings"), items: SettingsPage.allCases, chosen: { model.page }, open: model.open
        ) { hasRing in
            ForEach(Array(SettingsPage.groups.enumerated()), id: \.offset) { index, group in
                if index > 0 { Color.clear.frame(height: 11).accessibilityHidden(true) }
                ForEach(group) { page in
                    SideListButton(
                        title: page.title, symbol: page.symbol, isChosen: model.page == page && model.sought.isEmpty,
                        hasRing: hasRing
                    ) { model.open(page) }
                }
            }
        }
    }
}

/// Alone in a view, so a letter draws nothing but this field again.
private struct SettingsSearchField: View {
    @Bindable var model: SettingsModel
    @FocusState private var isSearching: Bool

    var body: some View {
        HStack(spacing: 7) {
            Sign("magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.symbol)
                .accessibilityHidden(true)
            PromptField(say("Search settings"), text: $model.query, prompt: say("Search"))
                .textFieldStyle(.plain).words(13).foregroundStyle(Theme.ink).autocorrectionDisabled()
                .labelsHidden().accessibilityLabel(say("Search settings"))
                .focused($isSearching)
                .onExitCommand { model.query = "" }
        }
        .padding(.horizontal, 10).frame(height: 32)
        .background(Rounded(Theme.buttonRadius).fill(Theme.field))
        .onChange(of: model.searches) { isSearching = true }
    }
}

private struct GeneralSettings: View {
    let shell: ShellModel
    let center: WindowCenter

    var body: some View {
        DefaultBrowserSettings(look: shell.look)
        SearchEngineSettings(shell: shell)
        QuickLinkSettings(shell: shell)
        StartSettings(center: center)
        EverydaySettings(shell: shell, center: center)
        PageSettings(engine: shell.space.engine)
        TranslationSettings(sites: shell.space.sites)
        if !shell.space.isPrivate { TerminalSettings(access: center.terminal, profiles: center.profiles) }
        UpdateSettings(updates: center.updates)
        Section { SettingRow(say("Setup")) { Button(say("Show Setup Again")) { shell.openSetup() } } }
    }
}

private struct AppearanceSettings: View {
    let shell: ShellModel

    var body: some View {
        @Bindable var motion = shell.motion
        let look = shell.look
        Section(say("Look")) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120, maximum: 180), spacing: 14)], alignment: .leading, spacing: 14) {
                ForEach(Appearance.allCases) { choice in
                    PictureChoice(name: choice.title, isChosen: look.appearance == choice) {
                        look.set(choice)
                    } picture: {
                        SlantedWindow(sides: choice)
                    }
                }
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .contain).accessibilityLabel(say("Light or dark"))
            .setting(say(search: "Automatic Light Dark"))
        }
        .settings(.appearance)
        Section {
            if shell.space.look.isFixed {
                Text(say("A private window always has the same dark look.")).words(13).foregroundStyle(Theme.quiet)
            } else {
                ThemeGrid(look: shell.space.look).padding(.vertical, 8)
                    .setting(say(search: "Theme Color") + " " + ReadyTheme.allCases.map(\.name).joined(separator: " "))
                ColorRow(look: shell.space.look).setting(say(search: "Your colors gradient direction"))
                SettingRow(say("New tab")) { Button(say("Customize…")) { shell.customize(from: .pointer) } }
                SwitchRow(
                    title: say("Shortcuts below the input"), detail: say("Up to four on a new tab. Customize them there."),
                    isOn: shell.space.look.look.newTab.showsShortcuts
                ) { isOn in shell.space.look.change { $0.newTab.showsShortcuts = isOn } }
            }
        } header: {
            Text(say("Theme"))
        } footer: {
            Text(say("For \(shell.space.profile.displayName) only. Each profile has its own.")).modifier(SettingsFooter())
        }
        .settings(.appearance)
        Section(say("App icon")) {
            AppIconChoice(look: shell.space.look).padding(.vertical, 8)
                .setting(say(search: "App icon Dock") + " " + IconChoice.allCases.map(\.name).joined(separator: " "))
        }
        .settings(.appearance)
        Section(say("Toolbar")) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 152), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(ToolbarButton.allCases) { button in
                    ToolbarChoice(button: button, isOn: look.toolbar.contains(button)) { look.set(button, $0) }
                }
            }
            .padding(.vertical, 8)
            .setting(ToolbarButton.allCases.map(\.title).joined(separator: " "))
            SwitchRow(
                title: say("Color of the page"),
                detail: say("The toolbar has the color of the upper edge of the page. Tabs, sidebar and AI keep the theme."),
                isOn: look.takesPageColor
            ) { look.setTakesPageColor($0) }
        }
        .settings(.toolbar)
        Section {
            SettingPicker(say("Movement"), selection: $motion.choice) {
                ForEach(MotionSettings.Choice.allCases) { Text($0.title).tag($0) }
            }
        } header: {
            Text(say("Motion"))
        } footer: {
            Text(
                DisplayNeeds.shared.reducesMotion
                    ? say("Reduce Motion is on in System Settings, so Nua fades instead of moving.")
                    : say("Automatic uses full motion, and lighter effects on Intel Macs.")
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
                Text(button.title).words(13).lineLimit(1)
                    .foregroundStyle(isOn ? Theme.ink : Theme.quiet)
                Spacer(minLength: 0)
                // Not only by its color.
                Sign("checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.accent)
                    .opacity(isOn ? 1 : 0)
            }
            .padding(.horizontal, 11).frame(height: 34)
            .background(shape.fill(isOn ? Theme.field : isHovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointed { isHovering = $0 }
        .accessibilityRepresentation { Toggle(button.title, isOn: Binding(get: { isOn }, set: set)) }
    }
}

private struct TabSettings: View {
    let shell: ShellModel
    private var look: LookSettings { shell.look }

    var body: some View {
        Section {
            SettingPicker(say("Tabs"), selection: Binding(get: { look.tabs }, set: { look.set($0) }), isSideBySide: true) {
                Text(say("In the sidebar")).tag(TabLayout.vertical)
                Text(say("On top")).tag(TabLayout.horizontal)
            }
            SettingPicker(say("Size"), selection: Binding(get: { look.tabSize }, set: { look.set($0) }), isSideBySide: true) {
                ForEach(TabSize.allCases) { Text($0.title).tag($0) }
            }
        }
        .settings(.tabs)
        if look.tabs == .vertical {
            Section {
                SettingPicker(say("Side"), selection: Binding(get: { look.side }, set: { look.set($0) }), isSideBySide: true) {
                    ForEach(SidebarSide.allCases) { Text($0.title).tag($0) }
                }
                SwitchRow(
                    title: say("Hide the sidebar"), detail: say("It slides out when the pointer reaches the edge"),
                    isOn: look.hidesSidebar
                ) { look.changeHidesSidebar($0) }
            } header: {
                Text(say("Sidebar"))
            } footer: {
                Text(say("Drag its edge to change the width. A double click brings back the usual one.")).modifier(
                    SettingsFooter())
            }
            .settings(.sidebar)
        }
        Section {
            SettingPicker(
                say("Move unused tabs to Earlier"),
                selection: Binding(get: { look.earlierHours }, set: { look.setEarlierHours($0) })
            ) {
                ForEach(LookSettings.earlierChoices, id: \.self) { hours in
                    Text(LookSettings.after(hours: hours)).tag(hours)
                }
            }
            if shell.ai.isOn(.chat) {
                SettingPicker(
                    say("Close tabs AI opened"),
                    selection: Binding(get: { look.taskTabHours }, set: { look.setTaskTabHours($0) })
                ) {
                    ForEach(TaskTabAge.choices, id: \.self) { Text(LookSettings.after(hours: $0)).tag($0) }
                }
            }
            SwitchRow(
                title: say("Float videos when their tab is left"),
                detail: say("A video that plays with sound goes on in a small window, and back into its page when you return"),
                isOn: look.floatsVideos
            ) { look.setFloatsVideos($0) }
            SwitchRow(
                title: say("Suggest groups"), detail: say("Offers to group tabs that came from one search or page"),
                isOn: look.suggestsGroups
            ) { look.setSuggestsGroups($0) }
            AIItem(.tidy, say(search: "automatic tidy"), shell.ai) {
                SwitchRow(
                    title: say("Tidy new tabs automatically"),
                    detail: say("AI groups them by topic, from their titles and sites"),
                    isOn: look.tidiesItself
                ) { look.setTidiesItself($0) }
            }
        } header: {
            Text(say("Tidying"))
        } footer: {
            Text(say("Nothing is closed. Pinned tabs, groups you have open and pages that play sound stay where they are."))
                .modifier(SettingsFooter())
        }
        .settings(.earlier)
        if !shell.space.isPrivate { GlanceSettings(glances: shell.space.glances) }
        if !shell.space.isPrivate, let apps = shell.space.engine.siteApps { SiteAppSettings(engine: apps) }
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
                Button(say("Reset All")) {
                    look.changeShortcuts { $0.resetAll() }
                    message = nil
                }
                .disabled(!look.shortcuts.hasChanges)
            } label: {
                Text(message ?? say("Click the keys of a command to change them.")).words(12).foregroundStyle(Theme.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        ForEach(sections, id: \.self) { section in
            Section(section.title) { ForEach(commands(section), id: \.self) { row($0) } }
        }
        if shell.ai.isOn(.chat) {
            Section(say("Type / in a chat")) {
                ForEach(ChatCommand.allCases, id: \.self) { command in
                    SettingRow(command.names.map { "/" + $0 }.joined(separator: ", ")) {
                        Text(command.about).words(12).foregroundStyle(Theme.quiet)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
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
                    .buttonStyle(.borderless).help(say("Back to the usual keys")).accessibilityLabel(
                        say("Back to the usual keys"))
                }
                ShortcutField(label: look.shortcuts[command]?.label, isRecording: recording == command) {
                    recording = recording == command ? nil : command
                    message = recording == nil ? nil : say("Press the new keys. Delete removes them, Escape keeps the old ones.")
                } press: { event in
                    take(event, for: command)
                }
                .accessibilityLabel(say("Keys for \(command.title)"))
            }
        }
    }

    private func change(_ command: BrowserCommand, _ body: @escaping (inout ShortcutMap) -> BrowserCommand?) {
        var previous: BrowserCommand?
        look.changeShortcuts { previous = body(&$0) }
        message = previous.map { say("“\($0.title)” has no keys now, because “\(command.title)” took them.") }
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
                    Text(isRecording ? say("Press keys") : say("None")).words(12, isRecording ? .medium : .regular)
                        .foregroundStyle(isRecording ? Theme.accent : Theme.quiet)
                }
            }
            .padding(.horizontal, 8).frame(minWidth: 40, minHeight: 28, alignment: .trailing)
            .background(Rounded(Theme.buttonRadius).fill(isRecording ? Theme.selected : isHovering ? Theme.hover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.98))
        // Its words end where the other controls do.
        .padding(.trailing, -8)
        .pointed { isHovering = $0 }
        .background { if isRecording { KeyCatcher(press: press) } }
        .accessibilityValue(isRecording ? say("Waiting for keys") : label ?? say("None"))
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
