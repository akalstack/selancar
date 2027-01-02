import NuaCore
import NuaEngine
import SwiftUI

/// One choice per screen: words and choices on a sheet on the left, a small picture of the window on the ground beside it that
/// follows every choice. At the end the picture opens into the real window.
struct SetupView: View {
    let model: SetupModel
    @Environment(MotionSettings.self) private var motion

    private static func inset(_ size: CGSize) -> CGFloat { size.width < 1180 ? 22 : 40 }

    /// Where the words and the choices are.
    private static func sheet(in size: CGSize) -> CGRect {
        let margin = ShellLayout.margin
        return CGRect(
            x: margin, y: margin, width: min(448, max(376, size.width * 0.34)), height: max(0, size.height - margin * 2))
    }

    /// Where the picture is. It has the shape of the window, because it becomes the window. It runs off the right edge, as far
    /// as the panel of AI can still be seen.
    static func picture(in size: CGSize) -> CGRect {
        let left = sheet(in: size).maxX + max(24, size.width * 0.025), room = max(0, size.width - left)
        let width = min(room * 1.14, max(0, size.height - 72) * size.width / max(size.height, 1))
        let height = width * size.height / max(size.width, 1)
        return CGRect(x: left, y: (size.height - height) / 2, width: width, height: height)
    }

    var body: some View {
        let _ = WorkCount.built("SetupView")
        GeometryReader { window in
            let size = window.size
            let isWelcome = model.step == .welcome
            let picture = Self.picture(in: size)
            let sheet = Self.sheet(in: size), left = sheet.minX + Self.inset(size), column = sheet.width - Self.inset(size) * 2
            let isMoving = motion.effects != .reduced
            ZStack(alignment: .topLeading) {
                FrameGround().accessibilityHidden(true)
                Light().opacity(0.8).frame(
                    width: isWelcome ? 900 : picture.width * 1.3, height: isWelcome ? 620 : picture.height * 1.5
                )
                .position(
                    x: isWelcome ? size.width / 2 : picture.midX, y: isWelcome ? size.height / 2 - 60 : picture.midY + 40
                )
                .accessibilityHidden(true)

                Rounded(Theme.sheetRadius).fill(Theme.pageLayer)
                    .overlay { Rounded(Theme.sheetRadius).fill(Theme.cardGround) }
                    .shadow(color: Theme.shadow.opacity(0.08), radius: 10, y: 2)
                    .frame(width: sheet.width, height: sheet.height)
                    .offset(x: sheet.minX - (isWelcome && isMoving ? 60 : 0), y: sheet.minY)
                    .opacity(isWelcome ? 0 : 1)
                    .accessibilityHidden(true)

                WindowPicture(model: model, window: size)
                    .frame(width: picture.width, height: picture.height)
                    .mask(alignment: .leading) { SoftEdge(width: size.width - picture.minX) }
                    .offset(x: picture.minX + (isWelcome && isMoving ? 60 : 0), y: picture.minY)
                    .opacity(isWelcome ? 0 : 1)
                    .accessibilityHidden(true)

                // The same logo the whole way.
                let logo: CGFloat = isWelcome ? 132 : 44
                LogoView(motion: .settle, isRaised: true)
                    .frame(width: logo, height: logo)
                    .offset(x: isWelcome ? (size.width - logo) / 2 : left, y: isWelcome ? size.height / 2 - 170 : columnTop(size))
                    .accessibilityHidden(true)

                Welcome(model: model)
                    .frame(width: size.width, height: size.height)
                    .opacity(isWelcome ? 1 : 0)
                    .allowsHitTesting(isWelcome)
                    .accessibilityHidden(!isWelcome)

                steps
                    .frame(
                        width: column, height: size.height - columnTop(size) - 68 - 56 - Self.inset(size), alignment: .topLeading
                    )
                    .offset(x: left, y: columnTop(size) + 68)

                if !isWelcome {
                    Buttons(model: model)
                        .frame(width: column)
                        .offset(x: left, y: sheet.maxY - Self.inset(size) - 32)
                        .transition(.opacity)
                }
            }
        }
        .background { FrameGround() }
        .ignoresSafeArea()
    }

    private func columnTop(_ size: CGSize) -> CGFloat { max(56, size.height * 0.1) }

