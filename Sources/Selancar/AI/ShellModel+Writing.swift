import AppKit
import SelancarCore
import SelancarEngine

/// How selected text is written anew.
enum Rewrite: String, CaseIterable {
    case clearer, shorter, friendlier, formal, spelling

    var title: String {
        switch self {
        case .clearer: say("Clearer")
        case .shorter: say("Shorter")
        case .friendlier: say("Friendlier")
        case .formal: say("More Formal")
        case .spelling: say("Fix Spelling")
        }
    }

    var question: String {
        let how =
            switch self {
            case .clearer: "Make this text clearer."
            case .shorter: "Make this text shorter."
            case .friendlier: "Make this text friendlier."
            case .formal: "Make this text more formal."
            case .spelling: "Fix the spelling and grammar of this text, and change nothing else."
            }
        return how + " Keep its language and answer with only the new text."
    }
}

/// Explain and rewrite for text that is selected on a page. Only the selection goes to AI, not the page.
extension ShellModel {
    var canUseSelection: Bool {
        ai.isOn(.writing) && ai.isOn(.chat) && center != nil && view == .page && store.activePage?.engine is any PageActions
    }

    /// For the menu that a right click on selected text opens.
    func selectionMenu() -> [NSMenuItem] {
        guard canUseSelection else { return [] }
        let rewrite = NSMenuItem(title: say("Rewrite"), action: nil, keyEquivalent: "")
        let ways = NSMenu(title: say("Rewrite"))
        for way in Rewrite.allCases { ways.addItem(NSMenuItem.doing(way.title) { [weak self] in self?.rewriteSelection(way) }) }
        rewrite.submenu = ways
        return [
            .doing(say("Explain")) { [weak self] in self?.explainSelection() }, rewrite,
            .doing(say("Ask About This…")) { [weak self] in self?.askAboutSelection() },
        ]
    }

    func explainSelection() {
        withSelection { shell, draft, _, _ in
            shell.ask(say("Explain this in simple words."), with: [draft], includesPage: false)
        }
    }

    func rewriteSelection(_ way: Rewrite) {
        withSelection { shell, draft, selection, tab in
            shell.ask(way.question, with: [draft], includesPage: false)
            guard selection.canReplace, let chat = shell.chat else { return }
            shell.chats?.replaces[chat.id] = tab
        }
    }

    /// The text waits in the input for the person's own question.
    func askAboutSelection() {
        withSelection { shell, draft, _, _ in shell.add([draft]) }
    }

    private func withSelection(_ body: @escaping (ShellModel, Draft, PageReader.Selection, TabID) -> Void) {
        guard canUseSelection, let tab, let page = store.activePage?.engine as? any PageActions else { return }
        Task {
            let selection: PageReader.Selection?
            if let paper = await (page as? any PaperPage)?.paper(withText: false) {
                selection = PageReader.Selection(text: paper.marked, canReplace: false)
            } else {
                selection = PageReader.decode(PageReader.Selection.self, try? await page.run(PageScript.selection, [:]))
            }
            guard let selection, !selection.text.isEmpty,
                self.tab === tab, view == .page
            else { return }
            var draft = Attachments.draft(ofText: selection.text)
            if draft.size > Attachments.limit { draft.problem = say("Too long") }
            showPagePanel(from: .pointer)
            body(self, draft, selection, tab.id)
        }
    }

    /// Puts the newest answer where the text was selected. Only the person does this.
    func replaceSelection(in chat: ChatID) {
        guard let tab = chats?.replaces[chat], let text = chats?.book[chat]?.lastAnswer,
            let page = store.models[tab]?.page?.engine as? any PageActions
        else { return }
        chats?.replaces[chat] = nil
        Task { _ = try? await page.run(PageScript.replaceSelection, ["text": text]) }
    }
}

extension NSMenuItem {
    /// One that does something of its own.
    static func doing(_ title: String, _ block: @escaping () -> Void) -> NSMenuItem {
        let target = BlockTarget(block)
        let item = NSMenuItem(title: title, action: #selector(BlockTarget.run), keyEquivalent: "")
        item.target = target
        // Menus hold their targets only weakly.
        item.representedObject = target
        return item
    }
}

private final class BlockTarget: NSObject {
    private let block: () -> Void
    init(_ block: @escaping () -> Void) { self.block = block }
    @objc func run() { block() }
}
