import SelancarCore
import SwiftUI

/// Draws the list of the `PickerModel`. It covers the window, but only the list itself takes clicks.
struct PickerView: View {
    let shell: ShellModel

    static let row: CGFloat = 40
    static let heading: CGFloat = 24
    static let padding: CGFloat = 6
    static let search: CGFloat = 40
    private static let radius: CGFloat = 14

    /// About eight rows. More of them scroll.
    private static func size(_ picker: PickerModel) -> CGSize {
        switch picker.kind {
        case .providers: return AIRows.size(picker)
        case .permission: return PermissionRows.size(picker)
        case .add: return CGSize(width: 220, height: CGFloat(picker.additions.count) * row + padding * 2)
        case .connectors: return ConnectorRows.size(picker)
        case .skills: return SkillRows.size(picker)
        case .tabs, .mention, nil:
            let headings = picker.rows.prefix(8).count { $0.heading != nil }
            let list = CGFloat(min(8, max(1, picker.rows.count))) * row + CGFloat(headings) * heading
            // Searching makes the list shorter, but a list that jumps with every letter is hard to read. So the one with
            // a search field keeps the height it opens with.
            return CGSize(width: 400, height: (picker.kind == .tabs ? search + 1 : 0) + list + padding * 2)
        }
    }

    static func frame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        guard shell.picker.isOpen else { return .zero }
        return layout.picker(at: anchor(in: layout, shell: shell), size: size(shell.picker))
    }

    /// The input, or the button of Settings it was opened with.
    static func anchor(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        shell.picker.setting?.button ?? layout.input(height: shell.inputHeight)
    }

    var body: some View {
        let _ = WorkCount.built("PickerView")
        GeometryReader { window in
            let layout = shell.layout(in: window.size)
            if shell.picker.isOpen {
                let frame = Self.frame(in: layout, shell: shell)
                let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                content
                    .frame(width: frame.width, height: frame.height, alignment: .top)
                    .background(FloatingPanel(shape: shape))
                    .clipShape(shape.inset(by: -40))
                    // It arrives with Core Animation, see `StageView.showPicker`.
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
                    .offset(x: frame.minX, y: frame.minY)
                    // The one before fades where it was, and does not become the next one.
                    .id(shell.picker.kind)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(label)
                    .accessibilityIdentifier(AIMark.prefix + "picker")
            }
        }
    }

    private var label: String {
        switch shell.picker.kind {
        case .providers: "Who answers"
        case .permission: "What AI may do"
        case .add: "Add to the question"
        case .connectors: "Connectors this chat may use"
        case .skills: "Skills"
        case .tabs, .mention, nil: "Tabs to add"
        }
    }

    @ViewBuilder private var content: some View {
        switch shell.picker.kind {
        case .providers: AIRows(shell: shell)
        case .permission: PermissionRows(shell: shell)
        case .connectors: ConnectorRows(shell: shell)
        case .skills: SkillRows(shell: shell)
        case .add:
            VStack(spacing: 0) {
                ForEach(Array(shell.picker.additions.enumerated()), id: \.element) { index, addition in
                    PickerRow(shell: shell, index: index) {
                        Image(systemName: addition.symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.quiet)
                            .frame(width: 18)
                        Text(addition.title).font(.system(size: 13)).foregroundStyle(Theme.ink)
                    } trailing: {
                    }
                }
            }
            .padding(Self.padding)
        case .tabs, .mention, nil:
            VStack(spacing: 0) {
                if shell.picker.kind == .tabs {
                    PickerSearch(shell: shell, prompt: "Search tabs").frame(height: Self.search)
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                }
                TabRows(shell: shell, padding: Self.padding)
            }
        }
    }
}

struct PickerSearch: View {
    let shell: ShellModel
    let prompt: String
    @FocusState private var isFocused: Bool

    var body: some View {
        let picker = shell.picker
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet)
                .accessibilityHidden(true)
            PromptField(prompt, text: Bindable(picker).query, prompt: prompt).accessibilityLabel(prompt)
                .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.ink)
                .focused($isFocused)
                .autocorrectionDisabled()
                .onSubmit {
                    picker.search.whenReady { shell.pick(picker.selection) }
                    isFocused = true
                }
                .onKeyPress(keys: [.downArrow, .upArrow], phases: [.down, .repeat]) { press in
                    if Composing.isActive { return .ignored }
                    let step = press.key == .downArrow ? 1 : -1
                    picker.search.whenReady { picker.move(by: step) }
                    return .handled
                }
                .onExitCommand { shell.closePicker() }
        }
        .padding(.horizontal, 14)
        .onAppear { isFocused = true }
    }
}

