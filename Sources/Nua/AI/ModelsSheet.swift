import NuaAI
import NuaCore
import SwiftUI

/// Every model of one AI: which are listed, in which order and under which name, and those that were added by their ID.
struct ModelsSheet: View {
    let center: AICenter
    let id: AISource.ID
    let close: () -> Void

    @State private var query = ""
    @State private var chosen: String?
    /// The one whose name is typed now.
    @State private var renamed: String?
    @State private var name = ""
    @State private var undo: (text: String, before: AICore.ModelsBefore)?
    @FocusState private var isNaming: Bool

    static let searchable = 12
    private var core: AICore { center.shared }
    private var source: AISource? { center.sources.first { $0.id == id } }

    /// Those that fit the search. In a part of the list nothing can be moved.
    static func found(_ query: String, in source: AISource) -> [AISource.Model] {
        let words = query.lowercased().split(separator: " ")
        return source.models.filter { model in
            let text = "\(model.ownName ?? "") \(model.name) \(model.id)".lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let source {
                head(source)
                list(source)
                AddByID(center: center, source: source) { undo = ($0, $1) }
                    // Another AI has another one to try.
                    .id(source.id)
                foot(source)
            }
        }
        .frame(width: 540, height: 600)
        .background(Theme.surface)
        .buttonStyle(.quiet).tint(Theme.accent)
        // It was removed meanwhile.
        .onChange(of: source == nil) { _, isGone in if isGone { close() } }
        .onExitCommand { if renamed != nil { renamed = nil } else { close() } }
    }

    private func head(_ source: AISource) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProviderIcon(provider: source.provider, size: 16)
                Text(say("Models of \(source.name)")).words(15, .semibold).foregroundStyle(Theme.ink).lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                WordLink(title: say("Show All")) { change(source) { core.changeModels(of: source) { $0.showAll() } } }
                    .disabled(!source.models.contains(where: \.isHidden))
                WordLink(title: say("Hide All")) {
                    change(source, say("The models are hidden")) {
                        core.hideAll(of: source)
                    }
                }
            }
            if source.models.count > Self.searchable { SearchField(text: $query, prompt: say("Search models")) }
            if !source.isReady, let problem = source.problem {
                Text(problem).words(12).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 8)
    }

    @ViewBuilder private func list(_ source: AISource) -> some View {
        let models = Self.found(query, in: source)
        if source.models.isEmpty {
            EmptyState(symbol: "sparkles", text: say("It has not said yet which models it has."))
        } else if models.isEmpty {
            EmptyState(symbol: "magnifyingglass", text: say("No model matches “\(query)”."))
        } else {
            List(selection: $chosen) {
                ForEach(models) { model in
                    row(model, source).tag(model.id).listRowSeparator(.hidden)
                }
                .onMove(perform: query.isEmpty ? { move($0, to: $1, source) } : nil)
            }
            .calmList()
            // The same as the pointer does: Option with an arrow moves it, and Space is its switch.
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                guard press.modifiers.contains(.option), let model = models.first(where: { $0.id == chosen }), query.isEmpty
                else { return .ignored }
                move(model, by: press.key == .upArrow ? -1 : 1, source)
                return .handled
            }
            .onKeyPress(.space) {
                guard renamed == nil, let model = models.first(where: { $0.id == chosen }) else { return .ignored }
                set(model, isListed: model.isHidden, source)
                return .handled
            }
        }
    }

    private func row(_ model: AISource.Model, _ source: AISource) -> some View {
        let isNeeded = core.isForNewChats(model, of: source)
        return HStack(spacing: 10) {
            Sign("line.3.horizontal").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.symbol)
                .opacity(query.isEmpty ? 1 : 0).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if renamed == model.id {
                    PromptField(say("Own name"), text: $name, prompt: source.realTitle(of: model))
                        .quietField().focused($isNaming).onSubmit { rename(model, source) }.onAppear { isNaming = true }
                } else {
                    Text(source.title(of: model)).words(13).foregroundStyle(model.isHidden ? Theme.quiet : Theme.ink).lineLimit(1)
                }
                Text(line(model, source, isNeeded)).words(11).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if renamed == model.id {
                Button(say("Done")) { rename(model, source) }
            } else {
                Menu {
                    choices(model, source, isNeeded)
                } label: {
                    Label(say("More for \(source.title(of: model))"), sign: "ellipsis").labelStyle(.iconOnly)
                        .words(12, .semibold).foregroundStyle(Theme.symbol)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                SwitchButton(title: say("List \(source.title(of: model))"), isOn: !model.isHidden) { isOn in
                    set(model, isListed: isOn, source)
                }
                .disabled(isNeeded && !model.isHidden).opacity(isNeeded && !model.isHidden ? 0.45 : 1)
                .help(isNeeded ? say("New chats begin with it. Choose another model for them first.") : "")
            }
        }
        // The list goes four points further out than what is above and below it.
        .padding(.horizontal, 4).frame(minHeight: 40)
        .contextMenu { choices(model, source, isNeeded) }
        .accessibilityElement(children: .contain)
        .accessibilityActions {
            if query.isEmpty {
                Button(say("Move Up")) { move(model, by: -1, source) }
                Button(say("Move Down")) { move(model, by: 1, source) }
            }
        }
    }

    /// Its real name when it has another one, its ID, and what else is special about it.
    private func line(_ model: AISource.Model, _ source: AISource, _ isNeeded: Bool) -> String {
        let real = source.realTitle(of: model)
        return [
            model.ownName == nil ? nil : real,
            model.id == real ? nil : model.id,
            isNeeded ? say("New chats begin with it") : nil,
            model.isAdded ? say("Added by you") : nil,
            model.isOlder ? say("Under More models") : nil,
        ].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private func choices(_ model: AISource.Model, _ source: AISource, _ isNeeded: Bool) -> some View {
        Button(say("Rename…")) { (name, renamed) = (model.ownName ?? "", model.id) }
        if model.ownName != nil {
            Button(say("Use Its Real Name")) { change(source) { core.changeModels(of: source) { $0.setName("", of: model.id) } } }
        }
        if query.isEmpty {
            Divider()
            Button(say("Move Up")) { move(model, by: -1, source) }
            Button(say("Move Down")) { move(model, by: 1, source) }
        }
        if model.isAdded {
            Divider()
            Button(say("Remove")) {
                change(source, say("\(source.title(of: model)) is removed")) { core.removeAdded(model, of: source) }
            }
            .disabled(isNeeded)
        }
    }

    private func foot(_ source: AISource) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let undo {
                HStack(spacing: 8) {
                    Text(undo.text).words(12).foregroundStyle(Theme.quiet).lineLimit(1)
                    WordLink(title: say("Undo")) {
                        core.bringBack(undo.before)
                        self.undo = nil
                    }
                    .keyboardShortcut("z", modifiers: .command)
                }
            } else {
                Text(
                    core.modelLists[id]?.hidesNew == true
                        ? say("New models of this AI stay hidden, because you hid them all.")
                        : say("New models appear by themselves. A hidden one goes on where it is used, and search finds it.")
                )
                .words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(say("Reset to Default")) {
                    change(source, say("The list is as its AI says it")) { core.resetModels(of: source) }
                }
                .disabled(core.modelLists[id] == nil)
                Spacer()
                Button(say("Done"), action: close).buttonStyle(.main).keyboardShortcut(.defaultAction)
                    .disabled(renamed != nil)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }

    // MARK: Doing it

    /// - Parameter text: Nil for what nobody has to undo with a button.
    private func change(_ source: AISource, _ text: String? = nil, _ body: () -> Void) {
        let before = core.modelsNow
        body()
        undo = text.map { ($0, before) }
    }

    private func set(_ model: AISource.Model, isListed: Bool, _ source: AISource) {
        guard isListed || !core.isForNewChats(model, of: source) else { return }
        change(source, isListed ? nil : say("\(source.title(of: model)) is hidden")) {
            core.setHidden(!isListed, model, of: source)
        }
    }

    private func move(_ model: AISource.Model, by steps: Int, _ source: AISource) {
        change(source) { core.moveModel(model, by: steps, of: source) }
    }

    private func move(_ from: IndexSet, to: Int, _ source: AISource) {
        guard let index = from.first, source.models.indices.contains(index) else { return }
        move(source.models[index], by: to > index ? to - index - 1 : to - index, source)
    }

    private func rename(_ model: AISource.Model, _ source: AISource) {
        change(source) { core.changeModels(of: source) { $0.setName(name, of: model.id) } }
        renamed = nil
    }
}