    private var steps: some View {
        ZStack(alignment: .topLeading) {
            switch model.step {
            case .welcome: EmptyView()
            case .bring: BringStep(model: model.bring).transition(slide)
            case .passwords: PasswordStep(model: model).transition(slide)
            case .ai: AIStep(model: model).transition(slide)
            case .apps: AppsStep(model: model).transition(slide)
            case .search: SearchStep(model: model).transition(slide)
            case .look: LookStep(model: model).transition(slide)
            case .pins: PinStep(model: model).transition(slide)
            case .ready: ReadyStep(model: model).transition(slide)
            }
        }
    }

    private var slide: AnyTransition {
        guard motion.effects != .reduced else { return .opacity }
        let distance: CGFloat = model.goesForward ? 28 : -28
        // The logo passes here on its way to the corner.
        let isFirst = model.step == .bring && model.goesForward
        // The old words are gone before the new ones can be read, or two texts lie on each other.
        let arrives = AnyTransition.opacity.animation(.easeOut(duration: 0.18).delay(isFirst ? 0.24 : 0.08))
        let leaves = AnyTransition.opacity.animation(.easeOut(duration: 0.08))
        return .asymmetric(
            insertion: .offset(x: distance).combined(with: arrives), removal: .offset(x: -distance).combined(with: leaves))
    }
}

/// The picture fades into the ground before the edge of the window. Its shadow is outside its frame.
private struct SoftEdge: View {
    /// Of the picture, as far as the window goes.
    let width: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Rectangle().frame(width: max(0, width * 0.84) + 60)
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: max(0, width * 0.16))
        }
        .padding(.leading, -60).padding(.vertical, -70)
    }
}

/// A breath of the accent color on the ground, as below the input of a new tab.
private struct Light: View {
    @Environment(\.palette) private var palette

    var body: some View {
        GeometryReader { area in
            RadialGradient(
                colors: [Theme.glow.color(palette), .clear], center: .center, startRadius: 0, endRadius: area.size.width / 2
            )
            .frame(width: area.size.width, height: area.size.width)
            .scaleEffect(y: area.size.height / max(area.size.width, 1))
            .frame(width: area.size.width, height: area.size.height)
        }
        .allowsHitTesting(false)
    }
}

private struct Welcome: View {
    let model: SetupModel
    @Environment(MotionSettings.self) private var motion
    @State private var isHere = false

    var body: some View {
        VStack(spacing: 10) {
            Theme.title(say("Welcome to Nua"), size: 33).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(say("Set it up in under a minute, or skip and change it later."))
                .words(14).foregroundStyle(Theme.quiet)
            HStack(spacing: 8) {
                QuietButton(title: say("Skip setup")) { model.leave() }
                MainButton(title: say("Get started")) { model.next() }
            }
            .padding(.top, 18)
            LanguageLink { model.startAgain() }.padding(.top, 14)
        }
        .padding(.top, 180)
        // The words follow the drops, but the button works from the first moment.
        .opacity(isHere ? 1 : 0.001)
        .onAppear { withAnimation(.easeOut(duration: 0.5).delay(motion.effects == .reduced ? 0 : 0.35)) { isHere = true } }
    }
}

private struct Buttons: View {
    let model: SetupModel

    var body: some View {
        // A small window has no room for the name of a profile beside Skip. Its goal can be read above.
        ViewThatFits(in: .horizontal) {
            row(title())
            row(title(isShort: true))
            row(title(isShort: true), hasDots: false)
        }
    }

    private func row(_ words: String, hasDots: Bool = true) -> some View {
        HStack(spacing: 8) {
            // The arrow itself stands on the left edge of the words above.
            way(hasDots)
            Spacer(minLength: 0)
            if model.step != .ready, model.step != .search, !(model.step == .bring && model.hasImported),
                // What was chosen there stays.
                !(model.step == .pins && !model.pins.isEmpty)
            {
                QuietButton(title: say("Skip")) { model.skip() }
            }
            MainButton(title: words) { model.next() }
                .disabled(model.importer.state == .working || model.passwords.importing == .working || !model.canGoOn)
                .opacity(model.canGoOn ? 1 : 0.45)
        }
    }

