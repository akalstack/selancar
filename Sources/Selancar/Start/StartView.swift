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
    /// Here and not in the button: beside the list the row can be a smaller one, with buttons of its own.
    @State private var rest = PictureRest()

    var body: some View {
        let _ = WorkCount.built("StartFeatures")
        // In a narrow window they are smaller, and the words go last.
        ViewThatFits(in: .horizontal) {
            ForEach(StartFeatureLabel.Size.allCases, id: \.self) { row($0) }
        }
    }

    private func row(_ size: StartFeatureLabel.Size) -> some View {
        HStack(spacing: StartFeatureLabel.gap) {
            ForEach(shell.startFeatures) { feature in
                StartFeatureButton(
                    feature: feature, size: size, isOnPicture: isOnPicture, isStill: feature == .tasks && rest.isResting
                ) {
                    if feature == .tasks, rest.isResting { rest.pointerCameOrWent(at: shell.pointerPlace()) }
                } action: {
                    if feature == .tasks { rest.click(at: shell.pointerPlace()) }
                    shell.open(feature)
                }
            }
        }
        .fixedSize()
    }
}

/// A click on **Tasks** does not move its picture, and neither does the row when it glides aside below a pointer that rests,
/// or back. Only a pointer that really left and came back does.
struct PictureRest: Equatable {
    private var clicked: CGPoint?
    var isResting: Bool { clicked != nil }

    mutating func click(at pointer: CGPoint) { clicked = pointer }

    /// A hand that rests still trembles a little.
    mutating func pointerCameOrWent(at pointer: CGPoint) {
        guard let place = clicked, hypot(pointer.x - place.x, pointer.y - place.y) > 4 else { return }
        clicked = nil
    }
}

/// Only the ground changes below the pointer, and the picture moves once inside its place. The word stands still.
private struct StartFeatureButton: View {
    let feature: StartFeature
    let size: StartFeatureLabel.Size
    let isOnPicture: Bool
    let isStill: Bool
    let pointerCameOrWent: () -> Void
    let action: () -> Void
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    var body: some View {
        let shape = Rounded(Theme.cardRadius)
        Button(action: action) {
            StartFeatureLabel(feature: feature, size: size, isLit: isHovering || isFocused, isStill: isStill)
                .background {
                    if isOnPicture { shape.fill(Theme.surface.opacity(0.75)) }
                    shape.fill(isHovering ? Theme.hover : .clear)
                }
                .contentShape(Rectangle())
                .contentShape(.focusEffect, shape)
        }
        // Pressed, the others get a little smaller, and their picture with them.
        .buttonStyle(PressStyle(scale: feature == .tasks ? 1 : 0.97, radius: Theme.cardRadius))
        .focused($isFocused)
        .onHover {
            pointerCameOrWent()
            isHovering = $0
        }
        .help(size == .plain ? feature.title : "")
        .accessibilityLabel(feature.title)
    }
}

/// A picture with its word below.
struct StartFeatureLabel: View {
    enum Size: CaseIterable {
        case usual, small, plain
        var picture: CGFloat { self == .usual ? FeaturePictureView.side : 34 }
        /// All of them are as wide as this at least, so they stand in even steps.
        var width: CGFloat { self == .usual ? 92 : self == .small ? 68 : 50 }
    }
    static let gap: CGFloat = 8
    let feature: StartFeature
    var size = Size.usual
    var isLit = false
    var isStill = false

    var body: some View {
        VStack(spacing: 6) {
            FeaturePicture(feature: feature, side: size.picture, isLit: isLit, isStill: isStill)
            if size != .plain {
                Text(feature.title).words(size == .usual ? 12.5 : 12, .medium).foregroundStyle(Theme.ink).lineLimit(1).fixedSize()
            }
        }
        .padding(8).frame(minWidth: size.width)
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
