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
                    Color.clear.frame(height: 1).accessibilityElement().accessibilityLabel("New Tab")
                        .accessibilityAddTraits(.isHeader)
                }
                if tab.showsLogo {
                    LogoView(motion: shell.view == .start ? .sway : .still)
                        .frame(width: ShellLayout.startLogo, height: ShellLayout.startLogo)
                        .accessibilityElement()
                        .accessibilityLabel("New Tab")
                        .accessibilityAddTraits(.isHeader)
                        .offset(y: input.minY - ShellLayout.startGap - ShellLayout.startLogo)
                }

                VStack(spacing: ShellLayout.startGap) {
                    if shell.space.isPrivate {
                        Text(
                            "Private window. History, cookies and searches are forgotten when it closes. Downloads and bookmarks stay."
                        )
                        .words(13).foregroundStyle(Theme.quiet).multilineTextAlignment(.center)
                        .frame(width: min(input.width, 440))
                    }
                    if shell.hasStartSites, card.size.height > 480 { StartSites(shell: shell, isOnPicture: isOnPicture) }
                }
                .offset(y: input.maxY + ShellLayout.startGap)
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
    /// More icon than box around it.
    static let icon: CGFloat = 32
    let shell: ShellModel
    let isOnPicture: Bool

    var body: some View {
        let _ = WorkCount.built("Apps")
        let tab = shell.space.look.look.newTab
        HStack(spacing: 10) {
            switch tab.sites {
            case .pinned:
                ForEach(shell.store.tabs.pinned.prefix(NewTabLook.mostSites)) { tab in
                    let name = (tab.home ?? tab.url)?.siteName ?? tab.title
                    StartSite(name: name, isOnPicture: isOnPicture, unread: shell.store.models[tab.id]?.page?.unread) {
                        shell.run(.switchTo(tab.id), from: .pointer)
                    } icon: {
                        if let icon = shell.store.icon(of: tab.id) {
                            SitePicture(icon: icon, size: StartSites.icon)
                        } else {
                            SiteTile(name: name, size: StartSites.icon)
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
            StartSiteIcon(shell: shell, url: url, name: name, size: StartSites.icon)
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
    static var size: CGFloat { 52 }

    var body: some View {
        let shape = Rounded(14)
        Button(action: open) {
            icon.frame(width: Self.size, height: Self.size)
                .background(shape.fill(isHovering ? Theme.hover : Theme.bar)).background {
                    if isOnPicture { shape.fill(Theme.surface.opacity(0.75)) }
                }
                .overlay(alignment: .topTrailing) { if let unread { UnreadBadge(unread: unread).offset(x: 4, y: -4) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.94, radius: 14))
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
            SiteTile(name: name, size: size)
        }
    }
}

/// Quiet, in the corner of a new tab.
private struct CustomizeButton: View {
    let shell: ShellModel
    let isOnPicture: Bool

    var body: some View {
        IconButton(symbol: "paintpalette", label: "Customize") { shell.customize(from: .pointer) }
            .background { if isOnPicture { Circle().fill(Theme.surface.opacity(0.75)).padding(3) } }
    }
}
