import SelancarCore
import SwiftUI

/// Who can answer: each AI with its models and how much of its plan is used. Below, how long the chosen one thinks.
struct AIRows: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion

    static let width: CGFloat = 372
    private static let row: CGFloat = 32
    private static let heading: CGFloat = 34
    private static let choices: CGFloat = 40
    private static let maxList: CGFloat = 352

    static func size(_ picker: PickerModel) -> CGSize {
        let list = picker.models.reduce(PickerView.padding * 2) { $0 + row + ($1.isFirst ? heading : 0) }
        // A list that changes its height with every letter is hard to read.
        let height = picker.searchesModels ? maxList : min(maxList, list)
        return CGSize(
            width: width,
            height: height + (picker.searchesModels ? PickerView.search + 1 : 0) + CGFloat(picker.modelChoices) * choices)
    }

    var body: some View {
        let picker = shell.picker
        VStack(spacing: 0) {
            if picker.searchesModels {
                PickerSearch(shell: shell, prompt: "Search models").frame(height: PickerView.search)
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
            ScrollViewReader { scroll in
                FadingScroll {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(picker.models.enumerated()), id: \.element.id) { index, row in
                            VStack(spacing: 0) {
                                if row.isFirst, row.isFavorite {
                                    FavoritesHeading().frame(height: Self.heading)
                                } else if row.isFirst, let source = row.source {
                                    SourceHeading(source: source).frame(height: Self.heading)
                                }
                                line(row, index)
                            }
                        }
                    }
                    .padding(PickerView.padding)
                }
                .onAppear {
                    let chosen = picker.selection
                    for from in [chosen + 1, chosen - 1] { scroll.follow(chosen, from: from, id: id) }
                }
                .onChange(of: picker.selection) { old, new in
                    if picker.followsSelection { scroll.follow(new, from: old, id: id) }
                }
            }
            if picker.modelChoices > 0 { choices }
        }
    }

    private func id(_ index: Int) -> AIList.Row.ID? {
        shell.picker.models.indices.contains(index) ? shell.picker.models[index].id : nil
    }

    @ViewBuilder private func line(_ row: AIList.Row, _ index: Int) -> some View {
        switch row.kind {
        case .model(let model):
            let isChosen = shell.isChosen(row)
            let isFavorite = shell.isFavorite(row)
            PickerRow(shell: shell, index: index, height: Self.row) {
                if row.isFavorite, let source = row.source { ProviderIcon(provider: source.provider, size: 14).frame(width: 16) }
                Text(model.flatMap { model in row.source.map { $0.title(of: model) } } ?? row.source?.name ?? "")
                    .font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(1)
                    .padding(.leading, row.isFavorite ? 0 : 26)
                if row.isFavorite, let name = row.source?.name { note(name) }
                if let refusal = shell.refusal(model) {
                    note(refusal)
                } else if let model, !model.canAct {
                    note("Reads only")
                }
            } trailing: {
                HStack(spacing: 0) {
                    if isChosen { PickerCheck() }
                    Color.clear.frame(width: 24)
                }
            }
            .opacity(shell.refusal(model) == nil ? 1 : 0.55)
            .accessibilityLabel(
                [row.source?.name, model?.name, isFavorite ? "favorite" : nil, shell.refusal(model)].compactMap { $0 }
                    .joined(separator: ", ")
            )
            .accessibilityAddTraits(isChosen ? .isSelected : [])
            .accessibilityAction(named: isFavorite ? "Remove from Favorites" : "Add to Favorites") { shell.toggleFavorite(row) }
            // Beside the row and not in it: a button inside a button gets no clicks.
            .overlay(alignment: .trailing) {
                Button {
                    withAnimation(motion.fade) { shell.toggleFavorite(row) }
                } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star").font(.system(size: 11, weight: .medium))
                        .foregroundStyle(isFavorite ? Theme.accent : Theme.quiet)
                        .frame(width: 28, height: Self.row).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.9))
                .opacity(isFavorite || shell.picker.selection == index ? 1 : 0)
                .padding(.trailing, 4)
                .help(isFavorite ? "Remove from Favorites" : "Add to Favorites")
                .accessibilityHidden(true)
            }
        case .sameAsChats(let name):
            PickerRow(shell: shell, index: index, height: Self.row) {
                Text("Same as chats").font(.system(size: 13)).foregroundStyle(Theme.ink)
                note(name)
            } trailing: {
                if shell.isChosen(row) { PickerCheck() }
            }
            .accessibilityAddTraits(shell.isChosen(row) ? .isSelected : [])
        case .more:
            PickerRow(shell: shell, index: index, height: Self.row) {
                Text("More models").font(.system(size: 13)).foregroundStyle(Theme.quiet).padding(.leading, 26)
            } trailing: {
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.quiet)
            }
            .accessibilityLabel("More models of \(row.source?.name ?? "")")
        case .problem(let text):
            PickerRow(shell: shell, index: index, height: Self.row) {
                Text(text).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.tail)
                    .padding(.leading, 26)
            } trailing: {
            }
            .help(text)
        case .looking:
            Text("Looking…").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 36).frame(height: Self.row)
        case .addModel:
            PickerRow(shell: shell, index: index, height: Self.row) {
                Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.quiet).frame(width: 16)
                Text("Add a model…").font(.system(size: 13)).foregroundStyle(Theme.ink)
            } trailing: {
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(Theme.quiet).fixedSize()
    }

    /// Only for a model that has them.
    @ViewBuilder private var choices: some View {
        Rectangle().fill(Theme.hairline).frame(height: 1)
        if let model = shell.pickedModel {
            if !model.efforts.isEmpty {
                HStack(spacing: 10) {
                    Text("Effort").font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize()
                    Spacer(minLength: 0)
                    SmallChoice(
                        values: model.efforts.map(Optional.some), chosen: shell.pickedAI?.effort ?? model.defaultEffort,
                        title: { $0.map(AIModels.effortTitle) ?? "" }
                    ) { effort in
                        // The usual one, or the chosen one once more, leaves it to the AI again.
                        let isUsual = effort == model.defaultEffort || effort == shell.pickedAI?.effort
                        withAnimation(motion.fade) { shell.setEffort(isUsual ? nil : effort) }
                    }
                }
                .padding(.horizontal, 16).frame(height: Self.choices - 1)
                .accessibilityElement(children: .contain).accessibilityLabel("Effort, how long AI thinks")
            }
            if model.fast {
                HStack {
                    Text("Fast mode").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                    Spacer(minLength: 0)
                    SmallChoice(values: [false, true], chosen: shell.pickedAI?.fast ?? false, title: { $0 ? "On" : "Off" }) {
                        isFast in
                        withAnimation(motion.fade) { shell.setFast(isFast) }
                    }
                }
                .padding(.horizontal, 16).frame(height: Self.choices - 1)
                .accessibilityElement(children: .contain).accessibilityLabel("Fast mode")
            }
        }
    }
}