/// A model the AI takes and does not name. It is tried before it is added.
private struct AddByID: View {
    let center: AICenter
    let source: AISource
    let added: (String, AICore.ModelsBefore) -> Void
    @State private var id = ""
    @State private var work: Task<Void, Never>?
    @State private var problem: String?

    private var isThere: Bool { source.models.contains { $0.id == id.trimmed } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                PromptField(say("ID of another model"), text: $id, prompt: say("Add a model by its exact ID"))
                    .quietField().onSubmit(test).disabled(work != nil)
                if work != nil {
                    ProgressView().controlSize(.small).accessibilityLabel(say("Trying it…"))
                    Button(say("Stop")) { work?.cancel() }
                } else {
                    Button(say("Test and Add"), action: test).disabled(id.trimmed.isEmpty || isThere || !source.isReady)
                }
            }
            if let line = isThere ? say("It is in the list already.") : problem {
                Text(line).words(12).foregroundStyle(isThere ? Theme.quiet : Theme.warning)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            } else if !id.trimmed.isEmpty {
                Text(say("Test asks it to say hello, which uses a little of your plan or key.")).words(12)
                    .foregroundStyle(Theme.quiet)
            }
        }
        .padding(.horizontal, 20).padding(.top, 10)
        .onChange(of: id) { problem = nil }
        .onDisappear { work?.cancel() }
    }

    private func test() {
        let id = id.trimmed
        guard !id.isEmpty, !isThere, source.isReady, work == nil else { return }
        problem = nil
        work = Task {
            defer { work = nil }
            do {
                let model = try await center.tryModel(id, of: source)
                try Task.checkCancellation()
                let before = center.shared.modelsNow
                center.shared.changeModels(of: source) { $0.add(model) }
                added(say("\(AIModels.readable(id)) answers and is in the list"), before)
                self.id = ""
            } catch {
                problem = error is CancellationError ? say("It did not answer in time.") : AICenter.words(error)
                if Task.isCancelled { problem = nil }
            }
        }
    }
}
