import SelancarCore
import SelancarEngine
import SwiftUI

/// One choice per screen: words and choices on a sheet on the left, a small picture of the window on the ground beside it that
/// follows every choice. At the end the picture opens into the real window.
struct SetupView: View {
    let model: SetupModel
    @Environment(MotionSettings.self) private var motion

    private static func inset(_ size: CGSize) -> CGFloat { size.width < 1000 ? 22 : 40 }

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
                LogoView(motion: .settle)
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
            case .bring: BringStep(model: model).transition(slide)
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
            Theme.title(say("Welcome to Selancar"), size: 33).foregroundStyle(Theme.ink)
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
        HStack(spacing: 8) {
            // The arrow itself stands on the left edge of the words above.
            if !model.isSingle { way }
            Spacer()
            if model.step != .ready, model.step != .search, !(model.step == .bring && model.hasImported),
                // What was chosen there stays.
                !(model.step == .pins && !model.pins.isEmpty)
            {
                QuietButton(title: model.isSingle ? say("Cancel") : say("Skip")) { model.skip() }
            }
            MainButton(title: title) { model.next() }
                .disabled(model.importer.state == .working || model.passwords.importing == .working || !model.canGoOn)
                .opacity(model.canGoOn ? 1 : 0.45)
        }
    }

    /// Back, and how far it is.
    private var way: some View {
        HStack(spacing: 8) {
            IconButton(symbol: "chevron.left", label: say("Back"), iconSize: 12) { model.back() }.padding(.leading, -11)
            HStack(spacing: 5) {
                ForEach(model.steps.dropFirst(), id: \.self) { step in
                    Capsule().fill(step == model.step ? Theme.accent : Theme.hairline)
                        .frame(width: step == model.step ? 16 : 6, height: 6)
                }
            }
            .accessibilityElement()
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(say("Step \(model.steps.firstIndex(of: model.step) ?? 0) of \(model.steps.count - 1)"))
        }
    }

    private var title: String {
        switch model.step {
        case .bring:
            model.hasImported
                ? (model.isSingle ? say("Done") : say("Continue"))
                : model.importer.state == .working
                    ? say("Importing…") : model.needsFile || model.browser == nil ? say("Choose File…") : say("Import")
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
            Text(title).words(13, .medium).foregroundStyle(Theme.ink)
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

/// One of several choices. The chosen one can hold more, inside the same card.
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
        let shape = Rounded(Theme.cardRadius)
        VStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 11) {
                    icon()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).words(13, .medium).foregroundStyle(Theme.ink)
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
        .clipShape(shape)
        .background {
            shape.fill(Theme.field)
            if isHovering, !isChosen { shape.fill(Theme.hover) }
        }
        .environment(\.isOnCard, true)
        .overlay {
            if isChosen {
                shape.strokeBorder(Theme.accent, lineWidth: 2).allowsHitTesting(false)
            } else if DisplayNeeds.shared.increasesContrast {
                shape.strokeBorder(Theme.hairline).allowsHitTesting(false)
            }
        }
        .onHover { isHovering = $0 }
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
                VStack(alignment: .leading, spacing: 6) {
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
        case .selancar: say("On this Mac, with your Keychain")
        case .apple: model.passwords.canChoose(.apple) ? say("The ones on your iPhone and Mac") : say("Not available yet")
        case .off: say("For an extension, or none")
        }
    }

    private func symbol(_ place: PasswordPlace) -> String {
        switch place {
        case .selancar: "key"
        case .apple: "apple.logo"
        case .off: "minus.circle"
        }
    }
}

