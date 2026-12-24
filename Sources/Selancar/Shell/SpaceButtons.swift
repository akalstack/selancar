import SelancarCore
import SwiftUI

/// Whose window this is. Only there when it makes a difference: with several profiles, and in a private window.
struct SpaceBadge: View {
    let shell: ShellModel
    @State private var isHovering = false
    @Environment(MotionSettings.self) private var motion

    static func isShown(_ shell: ShellModel) -> Bool { shell.space.isPrivate || shell.windows?.hasSeveralProfiles == true }

    var body: some View {
        let _ = WorkCount.built("SpaceBadge")
        let space = shell.space
        Menu {
            if space.isPrivate {
                Text("Private window. It is forgotten when it closes.")
                Divider()
            }
            let all = shell.windows?.profiles.all ?? []
            ForEach(all) { profile in
                let isHere = !space.isPrivate && profile.id == space.profile.id
                Toggle(
                    !isHere && shell.windows?.needsAnswer(profile.id) == true
                        ? "\(profile.displayName), a task needs you" : profile.displayName,
                    isOn: Binding(get: { isHere }, set: { _ in shell.windows?.show(profile.id, from: .pointer) })
                )
            }
            Divider()
            Menu("Open in New Window") {
                ForEach(all.filter { space.isPrivate || $0.id != space.profile.id }) { profile in
                    Button(profile.displayName) { shell.windows?.openApart(profile.id) }
                }
            }
            Button("Profiles…") { shell.openSettings(.profiles) }
        } label: {
            mark.overlay(alignment: .topTrailing) {
                // As on the AI button: something waits, but in another profile.
                if waits {
                    Circle().fill(Theme.accent).frame(width: 7, height: 7).offset(x: 2.5, y: -2.5).transition(.opacity)
                }
            }
            .animation(motion.fade, value: waits)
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
        .hoverLabel(space.isPrivate ? "Private window" : space.profile.displayName)
        .accessibilityLabel(space.isPrivate ? "Private window" : "Profile: \(space.profile.displayName)")
        .accessibilityValue(waits ? "A task in another profile needs you" : "")
    }

    /// A private window knows nothing of what goes on elsewhere.
    private var waits: Bool {
        guard !shell.space.isPrivate, let windows = shell.windows else { return false }
        return windows.profiles.all.contains { $0.id != shell.space.profile.id && windows.needsAnswer($0.id) }
    }

    @ViewBuilder private var mark: some View {
        if shell.space.isPrivate {
            Image(systemName: "eyeglasses").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
        } else {
            ProfileMark(profile: shell.space.profile)
        }
    }
}

/// Another profile for this address, once or always.
struct ProfileMenu: View {
    let shell: ShellModel
    let urls: [URL]

    var body: some View {
        if let windows = shell.windows, windows.hasSeveralProfiles, !shell.space.isPrivate, !urls.isEmpty {
            Menu("Open in Profile") {
                ForEach(windows.otherProfiles(than: shell.space)) { profile in
                    Button("Open in \(profile.displayName)") {
                        for url in urls { windows.open(url, in: profile.id, from: shell) }
                    }
                }
                if urls.count == 1, let site = ProfileList.site(of: urls[0]) {
                    Divider()
                    ForEach(windows.profiles.all) { profile in
                        Toggle(
                            "Always Open \(site) in \(profile.displayName)",
                            isOn: Binding(
                                get: { windows.profiles.sites[site] == profile.id },
                                set: { windows.setHome(of: site, $0 ? profile.id : nil) }))
                    }
                }
            }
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
        let isAsking = !list.held.isEmpty
        IconButton(symbol: isAsking ? "exclamationmark" : "arrow.down", label: "Downloads", iconSize: isRunning ? 10 : 13) {
            shell.showLibrary(.downloads)
        }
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
        .accessibilityValue(
            isAsking
                ? "A file waits for your answer"
                : isRunning ? list.progress.map { "\(Int($0 * 100)) percent" } ?? "Downloading" : "")
    }
}
