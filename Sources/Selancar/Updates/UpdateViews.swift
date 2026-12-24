import SelancarCore
import SwiftUI

/// The small sign in the toolbar, only there when a new version is ready.
struct UpdateButton: View {
    let updates: UpdateCenter
    @State private var isHovering = false

    var body: some View {
        let version = updates.readyVersion ?? ""
        Menu {
            Text("Selancar \(version) is ready")
            Button("Restart to Update") { updates.restart() }
            Divider()
            Text("Your tabs come back. Or just quit later, it updates then.")
        } label: {
            Image(systemName: "arrow.down.app").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
                .frame(width: ShellLayout.button, height: ShellLayout.button)
                .background(
                    RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous).fill(isHovering ? Theme.hover : .clear)
                )
                .padding(ShellLayout.buttonReach)
                .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize()
        .onHover { isHovering = $0 }
        .hoverLabel("Selancar \(version) is ready")
        .accessibilityLabel("Update ready: Selancar \(version)")
    }
}

/// Part of General.
struct UpdateSettings: View {
    let updates: UpdateCenter

    var body: some View {
        Section {
            LabeledContent {
                if updates.readyVersion != nil {
                    Button("Restart to Update") { updates.restart() }
                } else if updates.isAvailable {
                    Button("Check Now") { updates.check() }.disabled(isBusy)
                }
            } label: {
                Text("Selancar \(UpdateCenter.currentVersion)")
                Text(detail).font(.system(size: 12)).foregroundStyle(Theme.quiet)
            }
            if updates.isAvailable {
                SwitchRow(
                    title: "Update automatically", detail: "Loads in the background, and is there after a restart",
                    isOn: updates.isAutomatic
                ) { updates.setAutomatic($0) }
            }
        } header: {
            Text("Updates")
        } footer: {
            if updates.isAvailable {
                Text("Selancar only asks which version is the newest. It sends nothing about you or your Mac.")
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
        guard updates.isAvailable else { return "This build does not look for updates" }
        return switch updates.state {
        case .idle: updates.isAutomatic ? "Looks for updates by itself" : "Only looks for updates when you ask"
        case .checking: "Checking…"
        case .loading(let part): part.map { "Loading the update, \(Int($0 * 100)) percent" } ?? "Loading the update…"
        case .preparing: "Preparing the update…"
        case .ready(let version): "Version \(version) is ready. Your tabs come back"
        case .upToDate: "This is the newest version"
        case .problem(let words): words
        }
    }
}
