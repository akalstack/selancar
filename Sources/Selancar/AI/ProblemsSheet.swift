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
            Text(problems.isEmpty ? say("Nothing Is Wrong with This Page") : say("What Is Wrong with This Page"))
                .words(15, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text(
                problems.isEmpty
                    ? say(
                        "Selancar found no errors, and nothing that failed to load. If the page still does not work, loading it again or clearing what \(site) has saved often helps."
                    )
                    : site
            )
            .words(13).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true).padding(.top, 3)
            if !problems.isEmpty {
                FadingScroll(upTo: 320) { list }
            }
            HStack(spacing: 8) {
                Button(say("Clear Data of This Site…"), action: clear)
                Spacer(minLength: 0)
                Button(say("Close"), action: close).keyboardShortcut(.cancelAction)
                Button(say("Reload Page"), action: reload).buttonStyle(.main).keyboardShortcut(.defaultAction)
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
                    Text(problem.title).words(13, .medium).foregroundStyle(Theme.ink)
                    Text(problem.advice).words(13).foregroundStyle(Theme.quiet)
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
                site: page.url?.siteName ?? say("This page"), problems: found,
                reload: {
                    close()
                    page.engine.reload()
                },
                clear: {
                    close()
                    self.clearSiteData()
                }, close: close)
            sheet.contentViewController = NSHostingController(rootView: view.ruledRing().themed(space.look))
            sheet.styleMask = [.titled, .fullSizeContentView]
            sheet.titlebarAppearsTransparent = true
            sheet.appearance = window.appearance
            await window.beginSheet(sheet)
        }
    }

    // MARK: Tables of a chat

    func save(_ table: ResultTable) {
        let downloads = space.downloads
        Task {
            let name = (table.title.isEmpty ? say("Table") : table.title) + ".csv"
            guard let saved = await downloads.keep(Data(tableAsCsv(table: table.core).utf8), as: name) else {
                return notify(Notice(text: say("The Downloads folder cannot be written to")))
            }
            notify(Notice(text: say("Saved \(saved.name)"), action: (say("Show"), { downloads.show(saved) })))
        }
    }
}

extension ChatController {
    func actions(of request: ChatRequest, in id: ChatID, entry: Int, _ shell: ShellModel) -> CardActions {
        CardActions(
            answer: { [weak self, weak shell] in
                self?.answer($0, for: id)
                // The person changes it where it stands, or tells AI how.
                guard request.draft != nil, $0 == SendDraft.change, let tab = request.tab.flatMap(TabID.init(text:)) else {
                    return
                }
                shell?.showForPerson(tab)
            },
            leaves: { [weak shell] in shell?.stage?.sendChosen($0, from: $1, entry: entry) },
            turnDone: { [weak self] in self?.core?.turnDone($0, for: id) },
            fill: { [weak self] in await self?.core?.fillPrivately($0, for: id) },
            logins: { [weak self] in await self?.core?.logins(for: id) ?? [] },
            scopes: { [weak self] in self?.core?.scopes(for: id) ?? [.once] },
            signIn: { [weak self] in await self?.core?.signIn($0, $1, for: id) },
            setUp: { [weak self] in await self?.core?.setUpConnector(key: $0, for: id) },
            solve: { [weak self, weak shell] in if let shell { self?.checks.solve(id, in: shell) } },
            showTab: { [weak shell] in
                guard let tab = request.tab.flatMap(TabID.init(text:)) else { return }
                shell?.showForPerson(tab)
            },
            isTabShown: { [weak shell] in
                guard let shell, shell.view == .page, let tab = request.tab.flatMap(TabID.init(text:)) else { return false }
                return shell.store.activeID == tab || shell.store.tabs.split(of: shell.store.activeID)?.open.contains(tab) == true
            })
    }
}

extension ShellModel {
    /// The page AI asks about, with the chat beside it.
    func showForPerson(_ tab: TabID) {
        profile.model(tab)?.isPanelOpen = true
        showPage(ofTask: tab, from: .pointer)
    }
}