private struct BringStep: View {
    let model: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepText(title: title, detail: detail)
            FadingScroll {
                VStack(alignment: .leading, spacing: 6) {
                    if model.importer.outcomes.isEmpty {
                        ForEach(model.browsers) { browser in
                            SetupChoice(title: browser.name, isChosen: browser == model.browser, height: 42) {
                                withAnimation(model.shell.motion.morph(.setupStep)) { model.choose(browser) }
                            } icon: {
                                Image(nsImage: browser.icon).resizable().frame(width: 24, height: 24)
                            } more: {
                                more(browser)
                            }
                        }
                        if case .problem(let text) = model.importer.state { warning(text) }
                    } else {
                        ForEach(model.importer.outcomes, id: \.kind) {
                            OutcomeRow(model: model, kind: $0.kind, outcome: $0.outcome)
                        }
                        if let refusal = model.refusal { warning(refusal) }
                    }
                    if model.importer.leftover != nil { leftover }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.needsFile || model.isRefused { model.look() }
        }
    }

    private var title: String { model.hasImported ? say("Your things are here") : say("Bring your things") }

    private var detail: String {
        model.hasImported
            ? say("Everything stays on this Mac.")
            : say("From another browser on this Mac. Nothing is changed there, and nothing leaves your Mac.")
    }

    private var leftover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(say("The file from your browser also holds your passwords, and anyone who opens it can read them."))
                .words(13).foregroundStyle(Theme.ink).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            QuietButton(title: say("Move File to Trash")) { model.importer.throwAway() }
        }
        .padding(.top, 10)
    }

    private func warning(_ text: String) -> some View {
        Text(text).words(12).foregroundStyle(Theme.warning).lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
    }

    private func note(_ text: String) -> some View {
        Text(text).words(12).foregroundStyle(Theme.quiet).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ kind: ImportKind) -> some View {
        SwitchRow(title: kind.title, detail: detail(kind), isOn: model.isBringing(kind), isAvailable: model.canBring(kind)) {
            if $0 { model.brings.insert(kind) } else { model.brings.remove(kind) }
        }
    }

    private func detail(_ kind: ImportKind) -> String {
        switch kind {
        case .passwords where !model.canBring(kind):
            model.passwords.place == .off
                ? say("Left out, because Selancar keeps no passwords") : say("Left out, because Apple Passwords keeps yours")
        case .signIns: say("Signing out in one browser can then sign you out in the other")
        default: ""
        }
    }

    /// What to bring, or how to get a file.
    @ViewBuilder private func more(_ browser: InstalledBrowser) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.needsFile {
                ExportSteps(model: model, browser: browser)
            } else {
                if model.profiles.count > 1 {
                    HStack(spacing: 8) {
                        Text(say("Profile")).words(12).foregroundStyle(Theme.quiet)
                        ChoiceMenu(say("Profile"), selection: Bindable(model).profile) {
                            ForEach(model.profiles) { Text($0.name).tag(OtherBrowser.Profile?.some($0)) }
                        }
                    }
                }
                VStack(spacing: 2) { ForEach(model.kinds) { row($0) } }
                if model.isRefused {
                    note(
                        say(
                            "macOS keeps the folder of \(browser.name) closed to other apps. After Import you can allow access to this one folder."
                        ))
                }
                if let service = browser.source.keyService, model.kinds.contains(where: { $0.isSecret && model.isBringing($0) }) {
                    note(
                        say(
                            "macOS asks for the password of your Mac once, because a key called “\(service)” locks them. Selancar does not see what you type there."
                        ))
                }
                if let refusal = model.refusal { warning(refusal) }
                if model.refusal != nil || browser.source == .safari {
                    ExportSteps(
                        model: model, browser: browser,
                        title: browser.source == .safari ? say("Safari gives its passwords only as a file") : nil)
                }
            }
        }
        .padding(.horizontal, 13).padding(.bottom, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// How one kind of things went, with a check when it is done.
private struct OutcomeRow: View {
    let model: SetupModel
    let kind: ImportKind
    let outcome: Importer.Outcome

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                mark.frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title).words(13, .medium).foregroundStyle(Theme.ink)
                    if let detail {
                        Text(detail).words(12).foregroundStyle(isProblem ? Theme.warning : Theme.quiet).lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if isProblem {
                    QuietButton(title: say("Try Again")) { model.tryAgain(kind) }
                        .disabled(model.importer.state == .working)
                        .accessibilityLabel(say("Try again: \(kind.title)"))
                }
            }
            if case .needsPrimary = outcome {
                PromptField(
                    say("Primary password"), text: Bindable(model).primary, prompt: say("Primary password"), isSecret: true
                )
                .quietField(height: 32)
                .padding(.leading, 28)
            }
        }
        .padding(.vertical, 7)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var mark: some View {
        switch outcome {
        case .waiting: Circle().fill(Theme.hairline).frame(width: 6, height: 6)
        case .working: ProgressView().controlSize(.small).accessibilityLabel(say("Importing…"))
        // The line beside them says the same in words.
        case .done:
            Sign("checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent).accessibilityHidden(true)
        case .problem, .needsPrimary:
            Sign("exclamationmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.warning)
                .accessibilityHidden(true)
        }
    }

    private var isProblem: Bool {
        switch outcome {
        case .problem, .needsPrimary: true
        default: false
        }
    }

    private var detail: String? {
        switch outcome {
        case .waiting, .working: nil
        case .done(let text), .problem(let text): text
        case .needsPrimary(let isWrong):
            isWrong
                ? say("That is not the primary password. Type it, and try again.")
                : say("They are locked with a primary password. Type it, and try again.")
        }
    }
}

/// How the person gets a file out of the other browser, and where to drop it.
private struct ExportSteps: View {
    let model: SetupModel
    let browser: InstalledBrowser
    var title: String?
    @State private var isTarget = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title { Text(title).words(12, .medium).foregroundStyle(Theme.ink) }
            ForEach(Array(browser.steps.enumerated()), id: \.offset) { number, step in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(verbatim: "\(number + 1).").words(12, .medium).foregroundStyle(Theme.quiet).monospacedDigit()
                    Text(step).words(12).foregroundStyle(Theme.quiet).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            Button {
                model.chooseFile()
            } label: {
                Text(say("Drop the file here, or click to choose it")).words(12, .medium).foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background { if isTarget { Rounded(8).fill(Theme.accent.opacity(0.13)) } else { QuietField() } }
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.98))
            .onDrop(of: [.fileURL], isTargeted: $isTarget) { items in
                guard let item = items.first else { return false }
                _ = item.loadObject(ofClass: URL.self) { file, _ in
                    guard let file, file.isFileURL else { return }
                    Task { @MainActor in model.bring(file) }
                }
                return true
            }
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
                    VStack(spacing: 6) {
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
            VStack(spacing: 6) {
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
                ThemeDots(look: model.shell.space.look)
            }
            .padding(.vertical, 3).card().padding(.top, 6)
        }
    }
}

