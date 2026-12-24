import AppKit
import SelancarAI
import SelancarCore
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

    func say(_ text: String?) { problem = text }

    func add(_ text: String) async -> Bool { await change { _ = try await $0.addMemory(text: text) } }
    func change(_ old: String, to new: String) async -> Bool {
        await change { _ = try await $0.changeMemory(old: old, new: new) }
    }
    func forget(_ text: String) async { await change { try await $0.forgetMemory(text: text) } }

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
            "Choose the folder that holds your notes. What AI reads in it goes to the AI of that chat. With a local model it stays on this Mac."
        panel.prompt = "Use This Folder"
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
                    Button("Show…") { isOpen = true }
                } label: {
                    Text(memory.all.isEmpty ? "Nothing yet" : memory.all.count == 1 ? "1 memory" : "\(memory.all.count) memories")
                    Text("AI adds one when you ask it to").font(.caption).foregroundStyle(Theme.quiet)
                }
                if !shell.space.isPrivate, let center = shell.center { MemoryTidyRows(center: center, memory: memory) }
            } header: {
                Text("Memory")
            } footer: {
                Text(
                    ["AI sees your memories in every chat of this profile. They are in a file on this Mac.", tidying]
                        .compactMap { $0 }.joined(separator: " ")
                )
                .modifier(SettingsFooter())
            }
            .task { await memory.look() }
            .sheet(isPresented: $isOpen) { MemoryPage(memory: memory) { isOpen = false }.labeledContentStyle(.automatic) }
        }
        // A private window never gets them.
        if !shell.space.isPrivate { notes }
    }

    private var tidying: String? { shell.space.isPrivate ? nil : shell.center.map(MemoryTidyRows.footer) }

    private var notes: some View {
        Section {
            if let notes = memory.notes {
                LabeledContent {
                    Button("Disconnect") { Task { await memory.setNotes(nil) } }
                } label: {
                    Text((notes.path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Text((notes.path as NSString).abbreviatingWithTildeInPath).font(.caption).foregroundStyle(Theme.quiet)
                        .lineLimit(2).truncationMode(.middle)
                }
                Toggle(
                    isOn: Binding {
                        notes.maySave
                    } set: { isOn in
                        Task { await memory.setNotes(NotesFolder(path: notes.path, maySave: isOn)) }
                    }
                ) {
                    Text("Let AI save notes")
                    Text("It shows you each one before").font(.caption).foregroundStyle(Theme.quiet)
                }
            } else {
                LabeledContent {
                    Button("Choose…") { Task { await memory.chooseNotes() } }
                } label: {
                    Text("Folder with your notes")
                    Text("Markdown and text files").font(.caption).foregroundStyle(Theme.quiet)
                }
            }
            if let problem = memory.problem, !isOpen { Text(problem).font(.callout).foregroundStyle(Theme.warning) }
        } header: {
            Text("Notes")
        } footer: {
            Text(
                "AI finds and reads what fits your question. Notes it reads go to the AI of that chat, and with a local model they stay on this Mac. Nothing is ever deleted or moved."
            )
            .modifier(SettingsFooter())
        }
        .task { await memory.look() }
    }
}

/// Every memory, to change or forget.
struct MemoryPage: View {
    let memory: Memory
    let close: () -> Void
    @State private var new = ""
    @State private var edited: String?
    @State private var words = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Memory").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                PromptField("New memory", text: $new, prompt: "I am vegetarian", inset: 10)
                    .textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 10).frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.input).strokeBorder(Theme.hairline)
                    )
                    .onSubmit(add)
                Button("Add", action: add).disabled(new.trimmed.isEmpty)
            }
            .padding(.horizontal, 20).padding(.bottom, 8)
            if let problem = memory.problem {
                Text(problem).font(.system(size: 12)).foregroundStyle(Theme.warning).padding(.horizontal, 20).padding(.bottom, 6)
            }
            FadingScroll {
                LazyVStack(alignment: .leading, spacing: 0) { ForEach(memory.all.reversed(), id: \.self) { row($0) } }
                    .padding(.horizontal, 12).padding(.bottom, 10)
            }
            .overlay {
                if memory.all.isEmpty {
                    Text("Nothing yet. Say “remember that…” in a chat, or write it here.").font(.system(size: 13))
                        .foregroundStyle(Theme.quiet).multilineTextAlignment(.center).padding(40)
                }
            }
            HStack {
                Button("Show in Finder") { Task { await memory.showInFinder() } }
                if !memory.host.isPrivate {
                    Button(memory.isTidying ? "Tidying…" : "Tidy Now") { Task { await memory.tidy() } }
                        .disabled(memory.isTidying || memory.all.count < 2)
                }
                Spacer()
                Button("Done", action: close).buttonStyle(.main).keyboardShortcut(edited == nil ? .defaultAction : nil)
            }
            .padding(16)
        }
        .frame(width: 480, height: 520)
        .background(Theme.surface)
        .buttonStyle(.quiet)
        .task { await memory.look() }
    }

    @ViewBuilder private func row(_ text: String) -> some View {
        let isKept = memory.tidied.kept.contains(text)
        if edited == text {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField("Memory", text: $words, axis: .vertical).makesNewLines().textFieldStyle(.plain).font(.system(size: 13))
                    .lineLimit(1...6)
                    .focused($isEditing).onSubmit(save).onExitCommand { edited = nil }
                Button("Cancel") { edited = nil }
                Button("Save", action: save).disabled(words.trimmed.isEmpty)
            }
            .padding(8).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.field))
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(text).font(.system(size: 13)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if isKept {
                    Image(systemName: "pin").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.quiet)
                        .help("Stays as it is").accessibilityLabel("Stays as it is")
                }
                Spacer(minLength: 8)
                IconButton(symbol: "pencil", label: "Change", size: 24, iconSize: 11, reach: 0) {
                    (edited, words, isEditing) = (text, text, true)
                }
                IconButton(symbol: "trash", label: "Forget", size: 24, iconSize: 11, reach: 0) {
                    Task { await memory.forget(text) }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .contentShape(Rectangle())
            .contextMenu {
                Button(isKept ? "Let It Be Tidied" : "Keep as It Is") { Task { await memory.keepAsItIs(text, !isKept) } }
                Button("Forget") { Task { await memory.forget(text) } }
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
