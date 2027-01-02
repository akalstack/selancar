import AppKit
import NuaAI
import NuaCore
import SwiftUI

/// What AI remembers of this profile, and the folder with the person's notes. The core keeps both.
@Observable
final class Memory {
    @ObservationIgnored unowned let center: AICenter
    @ObservationIgnored unowned let host: ProfileAI
    /// What was tidied, and what only the person can decide.
    private(set) var tidied = TidyState(changes: [], questions: [], kept: [], lastAt: nil, was: 0, became: 0, isDue: false)
    var isTidying = false
    @ObservationIgnored var waitsUntil = Date.distantPast
    private(set) var all: [String] = []
    private(set) var notes: NotesFolder?
    private(set) var problem: String?
    @ObservationIgnored private var reading: Task<Void, Never>?

    init(center: AICenter, host: ProfileAI) {
        self.center = center
        self.host = host
    }

    func read(_ engine: Engine) async {
        all = (try? await engine.memories()) ?? []
        if let state = try? await engine.memoryTidying() { tidied = state }
        notes = (try? await engine.notesFolder()) ?? nil
    }

    func readAgain() {
        guard reading == nil else { return }
        reading = Task { [host, center] in
            defer { keep(host, center) }
            defer { reading = nil }
            if let engine = center.engine { await read(engine) }
        }
    }

    /// Also when the file was changed elsewhere.
    func look() async { if let engine = try? await center.open() { await read(engine) } }

    /// - Returns: False when it did not work. `problem` says why.
    @discardableResult
    func change(_ body: (Engine) async throws -> Void) async -> Bool {
        problem = nil
        do {
            let engine = try await center.open()
            try await body(engine)
            await read(engine)
            return true
        } catch {
            problem = AICenter.words(error)
            return false
        }
    }

    func note(_ problem: String?) { self.problem = problem }

    func add(_ text: String) async -> Bool { await change { _ = try await $0.addMemory(text: text) } }
    func change(_ old: String, to new: String) async -> Bool {
        await change { _ = try await $0.changeMemory(old: old, new: new) }
    }
    /// - Returns: Its place, for an Undo. Nil when it did not work.
    func forget(_ text: String) async -> UInt32? {
        var place: UInt32?
        await change { place = try await $0.forgetMemory(text: text) }
        return place
    }
    func putBack(_ text: String, at place: UInt32) async { await change { try await $0.putBackMemory(text: text, at: place) } }

    func showInFinder() async {
        await change {
            let file = try await $0.memoryFile()
            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: file)])
        }
    }

    func chooseNotes() async {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message =
            say(
                "Choose the folder that holds your notes. What AI reads in it goes to the AI of that chat. With a local model it stays on this Mac."
            )
        panel.prompt = say("Use This Folder")
        guard await panel.begin() == .OK, let folder = panel.url else { return }
        await setNotes(NotesFolder(path: folder.path, maySave: false))
    }

    func setNotes(_ folder: NotesFolder?) async { await change { try await $0.setNotesFolder(folder: folder) } }
}

/// In Settings, with AI.
struct MemorySettings: View {
    let shell: ShellModel
    let memory: Memory
    @State private var isOpen = false

    var body: some View {
        if shell.ai.isOn(.memory) {
            Section {
                LabeledContent {
                    Button(say("Show…")) { isOpen = true }
                } label: {
                    Text(
                        memory.all.isEmpty
                            ? say("Nothing yet") : say(memory.all.count, "1 memory", "\(memory.all.count) memories"))
                    Text(say("AI adds one when you ask it to")).words(12).foregroundStyle(Theme.quiet)
                }
                if !shell.space.isPrivate, let center = shell.center { MemoryTidyRows(center: center, memory: memory) }
            } header: {
                Text(say("Memory"))
            } footer: {
                Text(
                    [say("AI sees your memories in every chat of this profile. They are in a file on this Mac."), tidying]
                        .compactMap { $0 }.joined(separator: " ")
                )
                .modifier(SettingsFooter())
            }
            .task { await memory.look() }
            .sheet(isPresented: $isOpen) { MemoryPage(shell: shell, memory: memory) { isOpen = false }.asSheet() }
        }
        // A private window never gets them.
        if !shell.space.isPrivate { notes }
    }

    private var tidying: String? { shell.space.isPrivate ? nil : shell.center.map(MemoryTidyRows.footer) }

