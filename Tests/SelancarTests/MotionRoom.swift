import AppKit
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

/// A window with painted pages in which everything moves as it does for a person.
protocol MotionRoom {
    var shell: ShellModel { get }
    var window: BrowserWindow { get }
}

extension MotionRoom {
    static func room() -> (ShellModel, BrowserWindow) {
        Preferences.useScratch()
        let (shell, window) = testWindow(engine: PaintedEngine())
        shell.motion.override(.full)
        shell.ai.set(.all)
        return (shell, window)
    }

    var store: BrowserStore { shell.store }
    var layout: ShellLayout { window.stage.layout }

    func page(_ name: String) async -> TabID {
        let id = store.open(URL(string: "https://\(name).example/\(name)")!, from: .keyboard)
        await window.rest()
        return id
    }

    func chat(_ question: String) -> Chat {
        var chat = Chat(question: question, at: .now)
        let lines = (0..<30).map { String(repeating: "\(question) \($0) ", count: 3 + ($0 * question.utf8.count * 7) % 23) }
        chat.apply(.text(lines.joined(separator: "\n\n")), at: .now)
        chat.finish(at: .now)
        shell.chats!.put(chat)
        return chat
    }

    /// A page beside a chat.
    func pageAndChat() async {
        _ = await page("reef")
        await open(chat("Alpha"))
    }

    /// The chat of the page in view, in the panel.
    func open(_ chat: Chat) async {
        shell.openChat(chat.id, here: true, from: .keyboard)
        if !layout.isAssistantOpen { shell.toggleAssistant(from: .keyboard) }
        await window.rest()
        #expect(shell.shownChat?.id == chat.id && layout.isAssistantOpen)
    }

    func all<View: NSView>(_ type: View.Type, in view: NSView? = nil) -> [View] {
        let view = view ?? window.contentView!
        return ((view as? View).map { [$0] } ?? []) + view.subviews.flatMap { all(type, in: $0) }
    }

    var host: PageHostView { all(PageHostView.self).first { !$0.isHidden }! }

    /// Everything that looks different now, as rectangles.
    func differences(from before: Film, above least: Float = 0.012) throws -> [CGRect] {
        let now = try #require(Film.now(of: window))
        var groups: [CGRect] = []
        // macOS cuts the round corners of a window itself, and now and then a picture has them not yet cut.
        func isCorner(_ index: Int) -> Bool {
            let column = index % now.columns, row = index / now.columns
            return (column < 2 || column >= now.columns - 2) && (row < 2 || row >= now.rows - 2)
        }
        for index in 0..<now.columns * now.rows
        where !isCorner(index)
            && Film.difference(now.pictures[0].squares[index], before.pictures[0].squares[index]) > least
        {
            var square = CGRect(x: index % now.columns * 8, y: index / now.columns * 8, width: 8, height: 8)
            while let near = groups.firstIndex(where: { $0.insetBy(dx: -9, dy: -9).intersects(square) }) {
                square = square.union(groups.remove(at: near))
            }
            groups.append(square)
        }
        return groups
    }

    /// Everything that moves in the window now.
    func animations(_ layer: CALayer? = nil) -> [(name: String, animation: CAAnimation)] {
        guard let layer = layer ?? window.contentView?.layer, !layer.isHidden else { return [] }
        let owner = layer.delegate.map { String(describing: type(of: $0)) } ?? "\(type(of: layer))"
        return (layer.animationKeys() ?? []).compactMap { key in layer.animation(forKey: key).map { ("\(owner) \(key)", $0) }
        }
            + (layer.sublayers ?? []).flatMap { animations($0) }
    }
}

/// A movement there and back.
enum Move: String, CaseIterable {
    case panel, panelByKeyboard, sidebar, split, address, commands, find, newTab, list, site, picker, fullChat, task

    func there(_ shell: ShellModel, _ others: [TabID]) {
        switch self {
        case .panel: shell.toggleAssistant(from: .pointer)
        case .panelByKeyboard: shell.toggleAssistant(from: .keyboard)
        case .sidebar: shell.toggleSidebar(from: .pointer)
        case .split: shell.openSideBySide(others, from: .pointer)
        case .address: shell.openBar(.address, from: .pointer)
        case .commands: shell.openBar(.commands, from: .pointer)
        case .find: shell.openFind()
        case .newTab: _ = shell.store.openNewTab(from: .pointer)
        case .list: shell.openList(from: .pointer)
        case .site: shell.toggleSitePanel(from: .pointer)
        case .picker: shell.togglePicker(.tabs)
        case .fullChat: shell.showFullChat(from: .pointer)
        case .task: shell.openTask(shell.chats!.tasks.first!.id, from: .pointer)
        }
    }

    func back(_ shell: ShellModel) {
        switch self {
        case .panel: shell.toggleAssistant(from: .pointer)
        case .panelByKeyboard: shell.toggleAssistant(from: .keyboard)
        case .sidebar: shell.toggleSidebar(from: .pointer)
        case .split: shell.perform(.separatePages, from: .pointer)
        case .address, .commands: shell.closeBar(from: .pointer)
        case .find: shell.closeFind()
        case .newTab: shell.closeTabs([shell.store.activeID!], from: .pointer)
        case .list: shell.closeList(from: .pointer)
        case .site: shell.toggleSitePanel(from: .pointer)
        case .picker: shell.togglePicker(.tabs)
        case .fullChat: shell.showPage(from: .pointer)
        case .task: shell.showOwnPage(from: .pointer)
        }
    }
}
