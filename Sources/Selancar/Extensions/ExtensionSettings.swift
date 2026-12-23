import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// Settings > Extensions: what is installed, what each may do, and its keys.
struct ExtensionSettings: View {
    let shell: ShellModel
    let center: WindowCenter
    @State private var open: InstalledExtension.ID?

    private static let store = URL(string: "https://chromewebstore.google.com/category/extensions")

    var body: some View {
        let all = shell.space.extensions
        Group {
            if all.isPossible {
                ForEach(all.questions.filter { $0.page == nil }) { question in
                    Section {
                        ExtensionCard(question: question) { all.answer(question, $0) }
                            .frame(height: ExtensionCard.height(question))
                    }
                }
                Section {
                    ForEach(all.list) { item in
                        ExtensionRowView(all: all, item: item, look: shell.look, isOpen: open == item.id) {
                            open = open == item.id ? nil : item.id
                        } show: {
                            visit($0)
                        }
                    }
                    LabeledContent(all.list.isEmpty ? "No extensions yet" : "Find more") {
                        Button("Chrome Web Store") { Self.store.map(visit) }
                    }
                } header: {
                    Text(
                        center.hasSeveralProfiles ? "Extensions of \(shell.space.profile.displayName)" : "Installed")
                } footer: {
                    Text("Extensions can read and change the pages you allow them on. AI cannot open, change or use them.")
                        .modifier(SettingsFooter())
                }
            } else {
                Section {
                    Text("This version of Selancar has no extensions. They need the one with Chromium.")
                        .foregroundStyle(Theme.quiet)
                }
            }
        }
        .task { await all.refresh() }
        .onAppear { all.isListShown = true }
        .onDisappear { all.isListShown = false }
    }

    private func visit(_ url: URL) {
        shell.store.open(url, from: .pointer)
        (shell.stage as? NSView)?.window?.makeKeyAndOrderFront(nil)
    }
}

private struct ExtensionRowView: View {
    let all: Extensions
    let item: InstalledExtension
    let look: LookSettings
    let isOpen: Bool
    let toggle: () -> Void
    let show: (URL) -> Void

    @State private var asksToRemove = false
    @State private var recording: String?
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Button(action: toggle) {
                    HStack(spacing: 10) {
                        icon.frame(width: 28, height: 28).opacity(item.isOn ? 1 : 0.4).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).foregroundStyle(Theme.ink).lineLimit(1)
                            if !item.about.isEmpty {
                                Text(item.about).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(isOpen ? nil : 1)
                                    .fixedSize(horizontal: false, vertical: isOpen)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.quiet)
                            .rotationEffect(.degrees(isOpen ? 90 : 0)).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.name).accessibilityValue(isOpen ? "Open" : "Closed")
                Toggle("\(item.name) is on", isOn: Binding(get: { item.isOn }, set: { all.set(item.id, isOn: $0) }))
                    .toggleStyle(.switch).labelsHidden().disabled(!item.canChange)
            }
            if isOpen { details.padding(.top, 12).padding(.leading, 38) }
        }
        .padding(.vertical, 2)
        .confirmationDialog("Remove \(item.name)?", isPresented: $asksToRemove) {
            Button("Remove", role: .destructive) { all.remove(item.id) }
        } message: {
            Text("Everything it keeps on this Mac is deleted.")
        }
    }

    @ViewBuilder private var icon: some View {
        if let image = NSImage(contentsOfFile: item.icon) {
            Image(nsImage: image).resizable().interpolation(.high)
        } else {
            Image(systemName: "puzzlepiece.extension").font(.system(size: 18)).foregroundStyle(Theme.quiet)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.permissions.isEmpty ? "It needs no permission." : "It can").foregroundStyle(Theme.quiet)
                ForEach(Array(item.permissions.enumerated()), id: \.offset) { _, permission in
                    Text(permission.text).help(permission.details.joined(separator: "\n"))
                }
            }
            .font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
            SwitchRow(
                title: "Show in the toolbar", detail: "Else it is in the menu at the end",
                isOn: !all.choices.hidden.contains(item.id)
            ) { all.set(item.id, isInToolbar: $0) }
            SwitchRow(
                title: "Allow in private windows", detail: "It could remember what you do there", isOn: item.isPrivateAllowed
            ) { all.set(item.id, isPrivateAllowed: $0) }
            ForEach(item.shortcuts) { shortcut in
                LabeledContent {
                    ShortcutField(label: shortcut.keys.isEmpty ? nil : shortcut.keys, isRecording: recording == shortcut.id) {
                        recording = recording == shortcut.id ? nil : shortcut.id
                        message = recording == nil ? nil : "Press the new keys. Delete removes them, Escape keeps the old ones."
                    } press: { event in
                        take(event, for: shortcut)
                    }
                    .accessibilityLabel("Keys for \(shortcut.title)")
                } label: {
                    Text(shortcut.title.isEmpty ? shortcut.command : shortcut.title)
                }
            }
            if let message {
                Text(message).font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Text("Version \(item.version)\(item.isFromStore ? "" : ", not from the store")").font(.system(size: 12))
                    .foregroundStyle(Theme.quiet)
                Spacer(minLength: 0)
                if let options = URL(string: item.options), item.isOn, !item.options.isEmpty {
                    Button("Options") { show(options) }.accessibilityLabel("Options of \(item.name)")
                }
                Button("Remove…") { asksToRemove = true }.disabled(!item.canChange)
                    .accessibilityLabel("Remove \(item.name)")
            }
        }
    }

    private func take(_ event: NSEvent, for shortcut: ExtensionShortcut) {
        let isPlain = event.modifierFlags.isDisjoint(with: [.command, .control, .option])
        if isPlain, event.keyCode == 53 {
            stop()
        } else if isPlain, event.keyCode == 51 || event.keyCode == 117 {
            all.set(item.id, keys: "", for: shortcut.command)
            stop()
        } else if let pressed = Shortcut(event: event) {
            // Selancar's own always come first, so these would never reach the extension.
            if let taken = look.shortcuts.command(for: pressed) {
                message = "Selancar uses these keys for “\(taken.title)”."
            } else if let keys = pressed.extensionKeys, pressed.problem != .reserved {
                all.set(item.id, keys: keys, for: shortcut.command)
                stop()
            } else {
                message = "An extension cannot have these keys."
            }
        }
    }

    private func stop() {
        recording = nil
        message = nil
    }
}
