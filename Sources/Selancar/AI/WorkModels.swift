import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// Which model does what: one for everything, or one each for chats, routines and quick jobs.
nonisolated extension AiWork {
    var title: String {
        switch self {
        case .chats: say("Chats")
        case .routines: say("Routines")
        case .quickJobs: say("Quick jobs")
        }
    }

    var summary: String {
        switch self {
        case .chats: say("Chats and tasks you start")
        case .routines: say("Work that runs by itself")
        case .quickJobs: say("Tidy tabs, tidy memory, skill texts")
        }
    }
}

nonisolated extension AiSettings {
    /// The person's own choice for this kind of work. Nil is the same as for chats.
    subscript(work: AiWork) -> AiChoice? {
        get {
            switch work {
            case .chats: defaultAi
            case .routines: routineAi
            case .quickJobs: quickAi
            }
        }
        set {
            switch work {
            case .chats: defaultAi = newValue
            case .routines: routineAi = newValue
            case .quickJobs: quickAi = newValue
            }
        }
    }

    /// Whether this kind of work has a model of its own now.
    func isOwn(_ work: AiWork) -> Bool { work != .chats && modelsApart && self[work] != nil }
}

/// A model that was chosen for work in the background cannot answer now.
struct ModelMissing: Error {
    var text: String
}

extension AICore {
    /// Who does this kind of work.
    ///
    /// Another AI steps in only for one that is online too, and that nobody chose for just this work. What was meant to stay
    /// on this Mac never goes online by itself.
    func choice(for work: AiWork) -> AiChoice? {
        guard work != .chats, let settings, let wanted = aiFor(work: work, settings: settings) else { return defaultChoice }
        let isOff = source(of: wanted)?.isOff == true
        return settings.isOwn(work) || isReady(wanted) || isOff || wanted.kind == .api ? wanted : defaultChoice
    }

    private func isReady(_ choice: AiChoice) -> Bool { !hasLooked || source(of: choice)?.isReady == true }

    /// Why work of this kind cannot be done now, in one line. Nil when it can, or when nobody has looked yet.
    func problem(with work: AiWork) -> String? {
        guard hasLooked, let choice = choice(for: work), !isReady(choice) else { return nil }
        guard let source = source(of: choice) else { return say("\(name(of: choice)) is no longer there. Choose another model.") }
        if source.isOff { return say("\(source.name) is off. Turn it on or choose another model.") }
        return say("\(source.name) is not ready. \(source.problem ?? "")").trimmingCharacters(in: .whitespaces)
    }

    /// The model of a choice is gone from the list of its AI, so its default does the work again.
    func dropPicks(from source: AISource) -> String? {
        var lost: String?
        for work in [AiWork.chats, .routines, .quickJobs] {
            guard let choice = settings?[work], choice.kind == source.kind, choice.connection == source.connection,
                let picked = AIModels.picked(in: choice), let model = source.defaultModel,
                !source.models.contains(where: { $0.id == picked })
            else { continue }
            let gone = self.source(of: choice)?.models.first { $0.id == picked }?.name ?? AIModels.readable(picked)
            let who = work == .chats ? say("New chats") : work.title
            lost = lost ?? say("\(gone) is no longer offered. \(who) use \(source.name) · \(source.title(of: model)).")
            changeSettings { if $0[work]?.model == picked { $0[work]?.model = nil } }
        }
        return lost
    }
}

extension AICenter {
    func choice(for work: AiWork) -> AiChoice? { shared.choice(for: work) }
    func problem(with work: AiWork) -> String? { shared.problem(with: work) }
}

// MARK: The list, opened from Settings

extension PickerModel {
    /// The list of models can also choose for a kind of work. Then it opens below a button of Settings.
    struct Setting: Equatable {
        var work: AiWork
        /// The button, in the window.
        var button: CGRect
    }
}

extension ShellModel {
    /// The choice the open list of models is about. Nil when it is the same as for chats.
    var pickedAI: AIChoice? {
        guard let setting = picker.setting else { return currentAI }
        guard setting.work != .chats else { return center?.defaultChoice }
        return center?.settings?[setting.work]
    }

    var pickedModel: AISource.Model? { pickedAI.flatMap { center?.model(of: $0) } }

    func openModels(for work: AiWork, below button: CGRect) {
        if picker.justClosed == .providers { return picker.justClosed = nil }
        if picker.isOpen { return closePicker() }
        picker.setting = .init(work: work, button: button)
        openPicker(.providers, from: .pointer)
    }