    private var notes: some View {
        Section {
            if let notes = memory.notes {
                LabeledContent {
                    Button(say("Disconnect")) { Task { await memory.setNotes(nil) } }
                } label: {
                    Text((notes.path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Text((notes.path as NSString).abbreviatingWithTildeInPath).words(12).foregroundStyle(Theme.quiet)
                        .lineLimit(2).truncationMode(.middle)
                }
                SwitchRow(title: say("Let AI save notes"), detail: say("It shows you each one before"), isOn: notes.maySave) {
                    isOn in
                    Task { await memory.setNotes(NotesFolder(path: notes.path, maySave: isOn)) }
                }
            } else {
                LabeledContent {
                    Button(say("Choose…")) { Task { await memory.chooseNotes() } }
                } label: {
                    Text(say("Folder with your notes"))
                    Text(say("Markdown and text files")).words(12).foregroundStyle(Theme.quiet)
                }
            }
            if let problem = memory.problem, !isOpen { Text(problem).words(12).foregroundStyle(Theme.warning) }
        } header: {
            SettingsHeading(
                say("Notes"),
                about:
                    say(
                        "AI finds and reads what fits your question. Notes it reads go to the AI of that chat, and with a local model they stay on this Mac. Nothing is ever deleted or moved."
                    )
            )
        }
        .task { await memory.look() }
    }
}

/// Every memory, to change or forget.
struct MemoryPage: View {
    let shell: ShellModel
    let memory: Memory
    let close: () -> Void
    @State private var new = ""
    @State private var edited: String?
    @State private var words = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(say("Memory")).words(15, .semibold).foregroundStyle(Theme.ink)
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                PromptField(say("New memory"), text: $new, prompt: say("I am vegetarian"))
                    .quietField(height: 30).onSubmit(add)
                Button(say("Add"), action: add).disabled(new.trimmed.isEmpty)
            }
            .padding(.horizontal, 20).padding(.bottom, 8)
            if let problem = memory.problem {
                Text(problem).words(12).foregroundStyle(Theme.warning).padding(.horizontal, 20).padding(.bottom, 6)
            }
            FadingScroll {
                LazyVStack(alignment: .leading, spacing: 0) { ForEach(memory.all.reversed(), id: \.self) { row($0) } }
                    .padding(.horizontal, 12).padding(.bottom, 10)
            }
            .overlay {
                if memory.all.isEmpty {
                    Text(say("Nothing yet. Say “remember that…” in a chat, or write it here.")).words(13)
                        .foregroundStyle(Theme.quiet).multilineTextAlignment(.center).padding(40)
                }
            }
            HStack {
                Button(say("Show in Finder")) { Task { await memory.showInFinder() } }
                if !memory.host.isPrivate {
                    Button(memory.isTidying ? say("Tidying…") : say("Tidy Now")) { Task { await memory.tidy() } }
                        .disabled(memory.isTidying || memory.all.count < 2)
                }
                Spacer()
                Button(say("Done"), action: close).buttonStyle(.main).keyboardShortcut(edited == nil ? .defaultAction : nil)
            }
            .padding(.horizontal, 20).padding(.vertical, 16)
        }
        .removalNotice(shell)
        .frame(width: 480, height: 520)
        .background(Theme.surface)
        .buttonStyle(.quiet)
        .task { await memory.look() }
    }

    @ViewBuilder private func row(_ text: String) -> some View {
        let isKept = memory.tidied.kept.contains(text)
        if edited == text {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField(say("Memory"), text: $words, axis: .vertical).makesNewLines().textFieldStyle(.plain).words(13)
                    .lineLimit(1...6)
                    .focused($isEditing).onSubmit(save).onExitCommand { edited = nil }
                Button(say("Cancel")) { edited = nil }
                Button(say("Save"), action: save).disabled(words.trimmed.isEmpty)
            }
            .padding(8).background(Rounded(Theme.buttonRadius).fill(Theme.field))
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(text).words(13).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if isKept {
                    Sign("pin").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.symbol)
                        .help(say("Stays as it is")).accessibilityLabel(say("Stays as it is"))
                }
                Spacer(minLength: 8)
                RowButton(symbol: "pencil", label: say("Change"), reach: .around(2)) {
                    (edited, words, isEditing) = (text, text, true)
                }
                RowButton(symbol: "trash", label: say("Forget"), reach: .around(2)) {
                    shell.forget(text, in: memory)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .contentShape(Rectangle())
            .contextMenu {
                Button(isKept ? say("Let It Be Tidied") : say("Keep as It Is")) {
                    Task { await memory.keepAsItIs(text, !isKept) }
                }
                Button(say("Forget")) { shell.forget(text, in: memory) }
            }
            .accessibilityElement(children: .contain).accessibilityLabel(text)
        }
    }

    private func add() {
        let text = new
        Task { if await memory.add(text) { new = "" } }
    }

    private func save() {
        guard let old = edited else { return }
        let next = words
        Task { if await memory.change(old, to: next) { edited = nil } }
    }
}
