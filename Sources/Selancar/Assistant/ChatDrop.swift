import AppKit
import SelancarCore
import SwiftUI

/// Something that can be let go over the chat, to go with the next question.
enum ChatDrop {
    case tabs([TabID])
    case link(URL)
    case text(String)
    case files(count: Int)

    init?(_ board: NSPasteboard) {
        if Attachments.hasFiles(board) {
            let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            self = .files(count: max(1, files?.count ?? 1))
        } else if let url = NSURL(from: board) as URL?, ["http", "https"].contains(url.scheme?.lowercased()) {
            self = .link(url)
        } else if let text = board.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            self = .text(text)
        } else {
            return nil
        }
    }

    init?(_ item: HeldPage) {
        switch item {
        case .tabs(let ids): self = .tabs(ids)
        case .pane(let id): self = .tabs([id])
        case .link(let url): self = .link(url)
        }
    }

    /// What letting go does, on the input.
    var title: String {
        switch self {
        case .tabs(let ids): say(ids.count, "Let AI read this tab", "Let AI read \(ids.count) tabs")
        case .link: say("Add link")
        case .text: say("Add text")
        case .files(let count): say(count, "Add file", "Add \(count) files")
        }
    }

    var symbol: String {
        switch self {
        case .tabs: "square.on.square"
        case .link: "link"
        case .text: "text.quote"
        case .files: "paperclip"
        }
    }
}

extension ShellModel {
    /// What of it can go with the question here. Nil when there is no place for it.
    func accepts(_ drop: ChatDrop) -> ChatDrop? {
        switch drop {
        case .tabs(let ids):
            // An empty tab or another chat has nothing to read.
            let pages = ids.filter { store.tabs[$0]?.url != nil && BrowserHands.isForAI(store.tabs[$0]?.url) }
            return center != nil && ai.isOn(.chat) && !pages.isEmpty ? .tabs(pages) : nil
        case .files: return center != nil && ai.isOn(.chat) ? drop : nil
        case .link, .text: return drop
        }
    }

    func add(_ drop: ChatDrop, from board: NSPasteboard? = nil) {
        guard let drop = accepts(drop), let input else { return }
        switch drop {
        case .tabs(let ids):
            withAnimation(motion.morph(.entry)) {
                // The page beside the chat is not a card. It has a switch of its own.
                if view == .page, let id = store.tabs.activeID, ids.contains(id) { input.includesPage = true }
                let new = ids.filter { !input.sharedTabs.contains($0) && !(view == .page && $0 == store.tabs.activeID) }
                input.sharedTabs += new
            }
        case .link(let url): stage?.insert(url.absoluteString)
        case .text(let text):
            if center != nil, ai.isOn(.chat), Attachments.isLong(text) { return add([Attachments.draft(ofText: text)]) }
            stage?.insert(text)
        case .files:
            guard let board else { return }
            Task { add(await Attachments.drafts(from: board), to: input) }
        }
        stage?.focusInput(selectingAll: false)
    }
}

extension StageView {
    /// Where something can be let go for the question: the whole chat, or the input of a new tab.
    var chatArea: CGRect? {
        guard shell.stage === self, !shell.isInSetup else { return nil }
        switch layout.view {
        case .page: return layout.isAssistantOpen ? layout.assistantPanel : nil
        case .chat: return layout.chat()
        case .start:
            let input = layout.input(height: shell.inputHeight)
            return input.insetBy(dx: -40, dy: -40).intersection(layout.card)
        }
    }

    func takesForChat(_ drop: ChatDrop?, at point: CGPoint) -> Bool {
        let accepted = chatArea?.contains(point) == true ? drop.flatMap(shell.accepts) : nil
        input.aim(accepted)
        return accepted != nil
    }

    // MARK: Files, links and text from pages and other apps

    static let chatTypes: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .string, .png, .tiff]

    private func dragged(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let point = convert(sender.draggingLocation, from: nil)
        guard takesForChat(ChatDrop(sender.draggingPasteboard), at: point) else { return [] }
        let allowed = sender.draggingSourceOperationMask
        return allowed.contains(.copy) ? .copy : allowed.contains(.link) ? .link : allowed.intersection(.generic)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { dragged(sender) }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { dragged(sender) }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { input.aim(nil) }
    override func draggingEnded(_ sender: any NSDraggingInfo) { input.aim(nil) }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let board = sender.draggingPasteboard
        guard let drop = ChatDrop(board), takesForChat(drop, at: convert(sender.draggingLocation, from: nil)) else {
            return false
        }
        input.aim(nil)
        shell.add(drop, from: board)
        return true
    }
}
