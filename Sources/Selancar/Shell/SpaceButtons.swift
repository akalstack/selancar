import SelancarCore
import SwiftUI

/// Whose window this is, before the tabs on top or in the toolbar: a private one, or one of several profiles whose letters
/// need a list.
struct SpaceBadge: View {
    let shell: ShellModel
    /// Room for the sign and the word, in buttons.
    static let privatePlaces = 3
    @State private var isHovering = false
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let _ = WorkCount.built("SpaceBadge")
        let space = shell.space
        Menu {
            if space.isPrivate {
                Text(say("Private window. It is forgotten when it closes."))
                Divider()
            }
            let all = shell.windows?.profiles.all ?? []
            ForEach(all) { profile in
                let isHere = !space.isPrivate && profile.id == space.profile.id
                Toggle(
                    !isHere && shell.windows?.needsAnswer(profile.id) == true
                        ? say("\(profile.displayName), a task needs you") : profile.displayName,
                    isOn: Binding(get: { isHere }, set: { _ in shell.windows?.show(profile.id, from: .pointer) })
                )
            }
            Divider()
            Menu(say("Open in New Window")) {
                ForEach(all.filter { space.isPrivate || $0.id != space.profile.id }) { profile in
                    Button(profile.displayName) { shell.windows?.openApart(profile.id) }
                }
            }
            Button(say("Profiles…")) { shell.openSettings(.profiles) }
        } label: {
            mark.overlay(alignment: .topTrailing) {
                // As on the AI button: something waits, but in another profile.
                if waits {
                    Circle().fill(Theme.accent).frame(width: 7, height: 7).offset(x: 2.5, y: -2.5).transition(.opacity)
                }
            }
            .animation(motion.fade, value: waits)
            .frame(width: width, height: ShellLayout.button)
            .background { if isHovering { Rounded(Theme.buttonRadius).fill(Theme.hover) } }
            .padding(ShellLayout.buttonReach)
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize()
        .onHover { isHovering = $0 }
        .hoverLabel(space.isPrivate ? say("Private window") : space.profile.displayName)
        .accessibilityLabel(space.isPrivate ? say("Private window") : say("Profile: \(space.profile.displayName)"))
        .accessibilityValue(waits ? say("A task in another profile needs you") : "")
    }

    /// A private window knows nothing of what goes on elsewhere.
    private var waits: Bool {
        guard !shell.space.isPrivate, let windows = shell.windows else { return false }
        return windows.profiles.all.contains { $0.id != shell.space.profile.id && windows.needsAnswer($0.id) }
    }

    private var width: CGFloat {
        let places = CGFloat(shell.space.isPrivate ? Self.privatePlaces : 1)
        return ShellLayout.button * places + Corner.gap * (places - 1)
    }

    /// A private window says so in a word, so nobody has to know the sign.
    @ViewBuilder private var mark: some View {
        if shell.space.isPrivate {
            HStack(spacing: 6) {
                Sign("eyeglasses").font(.system(size: 13, weight: .medium))
                Text(say("Private")).words(12.5, .medium).lineLimit(1)
            }
            .foregroundStyle(Theme.accent).padding(.horizontal, 9).frame(height: 24)
            .background(Capsule().fill(Theme.accent.opacity(0.16)))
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
            Menu(say("Open in Profile")) {
                ForEach(windows.otherProfiles(than: shell.space)) { profile in
                    Button(say("Open in \(profile.displayName)")) {
                        for url in urls { windows.open(url, in: profile.id, from: shell) }
                    }
                }
                if urls.count == 1, let site = ProfileList.site(of: urls[0]) {
                    Divider()
                    ForEach(windows.profiles.all) { profile in
                        Toggle(
                            say("Always Open \(site) in \(profile.displayName)"),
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
        Text(profile.letter).words(size * 0.55, .semibold).foregroundStyle(color)
            .frame(width: size, height: size)
            .background(Rounded(size * 0.3).fill(color.opacity(0.18)))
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
        IconButton(symbol: isAsking ? "exclamationmark" : "arrow.down", label: say("Downloads"), iconSize: isRunning ? 10 : 13) {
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
                ? say("A file waits for your answer")
                : isRunning ? list.progress.map { say("\(Int($0 * 100)) percent") } ?? say("Downloading") : "")
    }
}