/// The ready themes in one row. The picture of the window beside it shows the chosen one.
private struct ThemeDots: View {
    let look: ProfileLook

    var body: some View {
        HStack(spacing: 0) {
            Text(say("Theme")).words(13, .medium).foregroundStyle(Theme.ink)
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
            Text(say("Appearance")).words(13, .medium).foregroundStyle(Theme.ink)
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
                Text(verbatim: site.name).words(13, .medium).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 0)
                Sign("checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
                    .opacity(isChosen ? 1 : 0)
            }
            .padding(.horizontal, 11).frame(height: 44)
            .background {
                shape.fill(Theme.field)
                if isHovering, !isChosen { shape.fill(Theme.hover) }
            }
            .overlay {
                if isChosen {
                    shape.strokeBorder(Theme.accent, lineWidth: 2)
                } else if DisplayNeeds.shared.increasesContrast {
                    shape.strokeBorder(Theme.hairline)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.985, radius: Theme.cardRadius))
        .onHover { isHovering = $0 }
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
                VStack(spacing: 6) {
                    choice(.make, say("Make Default"), say("Links from other apps open in Selancar"))
                    choice(.week, say("Try It for a Week"), say("After that Selancar asks once if you want to keep it"))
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
                .padding(.vertical, 3).card().padding(.top, 8)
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
