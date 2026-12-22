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
    fileprivate(set) var rows: [TabPicker.Row] = []
    fileprivate(set) var models: [AIList.Row] = []
    fileprivate(set) var additions: [Addition] = []
    fileprivate(set) var connectors: [ConnectorChoice] = []
    /// The sites for Full access, while the person confirms them.
    var fullAccess: FullAccessDraft?
    var query = "" { didSet { if query != oldValue { search() } } }
    var selection = 0
    /// The keyboard moved the selection, so the list has to follow it. The pointer is already there.
    private(set) var followsSelection = false
    /// What the mouse just closed. The same click must not open it again.
    @ObservationIgnored var justClosed: Kind?
    /// An "@" the person closed the list of. It stays closed for that one.
    @ObservationIgnored fileprivate var refused: Int?
    @ObservationIgnored fileprivate var search: () -> Void = {}

    var isOpen: Bool { kind != nil }
    var count: Int {
        switch kind {
        case .providers: models.count
        case .permission: fullAccess == nil ? Permission.allCases.count : 0
        case .add: additions.count
        // The last row adds one.
        case .connectors: connectors.count + 1
        case .tabs, .mention, nil: rows.count
        }
    }
    /// Rows below the models: how long the chosen one thinks, and its fast mode.
    fileprivate(set) var modelChoices = 0
    /// The next AI that is chosen gets the last question once more.
    @ObservationIgnored var triesAgain = false
    /// Many models are easier to find by name.
    fileprivate(set) var searchesModels = false

    func close() {
        guard kind != nil else { return }
        kind = nil
        rows = []
        models = []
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
    var hasPages: Bool { store.tabs.tabs.contains { $0.url != nil } }

    /// The tabs that go with the next question. One that was closed meanwhile is left out.
    var sharedTabs: [BrowserTab] { tab?.input.sharedTabs.compactMap { store.tabs[$0] } ?? [] }

    func isShared(_ id: TabID) -> Bool { tab?.input.sharedTabs.contains(id) == true }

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

    private func openPicker(_ kind: PickerModel.Kind, from origin: ActionOrigin) {
        picker.search = { [weak self] in kind == .providers ? self?.listModels() : self?.searchTabs() }
        picker.fullAccess = nil
        switch kind {
        case .tabs, .mention: searchTabs()
        case .providers:
            picker.searchesModels = needsModelSearch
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

    private func searchTabs() {
        picker.rows = TabPicker.rows(
            tabs: store.tabs.tabs, active: store.tabs.activeID, recent: store.recentIDs, query: picker.query)
        picker.point(at: 0)
    }

    func listModels(keepsPlace: Bool = false) {
        picker.models = AIList.rows(
            center?.sources ?? [], isLooking: center?.looking ?? [], favorites: center?.favorites ?? [], query: picker.query)
        // They may arrive while the list is open.
        if picker.kind == .providers, !picker.searchesModels, needsModelSearch {
            withAnimation(motion.fade) { picker.searchesModels = true }
        }
        countModelChoices()
        if !keepsPlace { picker.point(at: 0) }
    }

    func countModelChoices() {
        let model = currentModel
        picker.modelChoices = (model?.efforts.isEmpty == false ? 1 : 0) + (model?.fast == true ? 1 : 0)
    }

    func closePicker(returnsKeyboard: Bool = true) {
        let kind = picker.kind, hadForm = picker.fullAccess != nil
        withAnimation(motion.fade) { picker.close() }
        if returnsKeyboard, kind == .tabs || kind == .providers || hadForm { stage?.focusInput(selectingAll: false) }
    }

    /// Follows an "@" while it is typed.
    func mention(_ mention: Mention?) {
        guard let mention, ai.isOn(.chat), hasPages, mention.range.lowerBound != picker.refused else {
            if mention == nil { picker.refused = nil }
            if picker.kind == .mention { picker.close() }
            return
        }
        if picker.kind != .mention { openPicker(.mention, from: .keyboard) }
        picker.query = mention.query
        // "@" is also just a character. Without a match it is one.
        if picker.rows.isEmpty { picker.close() }
    }

    /// Escape.
    func refuseMention(_ mention: Mention?) {
        picker.refused = mention?.range.lowerBound
        closePicker()
    }

    // MARK: Choosing

    /// The list stays open, so several can be added.
    func toggleShared(_ id: TabID) {
        guard let input = tab?.input else { return }
        withAnimation(motion.morph(.entry)) {
            if let index = input.sharedTabs.firstIndex(of: id) {
                input.sharedTabs.remove(at: index)
            } else {
                input.sharedTabs.append(id)
            }
        }
    }

    func removeShared() { withAnimation(motion.morph(.entry)) { tab?.input.sharedTabs = [] } }

    /// Return, or a click on a row.
    func pick(_ index: Int) {
        switch picker.kind {
        case .tabs where picker.rows.indices.contains(index): toggleShared(picker.rows[index].id)
        case .mention where picker.rows.indices.contains(index):
            let id = picker.rows[index].id
            if !isShared(id) { toggleShared(id) }
            picker.close()
            stage?.removeMention()
        case .providers where picker.models.indices.contains(index): pick(picker.models[index])
        case .permission: pick(Permission.allCases[index])
        case .add where picker.additions.indices.contains(index): add(picker.additions[index])
        case .connectors where picker.connectors.indices.contains(index): toggle(picker.connectors[index])
        case .connectors:
            closePicker(returnsKeyboard: false)
            openSettings(.ai)
        default: break
        }
    }
}