private struct FavoritesHeading: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Theme.quiet).frame(width: 16)
            Text("Favorites").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct SourceHeading: View {
    let source: AISource

    var body: some View {
        HStack(spacing: 10) {
            ProviderIcon(provider: source.provider, size: 14).frame(width: 16)
            Text(source.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
            Spacer(minLength: 8)
            if source.isReady, let usage = AIList.usage(of: source) {
                Text(usage).font(.system(size: 11)).foregroundStyle(source.isUsedUp ? Theme.warning : Theme.quiet)
                    .monospacedDigit().lineLimit(1)
            }
        }
        .padding(.horizontal, 10).padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A few words side by side, one of them chosen.
struct SmallChoice<Value: Hashable>: View {
    let values: [Value]
    let chosen: Value
    let title: (Value) -> String
    let choose: (Value) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(values, id: \.self) { value in
                Button {
                    choose(value)
                } label: {
                    Text(title(value)).font(.system(size: 12, weight: value == chosen ? .medium : .regular))
                        .foregroundStyle(value == chosen ? Theme.ink : Theme.quiet)
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, 6).frame(height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(value == chosen ? Theme.field : .clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.97))
                .accessibilityAddTraits(value == chosen ? .isSelected : [])
            }
        }
    }
}

/// What AI may do without asking. Full access asks for its sites first.
struct PermissionRows: View {
    let shell: ShellModel

    static let row: CGFloat = 54

    static func size(_ picker: PickerModel) -> CGSize {
        guard let draft = picker.fullAccess else {
            return CGSize(width: 380, height: CGFloat(Permission.allCases.count) * row + PickerView.padding * 2)
        }
        return CGSize(width: 380, height: 140 + CGFloat(min(5, draft.sites.count)) * 30)
    }

    var body: some View {
        if shell.picker.fullAccess != nil {
            FullAccessForm(shell: shell).transition(.opacity)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(Permission.allCases.enumerated()), id: \.element) { index, permission in
                    let isChosen = shell.permission == permission
                    PickerRow(shell: shell, index: index, height: Self.row) {
                        Image(systemName: permission.symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.quiet)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(permission.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                            Text(permission.summary).font(.system(size: 11)).foregroundStyle(Theme.quiet)
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                        }
                    } trailing: {
                        if isChosen { PickerCheck() }
                    }
                    .accessibilityLabel("\(permission.title). \(permission.summary)")
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .padding(PickerView.padding)
        }
    }
}

/// Which sites, before anything is allowed there.
private struct FullAccessForm: View {
    let shell: ShellModel
    @FocusState private var isTyping: Bool

    var body: some View {
        if let draft = shell.picker.fullAccess {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Full access for this task").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(
                        "AI may send, delete, upload and download there without asking. It still asks before it pays, signs in or deletes an account. It ends with the task, or after an hour."
                    )
                    .font(.system(size: 11)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                }
                FadingScroll {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(draft.sites, id: \.self) { site in
                            Toggle(site, isOn: isChosen(site)).toggleStyle(.checkbox).font(.system(size: 13)).tint(Theme.accent)
                                .frame(height: 30)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: CGFloat(min(5, draft.sites.count)) * 30)
                HStack(spacing: 8) {
                    PromptField("Add a site", text: typed, prompt: "Add a site, such as example.com")
                        .accessibilityLabel("Add a site")
                        .textFieldStyle(.plain).font(.system(size: 13)).focused($isTyping).onSubmit(submit)
                        .padding(.horizontal, 10).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.field))
                    Button("Allow") { shell.confirmFullAccess() }
                        .buttonStyle(GoButton()).disabled(draft.chosen.isEmpty)
                }
            }
            .padding(14)
            .onExitCommand { shell.closePicker() }
            .onAppear { isTyping = true }
        }
    }

    private var typed: Binding<String> {
        Binding(get: { shell.picker.fullAccess?.typed ?? "" }, set: { shell.picker.fullAccess?.typed = $0 })
    }

    private func isChosen(_ site: String) -> Binding<Bool> {
        Binding(
            get: { shell.picker.fullAccess?.chosen.contains(site) == true },
            set: { isOn in
                if isOn { shell.picker.fullAccess?.chosen.insert(site) } else { shell.picker.fullAccess?.chosen.remove(site) }
            })
    }

    /// Return adds the site, and Return once more allows it.
    private func submit() { if shell.picker.fullAccess?.typed.isEmpty == true { shell.confirmFullAccess() } else { add() } }

    private func add() {
        guard let text = shell.picker.fullAccess?.typed, case .address(let url)? = AddressInput(text),
            let site = FullAccessDraft.site(url)
        else { return }
        if shell.picker.fullAccess?.sites.contains(site) == false { shell.picker.fullAccess?.sites.append(site) }
        shell.picker.fullAccess?.chosen.insert(site)
        shell.picker.fullAccess?.typed = ""
    }
}

/// The one button that goes ahead.
struct GoButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(isEnabled ? Theme.onAccent : Theme.quiet)
            .padding(.horizontal, 12).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isEnabled ? Theme.accent : Theme.field))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}