/// What AI can follow, and below it, always in view, the way to all of them.
private struct SkillRows: View {
    let shell: ShellModel
    static let row: CGFloat = 46
    private static let last: CGFloat = 38, nothing: CGFloat = 32

    static func size(_ picker: PickerModel) -> CGSize {
        let shown = picker.skills.prefix(7), headings = CGFloat(shown.count { $0.heading != nil }) * PickerView.heading
        let list = shown.isEmpty ? 0 : CGFloat(shown.count) * row + headings + PickerView.padding * 2
        let above = picker.searchesSkills ? PickerView.search + 1 : 0
        // With a search field the list keeps its height, or it would jump with every letter.
        let kept = picker.searchesSkills ? 7 * row + PickerView.padding * 2 : 0
        let note = picker.hasNoSkill ? nothing : 0
        return CGSize(width: 420, height: above + max(list + note, kept) + last + 1 + PickerView.padding * 2)
    }

    var body: some View {
        let picker = shell.picker
        VStack(spacing: 0) {
            if picker.searchesSkills {
                PickerSearch(shell: shell, prompt: "Search skills").frame(height: PickerView.search)
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
            if picker.hasNoSkill {
                Text("No skill matches “\(picker.lookedFor)”").font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1)
                    .padding(.horizontal, 16).frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: Self.nothing, alignment: .bottom)
                Spacer(minLength: 0)
            } else {
                list
            }
            Rectangle().fill(Theme.hairline).frame(height: 1)
            PickerRow(shell: shell, index: picker.skills.count, height: Self.last) {
                Image(systemName: picker.hasNoSkill ? "magnifyingglass" : "ellipsis").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.quiet).frame(width: 18)
                Text(picker.hasNoSkill ? "Look in the Gallery" : "Skills and Gallery").font(.system(size: 13))
                    .foregroundStyle(Theme.ink)
            } trailing: {
            }
            .padding(PickerView.padding)
        }
    }

    private var list: some View {
        let picker = shell.picker
        return ScrollViewReader { scroll in
            FadingScroll {
                LazyVStack(spacing: 0) {
                    ForEach(Array(picker.skills.enumerated()), id: \.element.id) { index, row in
                        VStack(spacing: 0) {
                            if let heading = row.heading { PickerHeading(text: heading) }
                            SkillRow(shell: shell, skill: row.skill, index: index)
                        }
                    }
                }
                .padding(PickerView.padding)
            }
            .onChange(of: picker.selection) { old, new in
                if picker.followsSelection {
                    scroll.follow(new, from: old) { picker.skills.indices.contains($0) ? picker.skills[$0].id : nil }
                }
            }
            .onChange(of: picker.skills.first?.id) { _, first in if let first { scroll.scrollTo(first, anchor: .top) } }
        }
    }
}

private struct SkillRow: View {
    let shell: ShellModel
    let skill: SkillItem
    let index: Int

    var body: some View {
        PickerRow(shell: shell, index: index, height: SkillRows.row) {
            Image(systemName: skill.sites.isEmpty ? BrowserCommand.showSkills.symbol : "globe")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(skill.title).font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(skill.about).font(.system(size: 11)).foregroundStyle(Theme.quiet).lineLimit(1)
            }
        } trailing: {
            if let site = skill.sites.first {
                Text(skill.sites.count > 1 ? "\(site) +\(skill.sites.count - 1)" : site).font(.system(size: 11))
                    .foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.middle).frame(maxWidth: 130, alignment: .trailing)
            }
        }
        .accessibilityLabel(([skill.title, skill.about] + skill.sites.map { "for \($0)" }).joined(separator: ", "))
    }
}

