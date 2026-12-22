import SelancarCore
import SwiftUI

/// Draws the list of the `PickerModel`. It covers the window, but only the list itself takes clicks.
struct PickerView: View {
    let shell: ShellModel

    static let row: CGFloat = 40
    static let heading: CGFloat = 24
    private static let padding: CGFloat = 6
    private static let search: CGFloat = 40
    private static let radius: CGFloat = 14

    /// About eight rows. More of them scroll.
    private static func size(_ picker: PickerModel) -> CGSize {
        switch picker.kind {
        case .providers, nil: return CGSize(width: 270, height: CGFloat(AIProvider.allCases.count) * row + padding * 2)
        case .tabs, .mention:
            let headings = picker.rows.prefix(8).count { $0.heading != nil }
            let list = CGFloat(min(8, max(1, picker.rows.count))) * row + CGFloat(headings) * heading
            // Searching makes the list shorter, but a list that jumps with every letter is hard to read. So the one with
            // a search field keeps the height it opens with.
            return CGSize(width: 400, height: (picker.kind == .tabs ? search + 1 : 0) + list + padding * 2)
        }
    }

    static func frame(in layout: ShellLayout, shell: ShellModel) -> CGRect {
        guard shell.picker.isOpen else { return .zero }
        return layout.picker(at: layout.input(height: shell.inputHeight), size: size(shell.picker))
    }

    var body: some View {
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
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(shell.picker.kind == .providers ? "Who answers" : "Tabs to add")
                    .accessibilityIdentifier(AIMark.prefix + "picker")
            }
        }
    }

    @ViewBuilder private var content: some View {
        if shell.picker.kind == .providers {
            VStack(spacing: 0) {
                ForEach(Array(AIProvider.allCases.enumerated()), id: \.element) { index, provider in
                    ProviderRow(shell: shell, provider: provider, index: index)
                }
            }
            .padding(Self.padding)
        } else {
            VStack(spacing: 0) {
                if shell.picker.kind == .tabs {
                    SearchField(shell: shell).frame(height: Self.search)
                    Rectangle().fill(Theme.hairline).frame(height: 1)
                }
                TabRows(shell: shell, padding: Self.padding)
            }
        }
    }
}

private struct SearchField: View {
    let shell: ShellModel
    @FocusState private var isFocused: Bool

    var body: some View {
        let picker = shell.picker
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet)
                .accessibilityHidden(true)
            TextField("Search tabs", text: Bindable(picker).query)
                .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.ink)
                .focused($isFocused)
                .autocorrectionDisabled()
                .onSubmit {
                    shell.pick(picker.selection)
                    isFocused = true
                }
                .onKeyPress(keys: [.downArrow, .upArrow], phases: [.down, .repeat]) { press in
                    picker.move(by: press.key == .downArrow ? 1 : -1)
                    return .handled
                }
                .onExitCommand { shell.closePicker() }
        }
        .padding(.horizontal, 14)
        .onAppear { isFocused = true }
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
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(picker.rows.enumerated()), id: \.element.id) { index, row in
                            // One view for each row: only then the stack knows its length without making all of them.
                            VStack(spacing: 0) {
                                if let heading = row.heading {
                                    Text(heading).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.quiet)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 10).frame(height: PickerView.heading, alignment: .bottom)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                TabRow(shell: shell, row: row, index: index)
                            }
                        }
                    }
                    .padding(padding)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: picker.selection) { _, selection in
                    if picker.followsSelection, picker.rows.indices.contains(selection) {
                        scroll.scrollTo(picker.rows[selection].id)
                    }
                }
                .onChange(of: picker.query) { if let first = picker.rows.first { scroll.scrollTo(first.id, anchor: .top) } }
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

private struct ProviderRow: View {
    let shell: ShellModel
    let provider: AIProvider
    let index: Int

    var body: some View {
        PickerRow(shell: shell, index: index) {
            ProviderIcon(provider: provider, size: 16).frame(width: 18).opacity(provider.isReady ? 1 : 0.75)
            Text(provider.title).font(.system(size: 13)).foregroundStyle(provider.isReady ? Theme.ink : Theme.quiet).lineLimit(1)
        } trailing: {
            if provider.isReady {
                PickerCheck()
            } else {
                Text("Coming later").font(.system(size: 11)).foregroundStyle(Theme.quiet).fixedSize()
            }
        }
        .disabled(!provider.isReady)
        .accessibilityLabel(provider.isReady ? provider.title : "\(provider.title), coming later")
        .accessibilityAddTraits(provider.isReady ? .isSelected : [])
    }
}

private struct PickerCheck: View {
    var body: some View {
        Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
            .transition(.opacity)
    }
}

private struct PickerRow<Content: View, Trailing: View>: View {
    let shell: ShellModel
    let index: Int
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
            .padding(.horizontal, 10).frame(height: PickerView.row)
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
        if let icon = shell.store.models[id]?.page?.favicon {
            Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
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
                LogoView()
            } else if let image = Self.image(provider, isDark: scheme == .dark) {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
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
        case .demo, .other: return nil
        }
        if let image = images[name] { return image }
        let image = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "Providers").flatMap(
            NSImage.init(contentsOf:))
        images[name] = image
        return image
    }
}
