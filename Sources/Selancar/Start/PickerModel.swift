import SelancarCore
import SwiftUI

/// The small list beside the input: tabs for the question, or who answers it.
@Observable
final class PickerModel {
    enum Kind: Equatable {
        /// With a search field that has the keyboard.
        case tabs
        /// "@" in the input. The keyboard stays there, and what follows it is the search.
        case mention
        /// Every skill that is on. With "/" in the input the keyboard stays there, from the + it has a search field.
        case skills
        /// Who answers.
        case providers
        /// What AI may do.
        case permission
        /// Files, a picture of the page, or tabs.
        case add
        /// Which connectors this chat may use.
        case connectors

        var isAboutTabs: Bool { self == .tabs || self == .mention }
    }

    fileprivate(set) var kind: Kind?
    /// Set while the list of models is open from Settings.
    var setting: Setting?
    fileprivate(set) var rows: [TabPicker.Row] = []
    fileprivate(set) var models: [AIList.Row] = []
    fileprivate(set) var additions: [Addition] = []
    fileprivate(set) var skills: [SkillItem.Row] = []
    /// The list of skills was opened without a "/".
    fileprivate(set) var searchesSkills = false
    /// What was looked for in the skills. Without a match, the list says so.
    fileprivate(set) var lookedFor = ""
    /// Not while it closes: it still fades then, and its rows are gone already.
    var hasNoTab: Bool { kind != nil && rows.isEmpty }
    var hasNoSkill: Bool { kind == .skills && skills.isEmpty && !lookedFor.isEmpty }
    fileprivate(set) var connectors: [ConnectorChoice] = []
    /// The sites for Full access, while the person confirms them.
    var fullAccess: FullAccessDraft?
    var query = "" { didSet { if query != oldValue { look() } } }
    /// Finds the tabs and models for what is typed.
    @ObservationIgnored let search = LiveSearch<Question, Rows>(Rows())
    struct Question: Equatable {
        var kind: Kind
        var query: String
    }
    nonisolated struct Rows: Equatable, Sendable {
        var tabs: [TabPicker.Row] = []
        var models: [AIList.Row] = []
        var skills: [SkillItem.Row] = []
    }
    var selection = 0
    /// The keyboard moved the selection, so the list has to follow it. The pointer is already there.
    private(set) var followsSelection = false
    /// What the mouse just closed. The same click must not open it again.
    @ObservationIgnored var justClosed: Kind?
    /// An "@" the person closed the list of. It stays closed for that one.
    @ObservationIgnored fileprivate var refused: Int?
    @ObservationIgnored fileprivate var look: () -> Void = {}

    var isOpen: Bool { kind != nil }
    var count: Int {
        switch kind {
        case .providers: models.count
        case .permission: fullAccess == nil ? Permission.allCases.count : 0
        case .add: additions.count
        // The last row adds one.
        case .connectors: connectors.count + 1
        // The last row leads to all of them and the Gallery.
        case .skills: skills.count + 1
        case .tabs, .mention, nil: rows.count
        }
    }
    /// Rows below the models: how long the chosen one thinks, and its fast mode.
    fileprivate(set) var modelChoices = 0
    /// The next AI that is chosen gets the last question once more.
    @ObservationIgnored var triesAgain = false
    /// The AIs whose older models are shown, while the list is open.
    @ObservationIgnored var showsOlder: Set<String> = []
    /// Many models are easier to find by name.
    fileprivate(set) var searchesModels = false

    func close() {
        guard kind != nil else { return }
        kind = nil
        searchesSkills = false
        lookedFor = ""
        setting = nil
        search.stop()
        rows = []
        models = []
        skills = []
        fullAccess = nil
        triesAgain = false
        query = ""
        selection = 0
    }

    func move(by offset: Int) {
        guard count > 0 else { return }
        followsSelection = true
        selection = (selection + offset + count) % count
    }

    func point(at index: Int) {
        followsSelection = false
        if selection != index { selection = index }
    }
}

extension ShellModel {
    /// Tabs that have a page. Without one there is nothing to add.
    var hasPages: Bool { tabsForAI.contains { $0.url != nil } }
    var tabsForAI: [BrowserTab] { store.tabs.tabs.filter { BrowserHands.isForAI($0.url) } }

    /// The tabs that go with the next question. One that was closed meanwhile is left out.
    var sharedTabs: [BrowserTab] { self.input?.sharedTabs.compactMap { store.tabs[$0] } ?? [] }

