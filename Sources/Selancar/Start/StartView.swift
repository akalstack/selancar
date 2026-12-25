import SelancarAssistant
import SelancarCore
import SwiftUI

/// Around the input of a new tab: the logo above it, pinned sites and suggestions below. The input itself
/// belongs to the stage, because it travels.
struct StartView: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let _ = WorkCount.built("StartView")
        let side = Side(isDark: scheme == .dark, isStrong: DisplayNeeds.shared.increasesContrast)
        GeometryReader { card in
            // The same place the stage gives the input.
            let layout = ShellLayout(
                window: CGSize(width: card.size.width + ShellLayout.margin * 2, height: card.size.height + 60),
                isSidebarOpen: false, isAssistantOpen: false, view: .start, hasPage: false)
            let input = layout.input(height: shell.inputHeight).offsetBy(dx: -ShellLayout.margin, dy: -ShellLayout.toolbarHeight)
            let tab = shell.space.look.look.newTab
            let isOnPicture = shell.space.look.picture(at: .newTab, side) != nil
            let isTyping = !(shell.tab?.input.isEmpty ?? true)
            ZStack(alignment: .top) {
                if !tab.showsLogo {
                    Color.clear.frame(height: 1).accessibilityElement().accessibilityLabel(say("New Tab"))
                        .accessibilityAddTraits(.isHeader)
                }
                if tab.showsLogo {
                    LogoView(motion: shell.view == .start ? .sway : .still)
                        .frame(width: ShellLayout.startLogo, height: ShellLayout.startLogo)
                        .accessibilityElement()
                        .accessibilityLabel(say("New Tab"))
                        .accessibilityAddTraits(.isHeader)
                        .offset(y: input.minY - ShellLayout.startGap - ShellLayout.startLogo)
                }

                VStack(spacing: 28) {
                    if shell.space.isPrivate {
                        VStack(spacing: 6) {
                            Text(say("Private window")).words(15, .semibold).foregroundStyle(Theme.ink)
                            Text(
                                say("History, cookies and searches are forgotten when it closes.\nDownloads and bookmarks stay.")
                            )
                            .words(13).foregroundStyle(Theme.quiet).lineSpacing(3).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(width: min(input.width, 460)).padding(.top, 8)
                    }
                    if shell.hasStartSites, card.size.height > 480 { StartSites(shell: shell, isOnPicture: isOnPicture) }
                }
                .offset(y: input.maxY + 28)
                // Matches appear here while typing.
                .opacity(isTyping ? 0 : 1)
                .allowsHitTesting(!isTyping)
                .accessibilityHidden(isTyping)
                .transaction(value: shell.store.activeID) { $0.animation = nil }
                .animation(motion.fade, value: isTyping)

                if !shell.space.look.isFixed {
                    CustomizeButton(shell: shell, isOnPicture: isOnPicture)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(14)
                        .opacity(shell.customizer.isOpen ? 0 : 1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
        }
    }
}

extension ShellModel {
    /// Without any, no gap stays.
    fileprivate var hasStartSites: Bool {
        let tab = space.look.look.newTab
        guard tab.showsSites else { return false }
        return switch tab.sites {
        case .pinned: !store.tabs.pinned.isEmpty
        case .chosen: !tab.chosen.isEmpty
        case .visited: !visitedMost.isEmpty
        }
    }

    /// A private window has no history, so nothing of it can get here.
    fileprivate var visitedMost: [URL] {
        guard !space.isPrivate else { return [] }
        return space.library.frequentSites.prefix(NewTabLook.mostSites).compactMap { URL(string: "https://\($0)/") }
    }
}

/// A row of sites, large enough to hit without looking: pinned tabs, chosen by hand, or visited most. The icon says which
/// one it is, and its name comes below the pointer.
private struct StartSites: View {
    let shell: ShellModel
    let isOnPicture: Bool

    var body: some View {
        let _ = WorkCount.built("Apps")
        let tab = shell.space.look.look.newTab
        HStack(spacing: 12) {
            switch tab.sites {
            case .pinned:
                ForEach(shell.store.tabs.pinned.prefix(NewTabLook.mostSites)) { tab in
                    let name = (tab.home ?? tab.url)?.siteName ?? tab.title
                    StartSite(name: name, isOnPicture: isOnPicture, unread: shell.store.models[tab.id]?.page?.unread) {
                        shell.run(.switchTo(tab.id), from: .pointer)
                    } icon: {
                        if let icon = shell.store.icon(of: tab.id) {
                            SitePicture(icon: icon, size: 26)
                        } else {
                            SiteTile(name: name, size: 26)
                        }
                    }
                }
            case .chosen: ForEach(tab.chosen) { site($0.url, $0.name) }
            case .visited: ForEach(shell.visitedMost, id: \.self) { url in site(url, url.siteName) }
            }
        }
    }

    private func site(_ url: URL, _ name: String) -> some View {
        StartSite(name: name, isOnPicture: isOnPicture) {
            shell.openSite(url)
        } icon: {
            StartSiteIcon(shell: shell, url: url, name: name, size: 26)
        }
    }
}

private struct StartSite<Icon: View>: View {
    let name: String
    let isOnPicture: Bool
    var unread: Unread?
    let open: () -> Void
    @ViewBuilder let icon: Icon
    @State private var isHovering = false

    var body: some View {
        let shape = Rounded(13)
        Button(action: open) {
            icon.frame(width: 48, height: 48)
                .background(shape.fill(isHovering ? Theme.hover : Theme.field)).background {
                    if isOnPicture { shape.fill(Theme.surface.opacity(0.75)) }
                }
                .overlay(alignment: .topTrailing) { if let unread { UnreadBadge(unread: unread).offset(x: 4, y: -4) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.94, radius: 13))
        .onHover { isHovering = $0 }
        .hoverLabel(name)
        .accessibilityLabel(name)
    }
}

/// The icon the profile has already. Nothing is fetched for it.
struct StartSiteIcon: View {
    let shell: ShellModel
    let url: URL
    let name: String
    let size: CGFloat

    var body: some View {
        if let icon = shell.space.icons[url.siteName] {
            SitePicture(icon: icon, size: size)
        } else {
            SiteTile(name: name, size: size + 2)
        }
    }
}

/// Quiet, in the corner of a new tab.
private struct CustomizeButton: View {
    let shell: ShellModel
    let isOnPicture: Bool

    var body: some View {
        IconButton(symbol: "paintpalette", label: say("Customize")) { shell.customize(from: .pointer) }
            .background { if isOnPicture { Circle().fill(Theme.surface.opacity(0.75)).padding(3) } }
    }
}