    /// Back, and how far it is.
    private func way(_ hasDots: Bool) -> some View {
        HStack(spacing: 8) {
            IconButton(symbol: "chevron.left", label: say("Back"), iconSize: 12) { model.back() }.padding(.leading, -11)
            HStack(spacing: 5) {
                ForEach(hasDots ? Array(model.steps.dropFirst()) : [], id: \.self) { step in
                    Capsule().fill(step == model.step ? Theme.accent : Theme.hairline)
                        .frame(width: step == model.step ? 16 : 6, height: 6)
                }
            }
            .accessibilityElement()
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(say("Step \(model.steps.firstIndex(of: model.step) ?? 0) of \(model.steps.count - 1)"))
        }
    }

    private func title(isShort: Bool = false) -> String {
        switch model.step {
        case .bring:
            model.hasImported ? say("Continue") : BringRows.button(model.bring, isShort: isShort)
        case .ready: say("Start browsing")
        default: say("Continue")
        }
    }
}

private struct MainButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Text(title).words(13, .semibold)
                // Return does the same, on every step.
                Sign("return").font(.system(size: 10, weight: .semibold)).opacity(Theme.presence(0.75)).accessibilityHidden(true)
            }
            .foregroundStyle(Theme.onAccent).lineLimit(1).fixedSize()
            .padding(.leading, 16).padding(.trailing, 13).frame(height: 32)
            .background(Rounded(Theme.buttonRadius).fill(Theme.accent))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.96))
    }
}

private struct QuietButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1).fixedSize()
                .padding(.horizontal, 14).frame(height: 32)
                .background(Rounded(Theme.buttonRadius).fill(Theme.field))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.96))
    }
}

// MARK: Steps

struct StepText: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Theme.title(title, size: 26).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(detail).words(13).foregroundStyle(Theme.quiet).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        // Other words take the place at once and fade in.
        .id(title)
        .transition(.asymmetric(insertion: .opacity, removal: .identity))
        .padding(.bottom, 16)
    }
}

/// Several choices on one card, with a hairline between two of them.
struct SetupChoices<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            // Each has its line above it. The first one would lie on the edge of the card.
            .padding(.top, -1)
            .clipShape(Rounded(Theme.cardRadius))
            .card()
    }
}

/// One of several choices, in `SetupChoices`. The chosen one can hold more.
struct SetupChoice<Icon: View, More: View>: View {
    static var inset: CGFloat { 13 }
    let title: String
    var detail = ""
    let isChosen: Bool
    var height: CGFloat = 52
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let more: () -> More
    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 0) {
            Theme.hairline.frame(height: 1).padding(.leading, Self.inset)
            Button(action: action) {
                HStack(spacing: 11) {
                    icon()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).words(13).foregroundStyle(Theme.ink)
                        if !detail.isEmpty { Text(detail).words(12).foregroundStyle(Theme.quiet).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                    Circle().strokeBorder(isChosen ? Theme.accent : Theme.quiet.opacity(0.5), lineWidth: isChosen ? 5 : 1.5)
                        .frame(width: 17, height: 17)
                }
                .padding(.horizontal, Self.inset).frame(height: height)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.985))
            .accessibilityAddTraits(isChosen ? .isSelected : [])
            if isChosen { more().transition(.opacity) }
        }
        // While it grows and closes, its rows are only uncovered.
        .frame(maxWidth: .infinity, alignment: .top)
        .clipped()
        .background { if isHovering, !isChosen { Theme.hover.opacity(0.6) } }
        .pointed { isHovering = $0 }
    }
}

extension SetupChoice where More == EmptyView {
    init(
        title: String, detail: String = "", isChosen: Bool, height: CGFloat = 52, action: @escaping () -> Void,
        @ViewBuilder icon: @escaping () -> Icon
    ) {
        self.init(title: title, detail: detail, isChosen: isChosen, height: height, action: action, icon: icon) { EmptyView() }
    }
}

/// Only one place asks to save and fills in.
private struct PasswordStep: View {
    let model: SetupModel

    var body: some View {
        let passwords = model.passwords
        VStack(alignment: .leading, spacing: 0) {
            StepText(
                title: say("Keep your passwords"),
                detail: say("One place saves them and fills them in. You can change it in Settings."))
            FadingScroll {
                SetupChoices {
                    ForEach(PasswordPlace.allCases, id: \.self) { place in
                        let canChoose = passwords.canChoose(place)
                        SetupChoice(title: place.title, detail: detail(place), isChosen: passwords.place == place) {
                            model.choose(place)
                        } icon: {
                            Sign(symbol(place)).font(.system(size: 15, weight: .medium)).foregroundStyle(
                                Theme.accent
                            )
                            .frame(width: 24)
                        }
                        .disabled(!canChoose).opacity(canChoose ? 1 : 0.55)
                    }
                }
            }
            .disabled(passwords.importing == .working)
        }
    }

