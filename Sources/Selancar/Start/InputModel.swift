import SelancarCore
import SwiftUI

/// What is typed in one tab, and where Enter would take it.
@Observable
final class InputModel {
    @ObservationIgnored private(set) var typed = TypedText()
    var text = "" {
        didSet {
            guard text != oldValue else { return }
            typed.change(from: oldValue, to: text, by: .now)
            row = nil
            if text.isEmpty != isEmpty { isEmpty = text.isEmpty }
            if text.isEmpty { choice = nil }
            Self.anyChanged()
        }
    }
    /// Views follow this and not the text, or each letter would build them again.
    private(set) var isEmpty = true
    /// Open tabs the next question comes with, in the order they were added.
    var sharedTabs: [TabID] = [] { didSet { if sharedTabs != oldValue { Self.anyChanged() } } }
    /// What AI follows for the next question. The person may add words, or send it as it is.
    private(set) var skill: SkillItem?
    /// The tab the person picked for it, or that its site is opened. Nil while Selancar finds the place.
    var skillPlace: SkillPlace?
    /// Files, pictures and long texts for the next question.
    var drafts: [Draft] = [] { didSet { if drafts != oldValue { Self.anyChanged() } } }
    /// After a restart: the chat that what waits here was for, until the chats are read.
    @ObservationIgnored var returnsTo: String?
    /// Something waits in one of the inputs, or no longer does. The windows are saved then.
    static var anyChanged: () -> Void = {}
    /// In the side panel, AI may read the page beside it.
    var includesPage: Bool
    /// Who answers and what it may do, chosen before the chat began.
    var ai: AIChoice?
    var mode: AIMode?
    var fullAccessSites: [String] = []
    /// Connectors for the chat that begins here, by their ids. Nil until the person chooses here. Then a new chat has those that are on for new chats.
    var connectors: [String]?
    /// What the person picked with Tab. It holds until the input is empty again.
    private(set) var choice: Destination.Kind?
    /// The row below the input that the arrow keys are on.
    var row: Int?

    init(includesPage: Bool = true) { self.includesPage = includesPage }

    /// Where Enter goes, first in the list, then what Tab offers.
    static func current(in destinations: [Destination], choice: Destination.Kind?) -> Destination? {
        destinations.first { $0.kind == choice } ?? destinations.first
    }

    func cycle(_ destinations: [Destination], by step: Int = 1) {
        guard let current = Self.current(in: destinations, choice: choice),
            let index = destinations.firstIndex(of: current)
        else { return }
        choice = destinations[(index + step + destinations.count) % destinations.count].kind
        row = nil
    }

    func choose(_ kind: Destination.Kind) { choice = kind }

    func follow(_ next: SkillItem?) { (skill, skillPlace, visitedServices, placeQuestion, leftOut) = (next, nil, nil, nil, []) }
    /// What the skill does without, only this time.
    var leftOut: Set<String> = []
    /// Services of the skill, the one visited last first. Nil until the history was asked.
    var visitedServices: [String]?
    /// Selancar cannot know which service is meant. Asked before anything is sent.
    var placeQuestion: PlaceQuestion?

    struct PlaceQuestion {
        var skill: SkillItem
        var services: [SkillService]
        var need: SkillNeed?
        /// The message goes on as it was asked for.
        var goOn: () -> Void
    }

    // MARK: Changing a message that waits

    /// The message that is changed here instead of writing a new one.
    private(set) var editing: EditedMessage?

    func edit(_ message: EditedMessage, _ words: String) {
        endEditing()
        message.kept = text
        editing = message
        text = words
    }

    /// What was typed before is back.
    func endEditing() {
        guard let editing else { return }
        self.editing = nil
        text = editing.kept
    }

    /// Nothing waits here to be sent.
    var isBlank: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && sharedTabs.isEmpty && drafts.isEmpty && editing == nil
    }

    func clear() {
        text = ""
        choice = nil
        row = nil
        sharedTabs = []
        drafts = []
        follow(nil)
        fullAccessSites = []
        connectors = nil
    }

    /// - Parameter home: The row that says where the text goes. It is chosen as long as no other one is.
    func moveRow(by step: Int, count: Int, from home: Int? = nil) {
        guard count > 0 else { return }
        if let home {
            let next = ((row ?? home) + step + count) % count
            return row = next == home ? nil : next
        }
        guard let row else { return self.row = step > 0 ? 0 : count - 1 }
        // Past either end, Enter goes back to what was typed.
        let next = row + step
        self.row = (0..<count).contains(next) ? next : nil
    }
}

/// A message that waits and is being changed. It does not go out meanwhile, also not when its tab or window closes: the
/// hold ends with this.
final class EditedMessage {
    let chat: ChatID
    let id: String
    /// What was in the input before.
    fileprivate(set) var kept = ""
    private let release: @Sendable () -> Void

    init(_ id: String, of chat: ChatID, release: @escaping @Sendable () -> Void) {
        (self.id, self.chat, self.release) = (id, chat, release)
    }

    deinit { release() }
}