    func set(_ choice: AIChoice?, for work: AiWork) {
        center?.changeSettings { $0[work] = choice }
        countModelChoices()
    }

    /// "Same as chats", with the model that is.
    var sameAsChats: AIList.Row? {
        guard let work = picker.setting?.work, work != .chats, picker.query.isEmpty, let center else { return nil }
        return AIList.Row(id: "same", kind: .sameAsChats(center.defaultChoice.map(center.name(of:)) ?? ""))
    }

    /// Why a model cannot be chosen for the work the list is about.
    func refusal(_ model: AISource.Model?) -> String? {
        picker.setting?.work == .routines && model?.canAct == false ? say("Cannot use pages") : nil
    }
}

// MARK: In Settings

struct ModelSettings: View {
    let shell: ShellModel
    let center: AICenter

    var body: some View {
        let isApart = center.settings?.modelsApart == true
        Section {
            SwitchRow(title: say("Use one model for everything"), detail: say("Chats, routines and quick jobs"), isOn: !isApart) {
                isOne in
                center.changeSettings { $0.modelsApart = !isOne }
            }
            if isApart {
                ForEach([AiWork.chats, .routines, .quickJobs], id: \.self) { work in
                    ModelRow(shell: shell, center: center, title: work.title, detail: work.summary, work: work)
                }
            } else {
                ModelRow(shell: shell, center: center, title: say("Model"), detail: "", work: .chats)
            }
        } header: {
            Text(say("Models"))
        } footer: {
            Text(
                isApart
                    ? say("Choosing a model in a chat no longer changes your background work. A routine can still have its own.")
                    : say("Choosing a model in a new chat changes it here too.")
            )
            .modifier(SettingsFooter())
        }
    }
}

/// A kind of work and the button with its model, which opens the same list as in a chat.
private struct ModelRow: View {
    let shell: ShellModel
    let center: AICenter
    let title: String
    let detail: String
    let work: AiWork
    @State private var place = ButtonPlace()
    @State private var isHovering = false

    private var choice: AIChoice? { work == .chats ? center.defaultChoice : center.settings?[work] }
    private var name: String {
        if let choice { return center.name(of: choice) }
        return work == .chats ? say("Nobody is ready") : say("Same as chats")
    }
    private var effort: String? { choice?.effort.map { say("\(AIModels.effortTitle($0)) effort") } }

    var body: some View {
        let problem = center.problem(with: work)
        let isOpen = shell.picker.setting?.work == work && shell.picker.isOpen
        LabeledContent {
            Button {
                shell.openModels(for: work, below: place.inWindow())
            } label: {
                HStack(spacing: 8) {
                    if let choice, let source = center.source(of: choice) {
                        ProviderIcon(provider: source.provider, size: 14)
                    }
                    Text(name).words(13).foregroundStyle(choice == nil ? Theme.quiet : Theme.ink).lineLimit(1)
                    Sign("chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.symbol)
                }
                .padding(.horizontal, 10).frame(height: 28)
                .background {
                    QuietField()
                    if isHovering || isOpen { Rounded(Theme.buttonRadius).fill(Theme.hover) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.98))
            .onHover { isHovering = $0 }
            .background(ButtonPlaceView(place: place))
            .accessibilityLabel(work == .chats && title == say("Model") ? say("Model for everything") : say("Model: \(title)"))
            .accessibilityValue([name, effort].compactMap { $0 }.joined(separator: ", "))
        } label: {
            Text(title)
            let line = problem ?? [detail, effort].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            if !line.isEmpty { Text(line).words(12).foregroundStyle(problem == nil ? Theme.quiet : Theme.warning) }
        }
        .setting("\(title) \(detail) " + say(search: "model AI Claude Codex OpenCode Grok Build Antigravity Muse effort default"))
    }
}

/// Where a button is in the window, asked only when it is clicked.
@MainActor private final class ButtonPlace {
    weak var view: NSView?

    func inWindow() -> CGRect {
        guard let view, let content = view.window?.contentView else { return .zero }
        let frame = view.convert(view.bounds, to: nil)
        return CGRect(x: frame.minX, y: content.bounds.height - frame.maxY, width: frame.width, height: frame.height)
    }
}

private struct ButtonPlaceView: NSViewRepresentable {
    let place: ButtonPlace

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        place.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { place.view = view }
}
