import SelancarAssistant
import SelancarCore
import SwiftUI

/// Around the input of a new tab: the logo above it, a few features below. The input itself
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
                    if tab.showsFeatures, card.size.height > 480 {
                        StartFeatures(shell: shell, isOnPicture: isOnPicture).frame(maxWidth: input.width)
                    }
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

/// What Selancar can do beside searching and asking, in a word each below the input. Sites are in the sidebar already.
enum StartFeature: CaseIterable, Identifiable {
    case skills, routines, tasks, gallery
    var id: Self { self }

    var title: String {
        switch self {
        case .skills: say("Skills")
        case .routines: say("Routines")
        case .tasks: say("Tasks")
        case .gallery: say("Gallery")
        }
    }

    var command: BrowserCommand {
        switch self {
        case .skills: .showSkills
        case .routines: .showRoutines
        case .tasks: .showTasks
        case .gallery: .showGallery
        }
    }
    var symbol: String { command.symbol }
}

extension ShellModel {
    /// Only what works now: without AI most of them are not there.
    var startFeatures: [StartFeature] {
        StartFeature.allCases.filter { isAvailable($0.command) && ($0 != .skills || !usableSkills.isEmpty) }
    }

    func open(_ feature: StartFeature) {
        // The same list as with "/", so what is chosen waits in the input of this tab.
        if feature == .skills { togglePicker(.skills) } else { perform(feature.command, from: .pointer) }
    }
}

private struct StartFeatures: View {
    let shell: ShellModel
    let isOnPicture: Bool

    var body: some View {
        let _ = WorkCount.built("StartFeatures")
        // A narrow window has room for the symbols only.
        ViewThatFits(in: .horizontal) {
            row(hasWords: true)
            row(hasWords: false)
        }
    }

    private func row(hasWords: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(shell.startFeatures) { feature in
                Button {
                    shell.open(feature)
                } label: {
                    if hasWords { StartFeatureLabel(feature: feature) } else { Sign(feature.symbol).help(feature.title) }
                }
                .buttonStyle(.quiet).fixedSize()
                .background { if isOnPicture { Rounded(Theme.buttonRadius).fill(Theme.surface.opacity(0.75)) } }
                .accessibilityLabel(feature.title)
            }
        }
    }
}

struct StartFeatureLabel: View {
    let feature: StartFeature

    var body: some View {
        HStack(spacing: 6) {
            Sign(feature.symbol).font(.system(size: 12)).foregroundStyle(Theme.symbol).accessibilityHidden(true)
            Text(feature.title)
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
