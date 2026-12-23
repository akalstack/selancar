import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import SwiftUI

/// What is wrong with the page in view, in plain words, with what usually helps. It needs no AI.
struct ProblemsSheet: View {
    let site: String
    let problems: [PageProblem]
    let reload: () -> Void
    let clear: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(problems.isEmpty ? "Nothing Is Wrong with This Page" : "What Is Wrong with This Page")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text(
                problems.isEmpty
                    ? "Selancar found no errors, and nothing that failed to load. If the page still does not work, loading it again or clearing what \(site) has saved often helps."
                    : site
            )
            .font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true).padding(.top, 3)
            if !problems.isEmpty {
                // As high as the list, up to a limit.
                ViewThatFits(in: .vertical) {
                    list
                    ScrollView { list }.scrollBounceBehavior(.basedOnSize)
                }
                .frame(maxHeight: 320).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button("Clear Data of This Site…", action: clear)
                Spacer(minLength: 0)
                Button("Close", action: close).keyboardShortcut(.cancelAction)
                Button("Reload Page", action: reload).buttonStyle(.main).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 16)
        }
        .padding(20)
        .frame(width: 460)
        .background(Theme.surface)
        .buttonStyle(.quiet)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(problems) { problem in
                VStack(alignment: .leading, spacing: 2) {
                    Text(problem.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    Text(problem.advice).font(.system(size: 13)).foregroundStyle(Theme.quiet)
                    if !problem.what.isEmpty {
                        Text(problem.what).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.quiet)
                            .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14)
    }
}

extension ShellModel {
    func showPageProblems() {
        guard let page = store.activePage, let window = (stage as? NSView)?.window else { return }
        Task {
            let found: [PageProblem] =
                if let failure = page.engine.state.failure {
                    [PageProblem(failure)]
                } else if let actions = page.engine as? any PageActions { await PageProblem.all(of: actions) } else { [] }
            guard window.attachedSheet == nil else { return }
            let sheet = NSWindow(contentViewController: NSViewController())
            let close = { window.endSheet(sheet) }
            let view = ProblemsSheet(
                site: page.url?.siteName ?? "This page", problems: found,
                reload: {
                    close()
                    page.engine.reload()
                },
                clear: {
                    close()
                    self.clearSiteData()
                }, close: close)
            sheet.contentViewController = NSHostingController(rootView: view.tint(Theme.accent))
            sheet.styleMask = [.titled, .fullSizeContentView]
            sheet.titlebarAppearsTransparent = true
            sheet.appearance = window.appearance
            await window.beginSheet(sheet)
        }
    }

    // MARK: Tables of a chat

    func copy(_ table: ResultTable) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(table.tabbed, forType: .string)
        notify(Notice(text: "Copied"))
    }

    func save(_ table: ResultTable) {
        let downloads = space.downloads
        Task {
            let name = (table.title.isEmpty ? "Table" : table.title) + ".csv"
            guard let saved = await downloads.keep(Data(tableAsCsv(table: table.core).utf8), as: name) else {
                return notify(Notice(text: "The Downloads folder cannot be written to"))
            }
            notify(Notice(text: "Saved \(saved.name)", action: ("Show", { downloads.show(saved) })))
        }
    }
}

extension ChatController {
    func actions(of request: ChatRequest, in id: ChatID, entry: Int, _ shell: ShellModel) -> CardActions {
        CardActions(
            answer: { [weak self] in self?.answer($0, for: id) },
            leaves: { [weak shell] in shell?.stage?.sendChosen($0, from: $1, entry: entry) },
            turnDone: { [weak self] in self?.core?.turnDone($0, for: id) },
            fill: { [weak self] in await self?.core?.fillPrivately($0, for: id) },
            setUp: { [weak self] in await self?.core?.setUpConnector(key: $0, for: id) },
            showTab: { [weak shell] in
                guard let tab = request.tab.flatMap(TabID.init(text:)) else { return }
                shell?.showForPerson(tab)
            })
    }
}

extension ShellModel {
    /// The page AI asks about, with the chat beside it.
    func showForPerson(_ tab: TabID) {
        guard let shell = profile.shell(of: tab) else { return }
        shell.store.models[tab]?.isPanelOpen = true
        if shell.store.tabs.activeID != tab { shell.store.select(tab, from: .pointer) }
        if shell.view == .chat { shell.showPageForAI(in: tab) }
    }
}
