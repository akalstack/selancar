import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// A small window for one link from another app: the page, its address, and the way into a real window. It is a window
/// like any other below that, so finding, questions of a site and passwords work, but it has no tabs, no AI, and is not
/// there again after a restart.
extension WindowCenter {
    /// Those with tabs in them.
    var mainWindows: [Open] { windows.filter { !$0.shell.isLinkWindow } }

    /// - Parameters:
    ///   - id: The profile the person chose. Otherwise the one of the site, or the one used last.
    ///   - frame: Of the small window it takes the place of.
    @discardableResult
    func openLink(_ url: URL, in id: Profile.ID? = nil, frame: CGRect? = nil) -> Open {
        let used = lastUsed?.space.profile ?? profiles.first
        let home = id.flatMap { profiles[$0] } ?? profiles.home(of: url, in: used.id) ?? used
        let open = openSmall(home, frame: frame ?? placeForLink())
        let store = open.shell.store
        if let tab = store.activeID {
            store.load(url, in: tab)
            // A new tab shows its home until then. In the same moment as the window, so nobody sees it.
            store.models[tab]?.place = .page
            open.stage.arrange(nil)
        }
        open.shell.focusForView()
        return open
    }

    /// In the middle of the screen the person looks at, and a little beside the one before.
    private func placeForLink() -> CGRect {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let size = CGSize(width: min(920, area.width - 80), height: min(680, area.height - 80))
        let step = CGFloat((windows.count - mainWindows.count) % 6) * 24
        return CGRect(
            x: (area.midX - size.width / 2 + step).rounded(), y: (area.midY - size.height / 2 - step).rounded(),
            width: size.width, height: size.height)
    }

    /// The window its tabs go to: the one used last, with the profile of `shell` in view.
    private func target(for shell: ShellModel) -> Open? {
        let id = shell.space.profile.id
        guard
            let last = lastUsed.flatMap({ used in mainWindows.first { $0.shell === used } })
                ?? mainWindows.last(where: \.isInView)
        else { return nil }
        if last.shell.space !== shell.space { show(id, in: last.window, from: .keyboard) }
        return mainWindows.last { $0.isInView && $0.shell.space === shell.space && !$0.shell.isInSetup }
    }

    /// The page moves into the window used last, as it is. Nothing loads again.
    func keepLink(of shell: ShellModel, from origin: ActionOrigin) {
        guard let open = windows.first(where: { $0.shell === shell }), let id = shell.store.activeID else { return }
        let start = shell.stage?.pageOnScreen
        if let target = target(for: shell) {
            let moving = shell.store.giveAway([id])
            target.window.makeKeyAndOrderFront(nil)
            let main = target.shell
            main.arrival = motion.layerSpring(.page, from: origin)
            target.stage.growPage(from: start) { main.store.take(moving) }
            main.arrival = nil
            main.store.light(id)
            main.stage?.focusPage()
        } else {
            openMain(shell.store.giveAway([id]), of: shell)
        }
        open.window.close()
    }

    /// A page in a small window opened another one, which needs a place among tabs.
    func sendOut(_ id: TabID, of shell: ShellModel, _ placement: LinkPlacement) {
        guard let target = target(for: shell) else { return openMain(shell.store.giveAway([id]), of: shell) }
        target.shell.store.take(shell.store.giveAway([id]), activates: placement != .background)
        target.shell.store.light(id)
        if placement != .background { target.window.makeKeyAndOrderFront(nil) }
    }
}

extension ShellModel {
    func openLinkAsTab(from origin: ActionOrigin) { if isLinkWindow { windows?.keepLink(of: self, from: origin) } }

    /// Another profile has other sign-ins, so its page is a new one.
    func moveLink(to id: Profile.ID) {
        guard isLinkWindow, id != space.profile.id, let windows, let url = store.activePage?.url,
            let open = windows.windows.first(where: { $0.shell === self })
        else { return }
        windows.openLink(url, in: id, frame: open.window.frame)
        open.window.close()
    }

    /// What makes sense for one page without tabs. Nil outside of a small window.
    func isAvailableForLink(_ command: BrowserCommand) -> Bool? {
        guard isLinkWindow else { return nil }
        let isPage = store.activePage != nil && view == .page
        return switch command {
        case .closeTab, .closeWindow, .toggleFullScreen, .openAddress, .newTab, .newWindow, .newPrivateWindow, .settings: true
        case .reload, .copyAddress, .find, .findNext, .findPrevious, .zoomIn, .zoomOut, .actualSize, .printPage, .sharePage,
            .takePicture, .developerTools, .openConsole, .chooseElement, .toolsRight, .toolsBottom, .toolsLeft, .toolsWindow,
            .pageSource, .toggleBookmark, .showSite:
            isPage
        case .translatePage: canTranslate
        case .back: canGoBack
        case .forward: canGoForward
        default: false
        }
    }

    /// - Returns: False when the command does here what it does everywhere.
    func performForLink(_ command: BrowserCommand, from origin: ActionOrigin) -> Bool {
        guard isLinkWindow else { return false }
        switch command {
        case .closeTab: closeWindow()
        case .newTab, .settings:
            // These need tabs.
            guard let windows else { return true }
            let main = windows.mainWindows.last { $0.shell === windows.lastUsed } ?? windows.mainWindows.last ?? windows.open(nil)
            main.window.makeKeyAndOrderFront(nil)
            main.shell.perform(command, from: origin)
        default: return false
        }
        return true
    }
}

/// At the end of the toolbar of a small window.
struct LinkWindowTail: View {
    let shell: ShellModel
    private static let title = say("Open as Tab")

    static func width(_ shell: ShellModel) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        let words = (title as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 24
        return words + (shell.windows?.hasSeveralProfiles == true ? ShellLayout.button + Corner.gap : 0)
    }

    var body: some View {
        HStack(spacing: Corner.gap) {
            if let windows = shell.windows, windows.hasSeveralProfiles {
                Menu {
                    ForEach(windows.profiles.all) { profile in
                        Toggle(
                            profile.displayName,
                            isOn: Binding(
                                get: { profile.id == shell.space.profile.id }, set: { _ in shell.moveLink(to: profile.id) }))
                    }
                } label: {
                    ProfileFace(profile: shell.space.profile, isHere: true, isHovering: false, waits: false)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                .frame(width: ShellLayout.button, height: ShellLayout.button)
                .help(say("Profile of this window"))
                .accessibilityLabel(say("Profile \(shell.space.profile.displayName)"))
            }
            NoticeButton(title: Self.title, isMain: true) { shell.openLinkAsTab(from: .pointer) }
                .help(say("Open as Tab (⌘↩)"))
                .disabled(shell.store.activePage == nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .keepingPeopleSafe()
    }
}