    private func detail(_ place: PasswordPlace) -> String {
        switch place {
        case .nua: say("On this Mac, with your Keychain")
        case .apple: model.passwords.canChoose(.apple) ? say("The ones on your iPhone and Mac") : say("Not available yet")
        case .off: say("For an extension, or none")
        }
    }

    private func symbol(_ place: PasswordPlace) -> String {
        switch place {
        case .nua: "key"
        case .apple: "apple.logo"
        case .off: "minus.circle"
        }
    }
}

private struct BringStep: View {
    let model: BringModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepText(title: BringRows.title(model), detail: BringRows.detail(model))
            BringRows(model: model)
        }
    }
}

private struct AIStep: View {
    let model: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepText(
                title: say("How much AI do you want?"),
                detail: say("On means ready to use, not running. What you turn off disappears from the window."))
            ScrollViewReader { scroll in
                FadingScroll {
                    SetupChoices {
                        option(.all, say("All AI features"), say("Chat, browsing and small helpers"))
                        SetupChoice(
                            title: say("Choose what I want"), detail: say("Turn single features on or off"),
                            isChosen: model.aiChoice == .some
                        ) {
                            model.choose(.some)
                        } icon: {
                            EmptyView()
                        } more: {
                            VStack(spacing: 0) { AISwitches(ai: model.shell.ai, inset: 13) }
                        }
                        // A little above the card, so its first line is not in the soft edge.
                        .overlay(alignment: .top) {
                            Color.clear.frame(height: 1).alignmentGuide(.top) { _ in 16 }.id(SetupModel.AIChoice.some)
                        }
                        option(.none, say("No AI"), say("A plain browser, with nothing of AI in it"))
                    }
                }
                // In a low window the switches would open below the edge.
                .onChange(of: model.aiChoice, initial: true) {
                    // The next step then knows already who is there. A run for trying things out starts nobody's AI.
                    if let center = model.shell.center, !center.shared.home.isTemporary { Task { await center.look() } }
                    guard model.aiChoice == .some else { return }
                    withAnimation(model.shell.motion.morph(.setupStep)) {
                        scroll.scrollTo(SetupModel.AIChoice.some, anchor: .top)
                    }
                }
            }
        }
    }

    private func option(_ choice: SetupModel.AIChoice, _ title: String, _ detail: String) -> some View {
        SetupChoice(title: title, detail: detail, isChosen: model.aiChoice == choice) {
            model.choose(choice)
        } icon: {
            EmptyView()
        }
    }
}

private struct LookStep: View {
    let model: SetupModel

    var body: some View {
        let look = model.shell.look
        VStack(alignment: .leading, spacing: 0) {
            StepText(
                title: say("Make it yours"), detail: say("Both keep every tab and pin. You can switch at any time in Settings."))
            SetupChoices {
                SetupChoice(
                    title: say("Tabs in the sidebar"), detail: say("Room for many tabs and long titles"),
                    isChosen: look.tabs == .vertical
                ) {
                    model.choose(.vertical)
                } icon: {
                    Sign("sidebar.left").font(.system(size: 16)).foregroundStyle(Theme.symbol).frame(width: 24)
                }
                SetupChoice(title: say("Tabs on top"), detail: say("More width for the page"), isChosen: look.tabs == .horizontal)
                {
                    model.choose(.horizontal)
                } icon: {
                    Sign("menubar.rectangle").font(.system(size: 16)).foregroundStyle(Theme.symbol).frame(width: 24)
                }
            }
            VStack(spacing: 0) {
                AppearanceRow(look: look)
                Theme.hairline.frame(height: 1).padding(.leading, 13)
                ThemeDots(look: model.shell.space.look)
            }
            .card().padding(.top, 12)
        }
    }
}

/// The ready themes in one row. The picture of the window beside it shows the chosen one.
private struct ThemeDots: View {
    let look: ProfileLook

