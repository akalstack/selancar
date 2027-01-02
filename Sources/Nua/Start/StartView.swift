import NuaAssistant
import NuaCore
import SwiftUI

/// Around the input of a new tab: the logo above it, a few shortcuts below. The input itself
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
            let input = layout.input(height: shell.inputHeight).offsetBy(dx: -ShellLayout.margin, dy: -layout.toolbarBottom)
            let tab = shell.space.look.look.newTab
            let isOnPicture = shell.space.look.picture(at: .newTab, side) != nil
            let isTyping = !(shell.tab?.input.isEmpty ?? true)
            ZStack(alignment: .top) {
                if !tab.showsLogo {
                    Color.clear.frame(height: 1).accessibilityElement().accessibilityLabel(say("New Tab"))
                        .accessibilityAddTraits(.isHeader)
                }
                if tab.showsLogo {
                    LogoView()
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
                    // The smallest window has room for one row, but not below the words of a private one.
                    if tab.showsShortcuts, card.size.height > (shell.space.isPrivate ? 540 : 420) {
                        StartShortcutRow(shell: shell, isOnPicture: isOnPicture).frame(maxWidth: input.width)
                    }
                }
                .offset(y: input.maxY + 28)
                .modifier(Rise(count: shell.newTabs))
                // Matches appear here while typing.
                .opacity(isTyping ? 0 : 1)
                .allowsHitTesting(!isTyping)
                .accessibilityHidden(isTyping)
                .transaction(value: shell.store.activeID) { $0.animation = nil }
                .animation(motion.fade, value: isTyping)

                if !shell.space.isPrivate, card.size.height > 540 {
                    DefaultBrowserLine(browser: shell.defaultBrowser, isOnPicture: isOnPicture)
                        // Beside the button in the corner.
                        .padding(.horizontal, 56).padding(.bottom, 12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .opacity(isTyping ? 0 : 1).allowsHitTesting(!isTyping).accessibilityHidden(isTyping)
                        .animation(motion.fade, value: isTyping)
                        .onAppear { shell.defaultBrowser.look() }
                        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                            // It can be changed in System Settings, and a week can end meanwhile.
                            shell.defaultBrowser.look()
                        }
                }

                if !shell.space.look.isFixed {
                    CustomizeButton(shell: shell, isOnPicture: isOnPicture)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(14)
                        .opacity(shell.customizer.isOpen ? 0 : 1).allowsHitTesting(!shell.customizer.isOpen)
                        .accessibilityHidden(shell.customizer.isOpen)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
        }
    }
}

/// Comes up together with the input when a new tab opens. The logo stays out of it.
private struct Rise: ViewModifier {
    let count: Int
    @Environment(MotionSettings.self) private var motion

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: Step(), trigger: count) { content, step in
            content.offset(y: step.rise).opacity(step.opacity)
        } keyframes: { _ in
            KeyframeTrack(\.rise) {
                MoveKeyframe(MotionToken.newTabRise)
                SpringKeyframe(
                    0, duration: MotionToken.newTab.response * 1.6 * motion.slowness,
                    spring: Spring(
                        response: MotionToken.newTab.response * motion.slowness, dampingRatio: MotionToken.newTab.damping))
            }
            KeyframeTrack(\.opacity) {
                MoveKeyframe(0)
                LinearKeyframe(1, duration: MotionToken.newTabFade * motion.slowness)
            }
        }
    }

    private struct Step {
        var rise: CGFloat = 0
        var opacity = 1.0
    }
}

/// Quiet, in the corner of a new tab.
private struct CustomizeButton: View {
    let shell: ShellModel
    let isOnPicture: Bool
    @State private var isPointedAt = false

    var body: some View {
        IconButton(symbol: "paintpalette", label: say("Customize")) { shell.customize(from: .pointer) }
            .pointed { isPointedAt = $0 }
            .task(id: isPointedAt) {
                // Who only passes by does not want it, and the button lights up first.
                guard isPointedAt, (try? await Task.sleep(for: .milliseconds(150))) != nil else { return }
                shell.customizer.approach()
            }
            .background { if isOnPicture { Circle().fill(Theme.surface.opacity(0.75)).padding(3) } }
    }
}
