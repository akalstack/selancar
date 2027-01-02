import NuaCore
import NuaEngine
import SwiftUI

/// Importing over the page in view, with what is there left as it is.
struct ImportCard: View {
    let model: BringModel
    let close: () -> Void

    var body: some View {
        CardOverPage(title: title, detail: BringRows.detail(model), width: 480) {
            VStack(alignment: .leading, spacing: 0) {
                BringRows(model: model, limit: 400)
                if model.isWorking {
                    Text(say("You can close this. The import goes on, and Nua tells you when it is done.")).words(12)
                        .foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
                }
            }
        } buttons: {
            buttons
        }
    }

    private var title: String {
        model.hasImported
            ? BringRows.title(model) : model.isWorking ? BringRows.importing(model) : say("Import from Another Browser")
    }

    @ViewBuilder private var buttons: some View {
        if model.hasImported {
            if model.canGoOn { Button(say("Import Another Profile")) { model.another() } }
            Spacer(minLength: 0)
            if model.canOpenGoal {
                Button(say("Open \(BringRows.short(model.goalName))")) {
                    close()
                    model.openGoal()
                }
            }
            Button(say("Done"), action: close).buttonStyle(.main).keyboardShortcut(.defaultAction)
                // Escape as well. It lies behind, or it would take room at the edge.
                .background {
                    Button("", action: close).keyboardShortcut(.cancelAction).frame(width: 0, height: 0).opacity(0)
                        .accessibilityHidden(true)
                }
        } else {
            Spacer(minLength: 0)
            Button(model.isWorking ? say("Close") : say("Cancel"), action: close).keyboardShortcut(.cancelAction)
            Button(BringRows.button(model)) { model.start() }.buttonStyle(.main).keyboardShortcut(.defaultAction)
                .disabled(model.isWorking)
        }
    }
}

/// From whom, what, and where to. In setup and in the card over a page.
struct BringRows: View {
    let model: BringModel
    /// Nil fills the room there is.
    var limit: CGFloat?
    /// Waits until the list has its size.
    @State private var resting: Task<Void, Never>?
    @State private var shown: InstalledBrowser.ID?

    /// Where the list goes for a browser. Its row has the same name without this, and would be found first.
    private struct Place: Hashable {
        /// Nil is the beginning, with the heading above the first one.
        var browser: InstalledBrowser.ID?
    }

    private nonisolated struct Room: Equatable {
        var content: CGFloat = 0
        var seen: CGFloat = 0
        var browser: InstalledBrowser.ID?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { scroll in
                // How it went is short, and is seen as a whole wherever there is room.
                FadingScroll(upTo: isChoosing ? limit : limit.map { _ in .infinity }) {
                    VStack(alignment: .leading, spacing: 6) {
                        if isChoosing { from } else { outcomes }
                        if model.importer.leftover != nil { leftover }
                    }
                    .onGeometryChange(for: Room.self) { [id = isChoosing ? model.browser?.id : nil] content in
                        Room(
                            content: content.size.height, seen: content.bounds(of: .scrollView)?.height ?? 0, browser: id)
                    } action: {
                        reveal($0, scroll)
                    }
                }
            }
            if model.showsGoal, model.importer.outcomes.isEmpty { goal.padding(.top, 10) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.needsFile || model.isRefused { model.look() }
        }
    }

    private var isChoosing: Bool { model.importer.outcomes.isEmpty }

    /// Opens a browser far down in a long list where it can be seen. Not before the card has grown: mostly all of it fits.
    private func reveal(_ room: Room, _ scroll: ScrollViewProxy) {
        resting?.cancel()
        guard room.browser != shown else { return }
        resting = Task {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            shown = room.browser
            guard let id = room.browser, room.content > room.seen + 1 else { return }
            withAnimation(model.shell.motion.morph(.setupStep)) {
                scroll.scrollTo(Place(browser: id == model.browsers.first?.id ? nil : id), anchor: .top)
            }
        }
    }

