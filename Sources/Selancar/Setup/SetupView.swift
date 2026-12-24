import SelancarCore
import SelancarEngine
import SwiftUI

/// One choice per screen: words and choices on the left, a small picture of the window on the right that
/// follows every choice. At the end the picture opens into the real window.
struct SetupView: View {
    let model: SetupModel
    @Environment(MotionSettings.self) private var motion

    private static let columnWidth: CGFloat = 340

    private static func columnLeft(_ size: CGSize) -> CGFloat { max(36, size.width * 0.07) }

    /// Where the picture is. It has the shape of the window, because it becomes the window.
    static func picture(in size: CGSize) -> CGRect {
        let left = columnLeft(size) + columnWidth + max(32, size.width * 0.05)
        let width = min(size.width - left - max(24, size.width * 0.05), (size.height - 120) * size.width / max(size.height, 1))
        let height = width * size.height / max(size.width, 1)
        return CGRect(x: left, y: (size.height - height) / 2, width: width, height: height)
    }

    var body: some View {
        let _ = WorkCount.built("SetupView")
        GeometryReader { window in
            let size = window.size
            let isWelcome = model.step == .welcome
            let picture = Self.picture(in: size)
            let left = Self.columnLeft(size)
            ZStack(alignment: .topLeading) {
                Theme.chrome.accessibilityHidden(true)

                WindowPicture(model: model, window: size)
                    .frame(width: picture.width, height: picture.height)
                    .offset(x: picture.minX + (isWelcome && motion.effects != .reduced ? 60 : 0), y: picture.minY)
                    .opacity(isWelcome ? 0 : 1)
                    .accessibilityHidden(true)

                // The same logo the whole way.
                let logo: CGFloat = isWelcome ? 132 : 40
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
                    .frame(width: Self.columnWidth, height: size.height - columnTop(size) * 2 - 56 - 52, alignment: .topLeading)
                    .offset(x: left, y: columnTop(size) + 56)

                if !isWelcome {
                    Buttons(model: model)
                        .frame(width: Self.columnWidth)
                        .offset(x: left, y: size.height - columnTop(size) - 36)
                        .transition(.opacity)
                }
            }
        }
        .background(Theme.chrome)
        .ignoresSafeArea()
    }

    private func columnTop(_ size: CGSize) -> CGFloat { max(52, size.height * 0.13) }

    private var steps: some View {
        ZStack(alignment: .topLeading) {
            switch model.step {
            case .welcome: EmptyView()
            case .bring: BringStep(model: model).transition(slide)
            case .passwords: PasswordStep(model: model).transition(slide)
            case .ai: AIStep(model: model).transition(slide)
            case .look: LookStep(model: model).transition(slide)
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

private struct Welcome: View {
    let model: SetupModel
    @Environment(MotionSettings.self) private var motion
    @State private var isHere = false

    var body: some View {
        VStack(spacing: 10) {
            Theme.title("Welcome to Selancar", size: 33).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Set it up in under a minute, or skip and change it later.")
                .font(.system(size: 14)).foregroundStyle(Theme.quiet)
            HStack(spacing: 8) {
                QuietButton(title: "Skip setup") { model.finish() }
                MainButton(title: "Get started") { model.next() }
            }
            .padding(.top, 18)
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
            if model.step != .ready, !(model.step == .bring && model.hasImported) {
                QuietButton(title: model.isSingle ? "Cancel" : "Skip") { model.skip() }
            }
            MainButton(title: title) { model.next() }
                .disabled(model.importer.state == .working || model.passwords.importing == .working)
        }
    }

    /// Back, and how far it is.
    private var way: some View {
        HStack(spacing: 8) {
            IconButton(symbol: "chevron.left", label: "Back", iconSize: 12) { model.back() }.padding(.leading, -11)
            HStack(spacing: 5) {
                ForEach(model.steps.dropFirst(), id: \.self) { step in
                    Capsule().fill(step == model.step ? Theme.accent : Theme.hairline)
                        .frame(width: step == model.step ? 16 : 6, height: 6)
                }
            }
            .accessibilityElement()
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel("Step \(model.steps.firstIndex(of: model.step) ?? 0) of \(model.steps.count - 1)")
        }
    }

    private var title: String {
        switch model.step {
        case .bring:
            model.hasImported
                ? (model.isSingle ? "Done" : "Continue")
                : model.importer.state == .working
                    ? "Importing…" : model.needsFile || model.browser == nil ? "Choose File…" : "Import"
        case .passwords: model.passwords.importing == .working ? "Importing…" : model.bringsPasswords ? "Import" : "Continue"
        case .ready: "Start browsing"
        default: "Continue"
        }
    }
}

private struct MainButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.onAccent)
                .padding(.horizontal, 16).frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent))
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
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 14).frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.field))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.96))
    }
}