/// Above the first row of a part.
struct PickerHeading: View {
    let text: String

    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.quiet)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).frame(height: PickerView.heading, alignment: .bottom)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct TabRows: View {
    let shell: ShellModel
    let padding: CGFloat

    var body: some View {
        let picker = shell.picker
        if picker.rows.isEmpty {
            Text("No tab matches").font(.system(size: 13)).foregroundStyle(Theme.quiet)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { scroll in
                FadingScroll {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(picker.rows.enumerated()), id: \.element.id) { index, row in
                            // One view for each row: only then the stack knows its length without making all of them.
                            VStack(spacing: 0) {
                                if let heading = row.heading { PickerHeading(text: heading) }
                                TabRow(shell: shell, row: row, index: index)
                            }
                        }
                    }
                    .padding(padding)
                }
                .onChange(of: picker.selection) { old, new in
                    if picker.followsSelection {
                        scroll.follow(new, from: old) { picker.rows.indices.contains($0) ? picker.rows[$0].id : nil }
                    }
                }
                .onChange(of: picker.rows.first?.id) { _, first in if let first { scroll.scrollTo(first, anchor: .top) } }
            }
        }
    }
}

private struct TabRow: View {
    let shell: ShellModel
    let row: TabPicker.Row
    let index: Int

    var body: some View {
        let isShared = shell.isShared(row.id)
        // A page can tell its name while the list is open.
        let title = shell.store.tabs[row.id]?.displayTitle ?? row.title
        PickerRow(shell: shell, index: index) {
            TabIcon(shell: shell, id: row.id, name: row.address.isEmpty ? title : row.address, size: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13)).foregroundStyle(Theme.ink)
                Text(row.address).font(.system(size: 11)).foregroundStyle(Theme.quiet)
            }
            .lineLimit(1).truncationMode(.tail)
        } trailing: {
            if isShared { PickerCheck() }
        }
        .accessibilityLabel("\(title), \(row.address)")
        .accessibilityAddTraits(isShared ? .isSelected : [])
        .accessibilityHint(isShared ? "Takes the tab out of the question" : "Adds the tab to the question")
    }
}

struct PickerCheck: View {
    var body: some View {
        Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
            .transition(.opacity)
    }
}

struct PickerRow<Content: View, Trailing: View>: View {
    let shell: ShellModel
    let index: Int
    var height = PickerView.row
    @ViewBuilder let content: Content
    @ViewBuilder let trailing: Trailing

    var body: some View {
        Button {
            shell.picker.point(at: index)
            shell.pick(index)
        } label: {
            HStack(spacing: 10) {
                content
                Spacer(minLength: 0)
                trailing
            }
            .padding(.horizontal, 10).frame(height: height)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(shell.picker.selection == index ? Theme.hover : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.99))
        .onHover { if $0 { shell.picker.point(at: index) } }
    }
}

// MARK: Icons

/// The icon of an open tab, or its letter.
struct TabIcon: View {
    let shell: ShellModel
    let id: TabID
    let name: String
    let size: CGFloat

    var body: some View {
        if shell.store.tabs[id]?.url?.isSettings == true {
            Image(systemName: SettingsPage.general.symbol).font(.system(size: size * 0.85)).foregroundStyle(Theme.quiet)
                .frame(width: size, height: size).accessibilityHidden(true)
        } else if let icon = shell.store.icon(of: id) {
            SitePicture(icon: icon, size: size)
                .accessibilityHidden(true)
        } else {
            SiteTile(name: String(name.prefix { $0 != "/" }), size: size)
        }
    }
}

/// The mark of an AI, in its own colors. A black mark has a light version for the dark theme.
struct ProviderIcon: View {
    let provider: AIProvider
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if provider == .demo {
                Image(systemName: "testtube.2").font(.system(size: size * 0.8)).foregroundStyle(Theme.quiet)
            } else if let image = Self.image(provider, isDark: scheme == .dark) {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else if provider != .other {
                Image(systemName: "terminal").font(.system(size: size * 0.8)).foregroundStyle(Theme.quiet)
            } else {
                Image(systemName: "server.rack").font(.system(size: size * 0.8)).foregroundStyle(Theme.quiet)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private static var images: [String: NSImage] = [:]

    private static func image(_ provider: AIProvider, isDark: Bool) -> NSImage? {
        let name: String
        switch provider {
        case .claude: name = "claude"
        case .codex: name = isDark ? "openai-dark" : "openai"
        case .openCode: name = isDark ? "opencode-dark" : "opencode"
        // Their names stand as plain text until it is clear that their marks may be used.
        case .grokBuild, .antigravity, .muse, .demo, .other: return nil
        }
        if let image = images[name] { return image }
        let image = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "Providers").flatMap(
            NSImage.init(contentsOf:))
        images[name] = image
        return image
    }
}