    @ViewBuilder private var from: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.showsGoal { side(say("From")) }
            SetupChoices {
                if model.browsers.isEmpty {
                    note(say("No other browser was found on this Mac. You can choose a file that one has saved."))
                        .padding(.horizontal, 13).padding(.vertical, 13).frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(model.browsers) { browser in
                    SetupChoice(title: browser.name, isChosen: browser == model.browser, height: 42) {
                        withAnimation(model.shell.motion.morph(.setupStep)) { model.choose(browser) }
                    } icon: {
                        Image(nsImage: browser.icon).resizable().frame(width: 24, height: 24)
                    } more: {
                        more(browser)
                    }
                    // A little above it, so its first line is not in the soft edge.
                    .overlay(alignment: .top) {
                        Color.clear.frame(height: 1).alignmentGuide(.top) { _ in 20 }.id(
                            Place(browser: browser.id))
                    }
                }
            }
            if case .problem(let text) = model.importer.state { warning(text) }
        }
        .id(Place())
        .transition(Self.appearing)
    }

    @ViewBuilder private var outcomes: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(spacing: 0) {
                ForEach(model.importer.outcomes, id: \.kind) {
                    OutcomeRow(model: model, kind: $0.kind, outcome: $0.outcome)
                }
            }
            // As in `SetupChoices`, the first line would lie on the edge.
            .padding(.top, -1).clipShape(Rounded(Theme.cardRadius)).card()
            if let refusal = model.refusal { warning(refusal) }
        }
        .transition(Self.appearing)
    }

    /// Takes the place at once and fades in.
    private static var appearing: AnyTransition { .asymmetric(insertion: .opacity, removal: .identity) }

    static func title(_ model: BringModel) -> String {
        guard model.hasImported else { return say("Bring your things") }
        return model.importer.broughtSomething ? say("Your things are here") : say("Nothing new came over")
    }

    static func detail(_ model: BringModel) -> String {
        guard model.hasImported else {
            return say("From another browser on this Mac. Nothing is changed there, and nothing leaves your Mac.")
        }
        return model.importer.broughtSomething
            ? say("Everything stays on this Mac.") : say("What you have here stayed as it was.")
    }

    /// A name in a button, which has little room, or in a menu, which would push everything else out of the card.
    static func short(_ name: String, most: Int = 24) -> String { name.count > most ? name.prefix(most - 1) + "…" : name }

    /// What the main button does now.
    /// - Parameter isShort: Without the name, where there is no room for it.
    static func button(_ model: BringModel, isShort: Bool = false) -> String {
        if model.isWorking { return say("Importing…") }
        if model.needsFile || model.browser == nil { return say("Choose File…") }
        guard model.showsGoal, !isShort else { return say("Import") }
        return say("Import to \(short(model.goalName))")
    }

    static func importing(_ model: BringModel) -> String { say("Importing to \(model.goalName)") }

    private func side(_ name: String) -> some View {
        Text(name).words(12, .semibold).foregroundStyle(Theme.quiet).accessibilityAddTraits(.isHeader)
    }

    /// It stays below the list of browsers, however long that is.
    private var goal: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                side(say("To"))
                Spacer(minLength: 8)
                ChoiceMenu(say("To"), selection: Binding(get: { model.goal }, set: { model.choose($0) })) {
                    ForEach(model.goals) { profile in
                        Label {
                            Text(Self.short(profile.displayName, most: 30))
                        } icon: {
                            if let mark = ProfileMark.menuImage(profile) { Image(nsImage: mark) }
                        }
                        .tag(ImportGoal.profile(profile.id))
                    }
                    if let new = model.newGoal, case .new(let name) = new {
                        Text(say("New Profile “\(Self.short(name, most: 30))”…")).tag(new)
                    }
                }
                .disabled(model.isWorking)
            }
            .padding(.horizontal, 13).frame(height: 44)
            .card()
            if let note = model.note { self.note(note) }
        }
    }

    private var leftover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(say("The file from your browser also holds your passwords, and anyone who opens it can read them."))
                .words(13).foregroundStyle(Theme.ink).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Button(say("Move File to Trash")) { model.importer.throwAway() }.buttonStyle(.quiet)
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
                ? say("Left out, because Nua keeps no passwords") : say("Left out, because Apple Passwords keeps yours")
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
                            ForEach(model.profiles) { Text(Self.short($0.name, most: 30)).tag(OtherBrowser.Profile?.some($0)) }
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
                            "macOS asks for the password of your Mac once, because a key called “\(service)” locks them. Nua does not see what you type there."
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
    let model: BringModel
    let kind: ImportKind
    let outcome: Importer.Outcome

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                mark.frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title).words(13).foregroundStyle(Theme.ink)
                    if let detail {
                        Text(detail).words(12).foregroundStyle(isProblem ? Theme.warning : Theme.quiet).lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if isProblem {
                    Button(say("Try Again")) { model.tryAgain(kind) }.buttonStyle(.quiet)
                        .disabled(model.importer.state == .working)
                        .accessibilityLabel(say("Try again: \(kind.title)"))
                }
            }
            if case .needsPrimary = outcome {
                PromptField(
                    say("Primary password"), text: Bindable(model).primary, prompt: say("Primary password"), isSecret: true
                )
                .quietField(height: 32)
                .padding(.leading, 26)
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 42, alignment: .leading)
        .overlay(alignment: .top) { Theme.hairline.frame(height: 1).padding(.leading, 39) }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var mark: some View {
        switch outcome {
        case .waiting: Circle().fill(Theme.hairline).frame(width: 6, height: 6)
        case .working: ProgressView().controlSize(.small).accessibilityLabel(say("Importing…"))
        // The line beside them says the same in words.
        case .done:
            Sign("checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent).accessibilityHidden(true)
        // Neither a success nor an error.
        case .nothing:
            Sign("minus").font(.system(size: 12, weight: .regular)).foregroundStyle(Theme.quiet).accessibilityHidden(true)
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
        case .done(let text), .nothing(let text), .problem(let text): text
        case .needsPrimary(let isWrong):
            isWrong
                ? say("That is not the primary password. Type it, and try again.")
                : say("They are locked with a primary password. Type it, and try again.")
        }
    }
}

/// How the person gets a file out of the other browser, and where to drop it.
private struct ExportSteps: View {
    let model: BringModel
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
                    .background {
                        if isTarget { Rounded(Theme.buttonRadius).fill(Theme.accent.opacity(0.13)) } else { QuietField() }
                    }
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