    func isShared(_ id: TabID) -> Bool { self.input?.sharedTabs.contains(id) == true }

    // MARK: Opening

    func togglePicker(_ kind: PickerModel.Kind) {
        if picker.justClosed == kind { return picker.justClosed = nil }
        if picker.kind == kind { return closePicker() }
        openPicker(kind, from: .pointer)
        // Arrow keys and Escape arrive at the input. The search field takes the keyboard itself.
        if kind == .permission || kind == .add || kind == .connectors || kind == .providers && !picker.searchesModels {
            stage?.focusInput(selectingAll: false)
        }
    }

    func openPicker(_ kind: PickerModel.Kind, from origin: ActionOrigin) {
        picker.look = { [weak self] in self?.findRows() }
        picker.search.didFind = { [weak self] rows in self?.show(rows) }
        picker.fullAccess = nil
        switch kind {
        // Nothing is typed yet, or the rows were found already.
        case .tabs:
            picker.rows = TabPicker.rows(tabs: tabsForAI, active: store.tabs.activeID, recent: store.recentIDs, query: "")
        case .mention: break
        case .skills:
            // Without a "/" there was nothing that could have been found already.
            if picker.search.asked?.kind != .skills {
                picker.searchesSkills = true
                picker.skills = SkillItem.rows(usableSkills, on: pageInView, recent: recentSkills)
            }
        case .providers:
            // From Settings no input has the keyboard, so the search field takes it.
            picker.searchesModels = needsModelSearch || picker.setting != nil
            // The chosen one is never behind it.
            let isOlder = pickedModel?.isOlder == true
            picker.showsOlder = isOlder ? Set(pickedAI.flatMap { center?.source(of: $0)?.id }.map { [$0] } ?? []) : []
            listModels()
            // The list is there at once, from the last time. What changed since follows.
            Task {
                await center?.look()
                guard picker.kind == .providers else { return }
                listModels(keepsPlace: true)
            }
        case .permission: break
        case .add: picker.additions = Addition.allCases.filter(canAdd)
        case .connectors: picker.connectors = connectorChoices
        }
        picker.kind = kind
        picker.point(at: kind == .permission ? Permission.allCases.firstIndex(of: permission) ?? 0 : 0)
        if kind == .providers, let index = picker.models.firstIndex(where: { isChosen($0) }) { picker.point(at: index) }
        if origin != .keyboard { stage?.showPicker() }
    }

    private var needsModelSearch: Bool { AIList.count(center?.sources ?? []) > 12 }

    private func findRows() {
        switch picker.kind {
        case .tabs, .mention: findTabs(picker.kind!, picker.query)
        case .skills: findSkills(picker.query)
        case .providers:
            picker.search.ask(.init(kind: .providers, query: picker.query)) {
                [center, older = picker.showsOlder, query = picker.query, same = sameAsChats] in
                let (sources, looking) = (center?.sources ?? [], center?.looking ?? []), favorites = center?.favorites ?? []
                return {
                    let rows = AIList.rows(sources, isLooking: looking, favorites: favorites, older: older, query: query)
                    return .init(models: (same.map { [$0] } ?? []) + rows)
                }
            }
        default: break
        }
    }

    private func findTabs(_ kind: PickerModel.Kind, _ query: String) {
        let all = tabsForAI
        picker.search.ask(.init(kind: kind, query: query)) { [store] in
            let (tabs, active, recent) = (all, store.tabs.activeID, store.recentIDs)
            return { .init(tabs: TabPicker.rows(tabs: tabs, active: active, recent: recent, query: query)) }
        }
    }

    private func findSkills(_ query: String) {
        picker.search.ask(.init(kind: .skills, query: query)) { [self] in
            let (all, page, recent) = (usableSkills, pageInView, recentSkills)
            return { .init(skills: SkillItem.rows(all, on: page, recent: recent, query: query)) }
        }
    }

    private func show(_ found: PickerModel.Rows) {
        guard let question = picker.search.asked else { return }
        switch question.kind {
        case .mention:
            // "@" is also just a character. Without a match it is one.
            if found.tabs.isEmpty { return picker.kind == .mention ? picker.close() : () }
            picker.rows = found.tabs
            if picker.kind != .mention { openPicker(.mention, from: .keyboard) }
        case .skills:
            // So is "/", but a list that goes without a word looks broken. It says that nothing matches, and Return still
            // sends what was typed.
            picker.skills = found.skills
            picker.lookedFor = question.query
            if picker.kind != .skills { openPicker(.skills, from: .keyboard) }
            if picker.hasNoSkill { return picker.point(at: -1) }
        case .tabs: picker.rows = found.tabs
        default: picker.models = found.models
        }
        picker.point(at: 0)
    }

