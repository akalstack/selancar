import SelancarCore
import SwiftUI

/// The small sign in the toolbar, only there when a new version is ready.
struct UpdateButton: View {
    let updates: UpdateCenter
    @State private var isHovering = false

    var body: some View {
        let version = updates.readyVersion ?? ""
        Menu {
            Text(say("Selancar \(version) is ready"))
            Button(say("Restart to Update")) { updates.restart() }
            Divider()
            Text(say("Your tabs come back. Or just quit later, it updates then."))
        } label: {
            Sign("arrow.down.app").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
                .frame(width: ShellLayout.button, height: ShellLayout.button)
                .background(
                    Rounded(Theme.buttonRadius).fill(isHovering ? Theme.hover : .clear)
                )
                .padding(ShellLayout.buttonReach)
                .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize()
        .onHover { isHovering = $0 }
        .hoverLabel(say("Selancar \(version) is ready"))
        .accessibilityLabel(say("Update ready: Selancar \(version)"))
    }
}

/// Part of General.
struct UpdateSettings: View {
    let updates: UpdateCenter

    var body: some View {
        Section {
            LabeledContent {
                if updates.readyVersion != nil {
                    Button(say("Restart to Update")) { updates.restart() }
                } else if updates.isAvailable {
                    Button(say("Check Now")) { updates.check() }.disabled(isBusy)
                }
            } label: {
                Text("Selancar \(UpdateCenter.currentVersion)")
                Text(detail).words(12).foregroundStyle(Theme.quiet)
            }
            if updates.isAvailable {
                SwitchRow(
                    title: say("Update automatically"), detail: say("Loads in the background, and is there after a restart"),
                    isOn: updates.isAutomatic
                ) { updates.setAutomatic($0) }
            }
        } header: {
            Text(say("Updates"))
        } footer: {
            if updates.isAvailable {
                Text(say("Selancar only asks which version is the newest. It sends nothing about you or your Mac."))
                    .modifier(SettingsFooter())
            }
        }
        .settings(.updates)
    }

    private var isBusy: Bool {
        switch updates.state {
        case .checking, .loading, .preparing: true
        default: false
        }
    }

    private var detail: String {
        guard updates.isAvailable else { return say("This build does not look for updates") }
        return switch updates.state {
        case .idle: updates.isAutomatic ? say("Looks for updates by itself") : say("Only looks for updates when you ask")
        case .checking: say("Checking…")
        case .loading(let part): part.map { say("Loading the update, \(Int($0 * 100)) percent") } ?? say("Loading the update…")
        case .preparing: say("Preparing the update…")
        case .ready(let version): say("Version \(version) is ready. Your tabs come back")
        case .upToDate: say("This is the newest version")
        case .problem(let words): words
        }
    }
}
