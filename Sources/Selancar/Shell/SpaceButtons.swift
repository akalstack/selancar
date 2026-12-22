import SelancarCore
import SwiftUI

/// Whose window this is. Only there when it makes a difference: with several profiles, and in a private window.
struct SpaceBadge: View {
    let shell: ShellModel
    @State private var isHovering = false

    static func isShown(_ shell: ShellModel) -> Bool { shell.space.isPrivate || shell.windows?.hasSeveralProfiles == true }

    var body: some View {
        let _ = WorkCount.built("SpaceBadge")
        let space = shell.space
        Menu {
            if space.isPrivate {
                Text("Private window. It is forgotten when it closes.")
                Divider()
            }
            ForEach(shell.windows?.profiles.all ?? []) { profile in
                Toggle(
                    profile.displayName,
                    isOn: Binding(
                        get: { !space.isPrivate && profile.id == space.profile.id }, set: { _ in shell.windows?.show(profile.id) }
                    )
                )
            }
            Divider()
            Button("Profiles…") { shell.openSettings(.profiles) }
        } label: {
            mark.frame(width: ShellLayout.button, height: ShellLayout.button)
                .background(
                    RoundedRectangle(cornerRadius: Theme.buttonRadius, style: .continuous).fill(isHovering ? Theme.hover : .clear)
                )
                .padding(ShellLayout.buttonReach)
                .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize()
        .onHover { isHovering = $0 }
        .help(space.isPrivate ? "Private window" : space.profile.displayName)
        .accessibilityLabel(space.isPrivate ? "Private window" : "Profile: \(space.profile.displayName)")
    }

    @ViewBuilder private var mark: some View {
        if shell.space.isPrivate {
            Image(systemName: "eyeglasses").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
        } else {
            ProfileMark(profile: shell.space.profile)
        }
    }
}

struct ProfileMark: View {
    let profile: Profile
    var size: CGFloat = 20

    var body: some View {
        let _ = WorkCount.built("ProfileMark")
        let color = Theme.group(profile.color)
        Text(profile.letter).font(.system(size: size * 0.55, weight: .semibold)).foregroundStyle(color)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(color.opacity(0.18)))
            .accessibilityHidden(true)
    }
}

/// There once something was downloaded. A ring shows how far it is.
struct DownloadButton: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let _ = WorkCount.built("DownloadButton")
        let list = shell.space.downloads.list
        let isRunning = !list.running.isEmpty
        IconButton(symbol: "arrow.down", label: "Downloads", iconSize: isRunning ? 10 : 13) { shell.showLibrary(.downloads) }
            .overlay {
                if isRunning {
                    Circle().stroke(Theme.hairline, lineWidth: 2).frame(width: 20, height: 20)
                    Circle().trim(from: 0, to: list.progress ?? 0.25).stroke(
                        Theme.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90)).frame(width: 20, height: 20)
                    .animation(motion.fade, value: list.progress)
                }
            }
            .accessibilityValue(isRunning ? list.progress.map { "\(Int($0 * 100)) percent" } ?? "Downloading" : "")
    }
}