    private var recentSkills: [String] { skills?.recent[profile.id] ?? [] }

    func listModels(keepsPlace: Bool = false) {
        picker.models =
            (sameAsChats.map { [$0] } ?? [])
            + AIList.rows(
                center?.sources ?? [], isLooking: center?.looking ?? [], favorites: center?.favorites ?? [],
                older: picker.showsOlder, query: picker.query)
        // They may arrive while the list is open.
        if picker.kind == .providers, !picker.searchesModels, needsModelSearch {
            withAnimation(motion.fade) { picker.searchesModels = true }
        }
        countModelChoices()
        if !keepsPlace { picker.point(at: 0) }
    }

    func countModelChoices() {
        let model = pickedModel
        picker.modelChoices = (model?.efforts.isEmpty == false ? 1 : 0) + (model?.fast == true ? 1 : 0)
    }

    func closePicker(returnsKeyboard: Bool = true) {
        let kind = picker.kind, hadSearch = picker.searchesSkills, hadForm = picker.fullAccess != nil,
            isInSettings = picker.setting != nil
        withAnimation(motion.fade) { picker.close() }
        if returnsKeyboard, !isInSettings, kind == .tabs || kind == .providers || hadSearch || hadForm {
            stage?.focusInput(selectingAll: false)
        }
    }

    /// Follows an "@" or a "/" while it is typed.
    func mention(_ mention: Mention?) {
        let canList = mention?.kind == .skill ? skills != nil && chats?.core != nil : hasPages
        guard let mention, ai.isOn(.chat), canList, mention.range.lowerBound != picker.refused else {
            if mention == nil { picker.refused = nil }
            if picker.kind == .mention || picker.kind == .skills && !picker.searchesSkills { picker.close() }
            if picker.kind == nil { picker.search.stop() }
            return
        }
        picker.search.didFind = { [weak self] rows in self?.show(rows) }
        if mention.kind == .skill { findSkills(mention.query) } else { findTabs(.mention, mention.query) }
    }

    /// Escape.
    func refuseMention(_ mention: Mention?) {
        picker.refused = mention?.range.lowerBound
        closePicker()
    }

    // MARK: Choosing

    /// The list stays open, so several can be added.
    func toggleShared(_ id: TabID) {
        guard let input else { return }
        withAnimation(motion.morph(.entry)) {
            if let index = input.sharedTabs.firstIndex(of: id) {
                input.sharedTabs.remove(at: index)
            } else {
                input.sharedTabs.append(id)
            }
        }
    }

    func removeShared() { withAnimation(motion.morph(.entry)) { self.input?.sharedTabs = [] } }

    /// Return, or a click on a row.
    /// - Parameter addsWords: Tab puts a skill into the input that would start at once.
    func pick(_ index: Int, addsWords: Bool = false) {
        switch picker.kind {
        case .tabs where picker.rows.indices.contains(index): toggleShared(picker.rows[index].id)
        case .mention where picker.rows.indices.contains(index):
            let id = picker.rows[index].id
            if !isShared(id) { toggleShared(id) }
            picker.close()
            stage?.removeMention()
        case .skills:
            guard index >= 0 else { return }
            let skill = picker.skills.indices.contains(index) ? picker.skills[index].skill : nil
            let (hadSearch, foundNothing) = (picker.searchesSkills, picker.hasNoSkill)
            picker.close()
            if hadSearch { stage?.focusInput(selectingAll: false) } else { stage?.removeMention() }
            guard let skill else { return openGallery(.part(foundNothing ? .discover : .added)) }
            // With words, files or tabs beside it there is more to say.
            if skill.startsAtOnce, !addsWords, let input, input.isBlank { return ask("", following: skill) }
            withAnimation(motion.morph(.entry)) { self.input?.follow(skill) }
            Task { await lookUpVisits(of: skill) }
        case .providers where picker.models.indices.contains(index): pick(picker.models[index])
        case .permission: pick(Permission.allCases[index])
        case .add where picker.additions.indices.contains(index): add(picker.additions[index])
        case .connectors where picker.connectors.indices.contains(index): toggle(picker.connectors[index])
        case .connectors:
            closePicker(returnsKeyboard: false)
            openGallery(.part(.connectors))
        default: break
        }
    }
}