    var body: some View {
        HStack(spacing: 0) {
            Text(say("Theme")).words(13).foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            ForEach(ReadyTheme.allCases) { theme in
                let isChosen = look.look.colors == .ready(theme)
                Button {
                    look.change { $0.colors = .ready(theme) }
                } label: {
                    Circle().fill(Theme.accent).frame(width: 16, height: 16).environment(\.palette, theme.palette)
                        .padding(3).overlay { if isChosen { Circle().strokeBorder(Theme.ink, lineWidth: 1.5) } }
                        .padding(2).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.94))
                .accessibilityLabel(theme.name).accessibilityAddTraits(isChosen ? .isSelected : []).help(theme.name)
            }
        }
        .padding(.leading, 13).padding(.trailing, 8).frame(height: 44)
        .accessibilityElement(children: .contain).accessibilityLabel(say("Theme"))
    }
}

private struct AppearanceRow: View {
    let look: LookSettings

    var body: some View {
        HStack(spacing: 0) {
            Text(say("Appearance")).words(13).foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            ChoiceBar(say("Light or dark"), selection: Binding(get: { look.appearance }, set: { look.set($0) })) {
                ForEach(Appearance.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        }
        .padding(.leading, 13).padding(.trailing, 10).frame(height: 44)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Appearance"))
    }
}

/// A few sites for somebody who brought no pinned tabs.
private struct PinStep: View {
    let model: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepText(
                title: say("Keep a few sites at hand"),
                detail: say("They stay at the top of your tabs. You can pin any site later, and take these out again."))
            FadingScroll {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(KnownSite.all) { site in
                        PinChoice(site: site, isChosen: model.pins.contains(site)) { model.toggle(site) }
                    }
                }
            }
        }
    }
}

private struct PinChoice: View {
    let site: KnownSite
    let isChosen: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        let shape = Rounded(Theme.cardRadius)
        Button(action: action) {
            HStack(spacing: 10) {
                SiteTile(name: site.name, size: 22)
                Text(verbatim: site.name).words(13).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 0)
                Sign("checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
                    .opacity(isChosen ? 1 : 0)
            }
            .padding(.horizontal, 11).frame(height: 44)
            .background {
                shape.fill(Theme.card).strokeBorder(Theme.hairline)
                if isChosen {
                    shape.fill(Theme.selected).strokeBorder(Theme.accent.opacity(Theme.presence(Palette.selectedLine)))
                } else if isHovering {
                    shape.fill(Theme.hover)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985, radius: Theme.cardRadius))
        .pointed { isHovering = $0 }
        .accessibilityLabel(site.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct ReadyStep: View {
    let model: SetupModel

    var body: some View {
        let blocking = model.shell.space.blocking
        VStack(alignment: .leading, spacing: 0) {
            StepText(
                title: say("Ready"),
                detail: model.shell.ai.isOn(.chat)
                    ? say(
                        "Type an address, a few words to search, or a question for AI. The input shows where Return goes, and Tab changes it."
                    )
                    : say("Type an address or a few words to search. The input shows where Return goes, and Tab changes it."))
            if model.asksForDefault {
                Text(say("Default browser")).words(13, .semibold).foregroundStyle(Theme.ink)
                    .padding(.top, 8).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
                SetupChoices {
                    choice(.make, say("Make Default"), say("Links from other apps open in Nua"))
                    choice(.week, say("Try It for a Week"), say("After that Nua asks once if you want to keep it"))
                    choice(.notNow, say("Not Now"), say("You can change it in Settings"))
                }
            }
            if blocking.isPossible, !blocking.isPrivate {
                VStack(spacing: 0) {
                    SwitchRow(
                        title: BlockingSettings.title,
                        detail: say(
                            "What other companies put into a page, and pages that open on top of a click. Ads of the site itself stay"
                        ),
                        isOn: blocking.isOn, inset: 13
                    ) { blocking.set($0) }
                }
                .padding(.vertical, 3).card().padding(.top, 12)
            }
        }
    }

    private func choice(_ choice: SetupModel.DefaultChoice, _ title: String, _ detail: String) -> some View {
        SetupChoice(title: title, detail: detail, isChosen: model.defaultChoice == choice) {
            model.choose(choice)
        } icon: {
            EmptyView()
        }
    }
}