// MARK: Steps

private struct StepText: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Theme.title(title, size: 26).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(detail).font(.system(size: 13)).foregroundStyle(Theme.quiet).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        // Other words take the place at once and fade in.
        .id(title)
        .transition(.asymmetric(insertion: .opacity, removal: .identity))
        .padding(.bottom, 16)
    }
}

/// One of several choices. The chosen one can hold more, inside the same card.
private struct Choice<Icon: View, More: View>: View {
    static var inset: CGFloat { 13 }
    let title: String
    var detail = ""
    let isChosen: Bool
    var height: CGFloat = 52
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let more: () -> More

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        VStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: 11) {
                    icon()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                        if !detail.isEmpty { Text(detail).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1) }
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
        .background(shape.fill(Theme.surface))
        .overlay(
            shape.strokeBorder(isChosen ? Theme.accent : Theme.hairline, lineWidth: isChosen ? 1.5 : 1).allowsHitTesting(false))
    }
}

extension Choice where More == EmptyView {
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
                title: "Keep your passwords", detail: "One place saves them and fills them in. You can change it in Settings.")
            FadingScroll {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(PasswordPlace.allCases, id: \.self) { place in
                        let canChoose = passwords.canChoose(place)
                        Choice(title: place.title, detail: detail(place), isChosen: passwords.place == place) {
                            model.choose(place)
                        } icon: {
                            Image(systemName: symbol(place)).font(.system(size: 15, weight: .medium)).foregroundStyle(
                                Theme.accent
                            )
                            .frame(width: 24)
                        } more: {
                            if place == .selancar { more }
                        }
                        .disabled(!canChoose).opacity(canChoose ? 1 : 0.55)
                    }
                }
            }
            .disabled(passwords.importing == .working)
        }
    }

    @ViewBuilder private var more: some View {
        let passwords = model.passwords
        VStack(alignment: .leading, spacing: 8) {
            if model.canBringPasswords {
                Toggle("Import them from Chrome", isOn: Bindable(model).bringsPasswords)
                    .toggleStyle(.checkbox).font(.system(size: 12.5)).foregroundStyle(Theme.ink)
                if model.bringsPasswords {
                    note(
                        "macOS asks for the password of your Mac, because a key called “Chrome Safe Storage” locks them. "
                            + "Selancar does not see what you type there. Nothing is changed in Chrome.")
                }
            }
            switch passwords.importing {
            case .idle: EmptyView()
            case .working: note("Importing…")
            case .done(let text): note(text + ".")
            case .problem(let text): note(text, isProblem: true)
            }
        }
        .padding(.horizontal, 13).padding(.bottom, isEmpty ? 0 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var isEmpty: Bool { !model.canBringPasswords && model.passwords.importing == .idle }

    private func note(_ text: String, isProblem: Bool = false) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(isProblem ? Theme.warning : Theme.quiet).lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func detail(_ place: PasswordPlace) -> String {
        switch place {
        case .selancar: "On this Mac, locked with your Keychain"
        case .apple: model.passwords.canChoose(.apple) ? "The ones on your iPhone and Mac" : "Not available yet"
        case .off: "For an extension such as Bitwarden, or none"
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
            if model.hasImported, model.importer.leftover != nil {
                VStack(alignment: .leading, spacing: 10) {
                    Text("The file from your browser also holds your passwords, and anyone who opens it can read them.")
                        .font(.system(size: 13)).foregroundStyle(Theme.ink).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    QuietButton(title: "Move File to Trash") { model.importer.throwAway() }
                }
            }
            if !model.hasImported {
                FadingScroll {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(model.browsers) { browser in
                            Choice(title: browser.name, isChosen: browser == model.browser, height: 42) {
                                withAnimation(model.shell.motion.morph(.setupStep)) { model.choose(browser) }
                            } icon: {
                                Image(nsImage: browser.icon).resizable().frame(width: 24, height: 24)
                            } more: {
                                more(browser)
                            }
                        }
                        if case .problem(let text) = model.importer.state {
                            Text(text).font(.system(size: 12)).foregroundStyle(Theme.warning)
                                .fixedSize(horizontal: false, vertical: true).padding(.top, 6)
                        }
                    }
                }
                .disabled(model.importer.state == .working)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.needsFile { model.look() }
        }
    }

    private var title: String { model.hasImported ? "Your things are here" : "Bring your things" }

    private var detail: String {
        if case .done(let text) = model.importer.state { return text + ". Everything stays on this Mac." }
        return "From another browser on this Mac. Nothing is changed there, and nothing leaves your Mac."
    }

    /// What to bring, or how to get a file.
    @ViewBuilder private func more(_ browser: InstalledBrowser) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.needsFile {
                Text(browser.guide).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if browser.source == .safari {
                    Text("For open tabs too, allow Selancar under Full Disk Access and open it again.")
                        .font(.system(size: 12)).foregroundStyle(Theme.quiet).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open System Settings") { model.openPrivacySettings() }
                        .buttonStyle(PressStyle(scale: 0.96))
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent)
                }
            } else {
                if model.profiles.count > 1 {
                    HStack(spacing: 8) {
                        Text("Profile").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                        Picker("Profile", selection: Bindable(model).profile) {
                            ForEach(model.profiles) { Text($0.name).tag(OtherBrowser.Profile?.some($0)) }
                        }
                        .labelsHidden().controlSize(.small).fixedSize()
                    }
                }
                HStack(spacing: 6) {
                    ForEach(ImportKind.allCases) { item in
                        let isOn = model.brings.contains(item)
                        Button {
                            if isOn { model.brings.remove(item) } else { model.brings.insert(item) }
                        } label: {
                            Text(item.title).font(.system(size: 12, weight: .medium))
                                .foregroundStyle(isOn ? Theme.accent : Theme.quiet)
                                .padding(.horizontal, 9).frame(height: 26)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(isOn ? Theme.accent.opacity(0.13) : Theme.field))
                        }
                        .buttonStyle(PressStyle(scale: 0.96))
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                Text("Passwords cannot be brought along yet.").font(.system(size: 12)).foregroundStyle(Theme.quiet)
            }
        }
        .padding(.horizontal, 13).padding(.bottom, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AIStep: View {
    let model: SetupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepText(
                title: "How much AI do you want?",
                detail: "On means ready to use, not running. What you turn off disappears from the window.")
            ScrollViewReader { scroll in
                FadingScroll {
                    VStack(spacing: 6) {
                        option(.all, "All AI features", "Chat, browsing and small helpers")
                        Choice(
                            title: "Choose what I want", detail: "Turn single features on or off",
                            isChosen: model.aiChoice == .some
                        ) {
                            model.choose(.some)
                        } icon: {
                            EmptyView()
                        } more: {
                            VStack(spacing: 0) { AISwitches(ai: model.shell.ai, inset: 13, hasDividers: true) }
                        }
                        // A little above the card, so its first line is not in the soft edge.
                        .overlay(alignment: .top) {
                            Color.clear.frame(height: 1).alignmentGuide(.top) { _ in 16 }.id(SetupModel.AIChoice.some)
                        }
                        option(.none, "No AI", "A plain browser, with nothing of AI in it")
                        if model.aiChoice != .none, let center = model.shell.center { found(center) }
                    }
                }
                // In a low window the switches would open below the edge.
                .onChange(of: model.aiChoice, initial: true) {
                    guard model.aiChoice == .some else { return }
                    withAnimation(model.shell.motion.morph(.setupStep)) {
                        scroll.scrollTo(SetupModel.AIChoice.some, anchor: .top)
                    }
                }
            }
        }
    }

    /// What is on this Mac, so nobody has to open Settings for it.
    @ViewBuilder private func found(_ center: AICenter) -> some View {
        let apps = AICore.apps.filter { app in
            center.sources.contains { $0.provider == app && ($0.isOff || $0.version != nil) }
        }
        VStack(alignment: .leading, spacing: 8) {
            Text(
                apps.isEmpty && center.hasLooked
                    ? "No AI app was found. You can add one later in Settings." : "AI apps on this Mac"
            )
            .font(.system(size: 12)).foregroundStyle(Theme.quiet)
            ForEach(apps) { AIAppRow(center: center, provider: $0, isShort: true).font(.system(size: 13)).frame(minHeight: 36) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 13).padding(.top, 10)
        // A run for trying things out starts nobody's AI.
        .task { if !center.shared.home.isTemporary { await center.look() } }
    }

    private func option(_ choice: SetupModel.AIChoice, _ title: String, _ detail: String) -> some View {
        Choice(title: title, detail: detail, isChosen: model.aiChoice == choice) {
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
            StepText(title: "Make it yours", detail: "Both keep every tab and pin. You can switch at any time in Settings.")
            VStack(spacing: 6) {
                Choice(
                    title: "Tabs in the sidebar", detail: "Room for many tabs and long titles", isChosen: look.tabs == .vertical
                ) {
                    model.choose(.vertical)
                } icon: {
                    Image(systemName: "sidebar.left").font(.system(size: 16)).foregroundStyle(Theme.quiet).frame(width: 24)
                }
                Choice(title: "Tabs on top", detail: "More width for the page", isChosen: look.tabs == .horizontal) {
                    model.choose(.horizontal)
                } icon: {
                    Image(systemName: "menubar.rectangle").font(.system(size: 16)).foregroundStyle(Theme.quiet).frame(width: 24)
                }
            }
            AppearanceRow(look: look).padding(.top, 6)
        }
    }
}

/// Its own control: the one of macOS turns grey while the window is not in front.
private struct AppearanceRow: View {
    let look: LookSettings
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        HStack(spacing: 0) {
            Text("Appearance").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                ForEach(Appearance.allCases) { choice in
                    let isChosen = look.appearance == choice
                    Button {
                        withAnimation(motion.fade) { look.set(choice) }
                    } label: {
                        Text(choice.rawValue.capitalized).font(.system(size: 12, weight: .medium))
                            .foregroundStyle(isChosen ? Theme.onAccent : Theme.quiet)
                            .padding(.horizontal, 10).frame(height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isChosen ? Theme.accent : .clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle(scale: 0.96))
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.field))
        }
        .padding(.leading, 13).padding(.trailing, 10).frame(height: 46)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.surface).strokeBorder(Theme.hairline)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Appearance")
    }
}

private struct ReadyStep: View {
    let model: SetupModel

    var body: some View {
        StepText(
            title: "Ready",
            detail: "Type an address, a few words to search"
                + (model.shell.ai.isOn(.chat) ? ", or a question for AI" : "")
                + ". The input shows where Return goes, and Tab changes it.")
    }
}
