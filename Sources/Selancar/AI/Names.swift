import Foundation
import SelancarAI
import SelancarCore

// Both the interface and the core have chats. Here "Core" is what the AI core says, and the plain names are what the
// interface shows.
typealias CoreChat = SelancarAI.Chat
typealias CoreMessage = SelancarAI.Message
typealias CoreStep = SelancarAI.Step
typealias CoreQuestion = SelancarAI.Question
typealias CoreStatus = SelancarAI.Status

// For files that only know the interface's chats.
typealias AIChoice = SelancarAI.AiChoice
typealias AIMode = SelancarAI.Mode
typealias FullAccess = SelancarAI.FullAccessInfo
typealias CoreEnding = SelancarAI.Ending

// Most answers say only one or two things.
nonisolated extension Outcome {
    init(
        tab: TabFacts? = nil, page: [PagePart]? = nil, tabs: [TabFacts]? = nil, opened: TabFacts? = nil,
        found: [SelancarAI.Found]? = nil, picture: Data? = nil, before: String? = nil, after: String? = nil, undo: String? = nil,
        note: String? = nil
    ) {
        self.init(
            tab: tab, page: page ?? [], tabs: tabs ?? [], opened: opened, found: found ?? [], picture: picture, before: before,
            after: after, undo: undo, note: note)
    }
}

nonisolated extension Facts {
    init(tab: TabFacts? = nil, elements: [ElementFacts]? = nil, targetSignedIn: Bool = false, changes: [String]? = nil) {
        self.init(
            tab: tab, elements: elements ?? [], targetSignedIn: targetSignedIn, targetUrl: nil, setting: nil,
            changes: changes ?? [])
    }
}
