import SelancarCore
import SelancarEngine
import SwiftUI

/// Every extension that is on, below its button: what it may do here, and which ones stay in the toolbar.
struct ExtensionList: View {
    let shell: ShellModel
    @State private var query = ""
    /// What was changed counts when the page loads again.
    @State private var changed: TabID?

    private static let width: CGFloat = 340
    /// From this many on, looking for one is slower than typing.
    private static let searchFrom = 8
    private static let row: CGFloat = 48

    var body: some View {
        let all = shell.extensions.buttons.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let found = Self.found(query, in: all)
        VStack(alignment: .leading, spacing: 0) {
            if all.count >= Self.searchFrom {
                SearchField(text: $query, prompt: say("Search extensions")).padding(.horizontal, 8).padding(.bottom, 6)
            }
            if found.isEmpty {
                Text(say("Nothing found")).words(13).foregroundStyle(Theme.quiet).padding(12)
            }
            FadingScroll {
                VStack(spacing: 0) {
                    ForEach(found) { button in
                        ExtensionListRow(shell: shell, button: button, height: Self.row) {
                            changed = shell.store.activeID
                        }
                    }
                }
            }
            .frame(height: min(CGFloat(found.count), 8.5) * Self.row)
            if let changed, changed == shell.store.activeID {
                HStack(spacing: 8) {
                    Text(say("It counts once the page loads again.")).words(12).foregroundStyle(Theme.quiet)
                    Spacer(minLength: 0)
                    Button(say("Reload")) {
                        self.changed = nil
                        shell.store.activePage?.engine.reload()
                    }
                    .buttonStyle(.quiet)
                }
                .padding(.horizontal, 12).padding(.top, 8)
            }
            Button(say("Extension Settings")) {
                shell.extensions.isListOpen = false
                shell.openSettings(.extensions)
            }
            .buttonStyle(.quiet).padding(.horizontal, 8).padding(.top, 8)
        }
        .padding(.vertical, 8)
        .frame(width: Self.width)
        .background(Theme.input)
    }

    static func found(_ query: String, in all: [ExtensionButton]) -> [ExtensionButton] {
        let words = query.trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? all : all.filter { $0.name.localizedStandardContains(words) }
    }
}

private struct ExtensionListRow: View {
    let shell: ShellModel
    let button: ExtensionButton
    let height: CGFloat
    let didChange: () -> Void
    @State private var isHovering = false

    var body: some View {
        let all = shell.space.extensions, isKept = all.kept.contains(button.id)
        HStack(spacing: 8) {
            Button {
                shell.extensions.pressInList(button.id)
            } label: {
                HStack(spacing: 10) {
                    ExtensionIcon(button: button, size: 24).opacity(button.isEnabled ? 1 : 0.4)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 6) {
                            Text(button.name).words(13).foregroundStyle(Theme.ink).lineLimit(1)
                            if !button.badge.isEmpty {
                                Text(button.badge.prefix(4)).words(11, .semibold).foregroundStyle(Theme.accent).fixedSize()
                            }
                        }
                        if !button.canChangeAccess {
                            Text(Self.words(button.access)).words(11).foregroundStyle(Theme.quiet).lineLimit(1)
                        } else {
                            // The menu below stands here.
                            Color.clear.frame(height: 14)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(button.name)
            .accessibilityValue([Self.words(button.access), button.badge].filter { !$0.isEmpty }.joined(separator: ", "))
            .overlay(alignment: .bottomLeading) { if button.canChangeAccess { access.offset(x: 34, y: 1) } }
            IconButton(
                symbol: isKept ? "pin.fill" : "pin",
                label: isKept
                    ? say("Remove from toolbar")
                    : all.kept.isFull ? say("Three are in the toolbar already") : say("Keep in toolbar"),
                iconSize: 12
            ) {
                all.set(button.id, isKept: !isKept)
            }
            .disabled(!isKept && all.kept.isFull)
            .accessibilityLabel(
                isKept ? say("Remove \(button.name) from the toolbar") : say("Keep \(button.name) in the toolbar"))
        }
        .padding(.leading, 12).padding(.trailing, 8).frame(height: height)
        .background { if isHovering { Rounded(Theme.buttonRadius).fill(Theme.hover).padding(.horizontal, 6) } }
        .onHover { isHovering = $0 }
    }

    /// What it may do on this site.
    private var access: some View {
        Menu {
            choice(.reads, say("Read this site"))
            choice(.onClick, button.access == .readsAll ? say("Only when clicked, on every site") : say("Only when clicked"))
            choice(.off, say("Keep it off here"))
        } label: {
            HStack(spacing: 4) {
                Text(Self.words(button.access)).words(11)
                Sign("chevron.down").font(.system(size: 7, weight: .semibold))
            }
            .foregroundStyle(Theme.quiet).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel(say("What \(button.name) may do on this site")).accessibilityValue(Self.words(button.access))
    }

    private func choice(_ access: ExtensionAccess, _ title: String) -> some View {
        let isChosen = access == button.access || (access == .reads && button.access == .readsAll)
        // In a menu macOS draws the check mark, and VoiceOver says it.
        let isOn = Binding {
            isChosen
        } set: { _ in
            guard !isChosen else { return }
            shell.extensions.set(access, of: button.id)
            didChange()
        }
        return Toggle(title, isOn: isOn)
    }

    static func words(_ access: ExtensionAccess) -> String {
        switch access {
        case .none: say("Not on this page")
        case .onClick: say("Only when clicked")
        case .reads: say("Can read this site")
        case .readsAll: say("Can read this site and all others")
        case .off: say("Off here")
        }
    }
}
