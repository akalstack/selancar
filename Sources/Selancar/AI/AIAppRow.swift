import SelancarAI
import SelancarCore
import SwiftUI

/// One AI app: its name, who pays, and a switch. A click opens it in place, to choose between its own login and a key.
///
/// Settings and Setup both use it. In Setup it does not open.
struct AIAppRow: View {
    let center: AICenter
    let provider: AIProvider
    var isShort = false

    @State private var isOpen = false
    @State private var isEntering = false
    @State private var key = ""
    @State private var isTrying = false
    @State private var problem: String?
    @FocusState private var isInField: Bool
    @Environment(MotionSettings.self) private var motion

    private var core: AICore { center.shared }
    private var source: AISource? { center.sources.first { $0.provider == provider && $0.connection == nil } }
    private var others: [AISource] { center.sources.filter { $0.provider == provider && $0.connection != nil } }
    private var way: AISource.Way { core.way(of: provider) }
    private var keyEnd: String? { core.use(of: provider)?.keyEnd }
    private var isLooking: Bool { center.looking.contains(provider.rawValue) }
    private var line: String { AIList.line(of: source, keyEnd: keyEnd, isLooking: isLooking) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if isShort { name } else { opener }
                if source?.isMissing == true, let page = provider.installPage {
                    Link("How to Install", destination: page).font(.callout)
                        .accessibilityLabel("How to install \(provider.title)")
                }
                if isLooking { ProgressView().controlSize(.small) }
                SwitchButton(title: provider.title, isOn: way != .off) { isOn in Task { await center.setOn(isOn, provider) } }
            }
            if isOpen, !isShort { details.padding(.leading, 30).padding(.top, 12).padding(.bottom, 4).transition(.opacity) }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .setting("\(provider.title) AI app plan sign-in login API key off turn on")
    }

    private var name: some View {
        HStack(spacing: 10) {
            ProviderIcon(provider: provider, size: 16).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(provider.title).foregroundStyle(Theme.ink)
                Text(line).font(.caption).foregroundStyle(source?.isUsedUp == true ? Theme.warning : Theme.quiet)
                    .monospacedDigit().lineLimit(isOpen ? nil : 2).fixedSize(horizontal: false, vertical: true)
                if source?.isReady == true, way == .signIn, let note = provider.planNote {
                    Text(note).font(.caption).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var opener: some View {
        HStack(spacing: 8) {
            name
            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.quiet)
                .rotationEffect(.degrees(isOpen ? 90 : 0))
        }
        .pressable(action: toggle)
        .accessibilityRepresentation {
            Button("\(provider.title). \(line)", action: toggle).accessibilityValue(isOpen ? "Open" : "Closed")
        }
    }

    private func toggle() { withAnimation(motion.morph(.toggle)) { isOpen.toggle() } }

    // MARK: Open

    @ViewBuilder private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            if takesKey(kind: AIModels.kind(of: provider)) {
                WayRow(
                    title: "Use my sign-in on this Mac", detail: signIn,
                    isChosen: way == .signIn
                ) {
                    Task { await center.setWay(.signIn, provider) }
                }
                WayRow(title: "Use an API key", detail: keyDetail, isChosen: way == .key) {
                    if keyEnd == nil { enter() } else { Task { await center.setWay(.key, provider) } }
                }
                if isEntering { field.padding(.leading, 25) } else if keyEnd != nil { keyButtons.padding(.leading, 25) }
                if let problem {
                    Text(problem).font(.caption).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 25)
                }
            } else {
                Text("Your sign-ins and keys are in \(provider.title) itself.").font(.caption).foregroundStyle(Theme.quiet)
            }
            ForEach(others) { login in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(login.name)
                        Text(AIList.line(of: login, keyEnd: nil, isLooking: center.looking.contains(login.id))).font(.caption)
                            .foregroundStyle(Theme.quiet)
                    }
                    Spacer()
                    Button("Remove") { if let id = login.connection { Task { await center.removeLogin(id) } } }
                        .accessibilityLabel("Remove \(login.name)")
                }
            }
            HStack {
                if provider.hasLoginFolders { Button("Add Another Login…", action: addLogin) }
                Spacer()
                if let version = source?.version { Text("Version \(version)").font(.caption).foregroundStyle(Theme.quiet) }
            }
        }
    }

    /// Muse is the AI, and Muse Code the program that is signed in.
    private var signIn: String {
        provider == .muse ? "Uses Muse Code on this Mac" : "What \(provider.title) is signed in with"
    }

    private var keyDetail: String {
        let billed = "Billed by use, outside your plan"
        guard let keyEnd, !keyEnd.isEmpty else { return billed }
        return "Key \(AIList.ending(keyEnd)). \(billed)"
    }

    private var keyButtons: some View {
        HStack(spacing: 8) {
            Button("Change Key…", action: enter)
            Button("Remove Key") { Task { await center.removeKey(provider) } }
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            PromptField("API key for \(provider.title)", text: $key, prompt: "Paste your key", isSecret: true, inset: 10)
                .textFieldStyle(.plain).padding(.horizontal, 10).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.input).strokeBorder(Theme.hairline))
                .focused($isInField).onSubmit(tryKey).onExitCommand(perform: leaveField).disabled(isTrying)
            if isTrying {
                ProgressView().controlSize(.small).accessibilityLabel("Trying the key")
            } else {
                Button("Cancel", action: leaveField)
                Button("Use Key", action: tryKey).disabled(key.trimmed.isEmpty)
            }
        }
        .onAppear { isInField = true }
    }

    private func enter() {
        problem = nil
        withAnimation(motion.morph(.toggle)) { isEntering = true }
    }

    private func leaveField() {
        (key, problem) = ("", nil)
        withAnimation(motion.morph(.toggle)) { isEntering = false }
    }

    /// Tried right here. One that does not work is not kept.
    private func tryKey() {
        guard !isTrying, !key.trimmed.isEmpty else { return }
        (isTrying, problem) = (true, nil)
        Task {
            defer { isTrying = false }
            do {
                try await center.setKey(key, provider)
                leaveField()
            } catch {
                problem = AICenter.words(error)
                isInField = true
            }
        }
    }

    /// Another account of the same app lives in a settings folder of its own.
    private func addLogin() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        panel.message = "Choose the settings folder of the other \(provider.title) login."
        panel.prompt = "Use This Login"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let name = "\(provider.title) (\(folder.lastPathComponent.trimmingCharacters(in: ["."])))"
        Task {
            do { try await center.addLogin(provider, name: name, folder: folder) } catch {
                problem = "This login cannot be used. \(AICenter.words(error))"
            }
        }
    }
}

/// One of two ways.
private struct WayRow: View {
    let title: String
    let detail: String
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().strokeBorder(isChosen ? Theme.accent : Theme.quiet.opacity(0.5), lineWidth: isChosen ? 4.5 : 1.5)
                .frame(width: 15, height: 15).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Theme.ink)
                Text(detail).font(.caption).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .pressable(action: choose)
        .accessibilityRepresentation {
            Button("\(title). \(detail)", action: choose).accessibilityAddTraits(isChosen ? .isSelected : [])
        }
    }
}
