import SelancarAI
import SelancarCore
import SwiftUI

/// A program Selancar can get from its maker, only after a click: OpenCode, which also does the work for added models and
/// for a key whose own app is not on this Mac, and Grok Build.
@Observable
final class ProgramHelper {
    @ObservationIgnored private unowned let shared: AICore
    let provider: AIProvider
    private(set) var state: ProgramState?
    /// From 0 to 1, while it is on its way.
    private(set) var progress: Double?
    private(set) var problem: String?
    @ObservationIgnored private var work: Task<Bool, Never>?

    init(_ provider: AIProvider, shared: AICore) { (self.provider, self.shared) = (provider, shared) }

    private var kind: AiKind { AIModels.kind(of: provider) }
    var name: String { provider.title }

    var isHere: Bool { state?.isOurs == true }
    var size: String { "\(state?.megabytes ?? downloadSize(kind: kind) ?? 0) MB" }

    /// What a button says that fetches it.
    var action: String { progress.map { say("Getting \(name)… \(Int($0 * 100))%") } ?? say("Get \(name) (\(size))") }

    /// - Parameter core: One that is still on its way to the others.
    func look(in core: Core? = nil) async {
        if let now = try? await (core ?? shared.core)?.programState(kind: kind) { state = now }
    }

    /// Whoever asks while it is on its way waits for the same one.
    @discardableResult
    func get() async -> Bool {
        if let work { return await work.value }
        guard let core = shared.core else { return false }
        (progress, problem) = (0, nil)
        let task = Task {
            let watch = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(200))
                    guard !Task.isCancelled, let self, progress != nil else { return }
                    progress = core.programProgress(kind: kind)
                }
            }
            defer { watch.cancel() }
            do {
                try await core.getProgram(kind: kind)
                return true
            } catch {
                if !isStopping { problem = AICenter.words(error) }
                return false
            }
        }
        work = task
        let isThere = await task.value
        (work, progress, isStopping) = (nil, nil, false)
        await look()
        if isThere { await shared.look() }
        return isThere
    }

    @ObservationIgnored private var isStopping = false

    func stop() {
        guard work != nil else { return }
        isStopping = true
        shared.core?.stopGetting(kind: kind)
    }

    func remove() async {
        try? await shared.core?.removeProgram(kind: kind)
        await look()
        await shared.look()
    }
}

/// OpenCode in Settings, beside the models that need it.
struct OpenCodeRow: View {
    let helper: ProgramHelper

    var body: some View {
        LabeledContent {
            if helper.progress != nil {
                Button(say("Stop"), action: helper.stop).accessibilityLabel(say("Stop getting OpenCode"))
            } else if helper.isHere {
                Button(say("Remove")) { Task { await helper.remove() } }.accessibilityLabel(say("Remove OpenCode"))
            } else if helper.state?.isInstalled == false {
                Button(say("Download (\(helper.size))")) { Task { await helper.get() } }.accessibilityLabel(
                    say("Download OpenCode"))
            }
        } label: {
            Text("OpenCode")
            Text(line).words(10).foregroundStyle(helper.problem == nil ? Theme.quiet : Theme.warning).monospacedDigit()
            if let progress = helper.progress {
                ProgressView(value: progress).progressViewStyle(.linear).frame(maxWidth: 260)
                    .accessibilityLabel(say("Getting OpenCode"))
            }
        }
        .setting(say(search: "OpenCode download added models API local agent program"))
    }

    private var line: String {
        if let progress = helper.progress { return say("On its way, \(Int(progress * 100))% of \(helper.size)") }
        if let problem = helper.problem { return problem }
        if helper.isHere { return say("Version \(helper.state?.version ?? ""), only used by Selancar") }
        if helper.state?.isInstalled == true { return say("The one on this Mac does the work for these models") }
        return say("Large added models need this free program (MIT license)")
    }
}
