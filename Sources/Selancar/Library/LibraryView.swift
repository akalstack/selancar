import SelancarCore
import SwiftUI

enum LibraryPage: Hashable {
    case history, bookmarks, downloads
    /// Bookmarks, with this one open to change it.
    case bookmark(Bookmark.ID)

    static let tabs: [LibraryPage] = [.history, .bookmarks, .downloads]
    var title: String {
        switch self {
        case .history: say("History")
        case .bookmarks, .bookmark: say("Bookmarks")
        case .downloads: say("Downloads")
        }
    }
    fileprivate var symbol: String {
        switch self {
        case .history: "clock"
        case .bookmarks, .bookmark: "bookmark"
        case .downloads: "arrow.down.circle"
        }
    }
}

/// What was opened, kept and downloaded, in a window of its own.
struct LibraryView: View {
    let shell: ShellModel
    @State private var page: LibraryPage
    @State private var search = LibrarySearch()
    @State private var edited: Bookmark?

    init(shell: ShellModel, start: LibraryPage) {
        self.shell = shell
        if case .bookmark(let id) = start {
            _page = State(initialValue: .bookmarks)
            _edited = State(initialValue: shell.space.library.bookmarks[id])
        } else {
            _page = State(initialValue: start)
        }
    }

    var body: some View {
        let _ = WorkCount.built("LibraryView")
        PanelSheet {
            LibraryField(search: search, name: page.title)
            SideList(label: say("Part of the library"), items: LibraryPage.tabs, chosen: { page }, open: { page = $0 }) {
                hasRing in
                ForEach(LibraryPage.tabs, id: \.self) { tab in
                    SideListButton(title: tab.title, symbol: tab.symbol, isChosen: page == tab, hasRing: hasRing) { page = tab }
                }
            }
        } content: {
            switch page {
            case .history: HistoryList(shell: shell, search: search)
            case .bookmarks, .bookmark: BookmarkList(shell: shell, search: search, edited: $edited)
            case .downloads: DownloadList(shell: shell, search: search)
            }
        }
        .frame(minWidth: 560, idealWidth: 780, maxWidth: .infinity, minHeight: 360, idealHeight: 560, maxHeight: .infinity)
        .onChange(of: page) { search.text = "" }
        .sheet(item: $edited) { BookmarkForm(shelf: shell.space.library.shelf, bookmark: $0) }
    }
}

/// What is typed in the search field. Only the field and `Follows` read it, so a letter builds nothing else.
@Observable
private final class LibrarySearch {
    var text = ""
}

private struct LibraryField: View {
    let search: LibrarySearch
    let name: String

    var body: some View {
        SearchField(text: Bindable(search).text, prompt: say("Search"), label: say("Search \(name)"))
    }
}

/// Tells a list what is typed, now and after every letter.
private struct Follows: View {
    let search: LibrarySearch
    let ask: (String) -> Void

    var body: some View { Color.clear.onChange(of: search.text, initial: true) { _, text in ask(text) } }
}

extension ShellModel {
    /// From the library or a list: the browser comes to the front with it.
    func openFromLibrary(_ urls: [URL]) {
        for url in urls { store.open(url, from: .pointer) }
        (stage as? NSView)?.window?.makeKeyAndOrderFront(nil)
    }
}

private struct SiteRow: View {
    let shell: ShellModel
    let title: String
    let url: URL
    var detail: String?

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let icon = shell.space.icons[url.siteName] {
                    SitePicture(icon: icon, size: 16)
                } else {
                    SiteTile(name: url.siteName, size: 16)
                }
            }
            .frame(width: 18, height: 18).accessibilityHidden(true)
            Text(title).foregroundStyle(Theme.ink).lineLimit(1).layoutPriority(1)
            Text(url.siteName).words(12).foregroundStyle(Theme.quiet).lineLimit(1)
            Spacer(minLength: 8)
            if let detail { Text(detail).words(12).foregroundStyle(Theme.quiet).monospacedDigit().fixedSize() }
        }
        .words(13)
        .padding(.vertical, 3)
        .help(url.absoluteString)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Rows without lines, and room between the list and the edge of the sheet.
    fileprivate func calmList() -> some View {
        scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 34).slimScrollBar()
    }
}

// MARK: - History

private struct HistoryList: View {
    let shell: ShellModel
    let search: LibrarySearch
    @State private var found = LiveSearch<Question, Rows>(Rows())
    @State private var chosen: Set<URL> = []
    @State private var limit = 200

    private struct Question: Equatable {
        let query: String, limit: Int, version: Int
    }

    nonisolated private struct Rows: Equatable, Sendable {
        var query = ""
        var days: [HistoryDay] = []
        var count = 0
        var isRead = false
    }

    private var library: Library { shell.space.library }

    var body: some View {
        let _ = WorkCount.built("HistoryList")
        let rows = found.found
        VStack(spacing: 0) {
            PanelHead(title: say("History")) {
                if !shell.space.isPrivate {
                    if !chosen.isEmpty { Button(say("Delete")) { delete(chosen) } }
                    Button(say("Clear Browsing Data…")) { shell.openSettings(.privacy) }
                }
            }
            if shell.space.isPrivate {
                EmptyState(symbol: "eyeglasses", text: say("A private window keeps no history."))
            } else if rows.days.isEmpty {
                if rows.isRead {
                    EmptyState(
                        symbol: "clock",
                        text: rows.query.isEmpty ? say("Pages you open appear here.") : say("No page matches “\(rows.query)”."))
                } else {
                    Color.clear
                }
            } else {
                List(selection: $chosen) {
                    ForEach(rows.days) { day in
                        Text(Self.name(day.day)).words(12, .semibold).foregroundStyle(Theme.quiet)
                            .padding(.top, day.id == rows.days.first?.id ? 0 : 12).selectionDisabled()
                            .listRowSeparator(.hidden).accessibilityAddTraits(.isHeader)
                        ForEach(day.entries) { entry in
                            SiteRow(
                                shell: shell, title: entry.displayTitle, url: entry.url,
                                detail: entry.last.formatted(date: .omitted, time: .shortened)
                            )
                            .tag(entry.url).listRowSeparator(.hidden)
                            // More of it, when the end comes into view.
                            .onAppear {
                                if entry.id == rows.days.last?.entries.last?.id, rows.count >= limit { limit += 200 }
                            }
                        }
                    }
                }
                .calmList()
                .onDeleteCommand { delete(chosen) }
                .contextMenu(forSelectionType: URL.self) { urls in
                    Button(say("Open")) { shell.openFromLibrary(Array(urls)) }
                    Divider()
                    Button(say("Delete")) { delete(urls) }
                    if urls.count == 1, let url = urls.first {
                        Button(say("Delete Everything from \(url.siteName)")) {
                            Task { await library.deleteHistory(of: url.siteName) }
                        }
                    }
                } primaryAction: {
                    shell.openFromLibrary(Array($0))
                }
            }
        }
        .background { Follows(search: search) { ask($0) } }
        .onChange(of: limit) { ask(search.text) }
        .onChange(of: library.version) { ask(search.text) }
        .onChange(of: rows) { _, rows in
            if !chosen.isEmpty { chosen.formIntersection(rows.days.flatMap(\.entries).map(\.url)) }
        }
    }

    private func ask(_ query: String) {
        let limit = limit
        found.ask(Question(query: query, limit: limit, version: library.version)) { [history = library.history] in
            {
                let pages = await history.pages(matching: query, limit: limit)
                return Task.isCancelled ? nil : Rows(query: query, days: HistoryDay.days(pages), count: pages.count, isRead: true)
            }
        }
    }

    private func delete(_ urls: Set<URL>) { Task { await library.delete(Array(urls)) } }

    private static func name(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return say("Today") }
        if calendar.isDateInYesterday(day) { return say("Yesterday") }
        return day.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
    }
}

// MARK: - Bookmarks

private struct BookmarkList: View {
    let shell: ShellModel
    let search: LibrarySearch
    @Binding var edited: Bookmark?
    /// Nil while nothing is searched.
    @State private var found = LiveSearch<String, [Bookmark]?>(nil)
    @State private var chosen: Set<Bookmark.ID> = []

    private var shelf: BookmarkShelf { shell.space.library.shelf }

    var body: some View {
        let _ = WorkCount.built("BookmarkList")
        let bookmarks = shelf.bookmarks
        PanelHead(title: say("Bookmarks")) {
            if chosen.count == 1 { Button(say("Edit…")) { edited = chosen.first.flatMap { bookmarks[$0] } } }
            if !chosen.isEmpty { Button(say("Delete")) { delete(chosen) } }
            Button(say("New Folder")) {
                let folder = Bookmark(folder: say("New Folder"))
                shelf.change { $0.insert([folder]) }
                edited = folder
            }
        }
        if bookmarks.isEmpty {
            EmptyState(
                symbol: "bookmark",
                text:
                    say(
                        "Pages you bookmark appear here. \(shell.look.shortcuts[.toggleBookmark]?.label ?? "") adds the one in view."
                    ))
        } else {
            List(selection: $chosen) {
                if let found = found.found {
                    ForEach(found) { row($0).listRowSeparator(.hidden) }
                } else {
                    OutlineGroup(bookmarks.items, children: \.inside) { row($0).listRowSeparator(.hidden) }
                }
            }
            .background { Follows(search: search) { ask($0) } }
            .onChange(of: bookmarks) { ask(search.text, again: true) }
            .calmList()
            .onDeleteCommand { delete(chosen) }
            .contextMenu(forSelectionType: Bookmark.ID.self) { ids in
                let pages = pages(ids)
                if !pages.isEmpty {
                    Button(say(pages.count, "Open", "Open \(pages.count) Pages")) { shell.openFromLibrary(pages) }
                }
                if ids.count == 1, let one = ids.first.flatMap({ bookmarks[$0] }) { Button(say("Edit…")) { edited = one } }
                if !bookmarks.folders.isEmpty {
                    Menu(say("Move to")) {
                        Button(say("Bookmarks")) { shelf.change { $0.move(ids, to: nil) } }
                        ForEach(bookmarks.folders, id: \.folder.id) { folder, depth in
                            Button(String(repeating: "   ", count: depth) + folder.displayTitle) {
                                shelf.change { $0.move(ids, to: folder.id) }
                            }
                            .disabled(ids.contains(folder.id))
                        }
                    }
                }
                Divider()
                Button(say("Delete")) { delete(ids) }
            } primaryAction: { ids in
                shell.openFromLibrary(pages(ids))
            }
        }
    }

    private func ask(_ query: String, again: Bool = false) {
        guard !query.isEmpty else { return found.clear() }
        found.ask(query, again: again) { [bookmarks = shelf.bookmarks] in
            {
                let fits = CommandBar.bookmarks(for: query, in: bookmarks.found)
                return Task.isCancelled ? nil : .some(fits.map(\.bookmark))
            }
        }
    }

    @ViewBuilder private func row(_ bookmark: Bookmark) -> some View {
        if let url = bookmark.url {
            SiteRow(shell: shell, title: bookmark.displayTitle, url: url)
        } else {
            HStack(spacing: 10) {
                Sign("folder").foregroundStyle(Theme.symbol).frame(width: 16).accessibilityLabel(say("Folder"))
                Text(bookmark.displayTitle).foregroundStyle(Theme.ink).lineLimit(1)
                Text(bookmark.pages.count.formatted()).foregroundStyle(Theme.quiet).monospacedDigit()
            }
            .words(13).padding(.vertical, 3)
            .accessibilityElement(children: .combine)
        }
    }

    private func pages(_ ids: Set<Bookmark.ID>) -> [URL] {
        ids.compactMap { shelf.bookmarks[$0] }.flatMap(\.pages).compactMap(\.url)
    }

    private func delete(_ ids: Set<Bookmark.ID>) {
        guard !ids.isEmpty else { return }
        let old = shelf.bookmarks
        shelf.change { $0.remove(ids) }
        shell.notify(
            Notice(
                text: ids.count == 1 ? say("Bookmark removed") : say("Bookmarks removed"),
                action: (
                    say("Undo"),
                    { [shelf] in
                        shelf.change { $0 = old }
                    }
                )))
        chosen = []
    }
}

extension Bookmark {
    /// Nil for a page, so a list shows no arrow beside it.
    fileprivate var inside: [Bookmark]? { isFolder ? children : nil }
}

private struct BookmarkForm: View {
    let shelf: BookmarkShelf
    let bookmark: Bookmark
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var address = ""
    @State private var folder: Bookmark.ID?

    var body: some View {
        SheetForm(title: bookmark.isFolder ? say("Folder") : say("Bookmark"), width: 460) {
            Section {
                SettingField(say("Name"), text: $title, width: 280)
                if !bookmark.isFolder { SettingField(say("Address"), text: $address, width: 280) }
                SettingPicker(say("Folder"), selection: $folder) {
                    Text(say("Bookmarks")).tag(Bookmark.ID?.none)
                    ForEach(places, id: \.folder.id) { folder, depth in
                        Text(String(repeating: "   ", count: depth) + folder.displayTitle).tag(Bookmark.ID?.some(folder.id))
                    }
                }
            }
        } buttons: {
            Button(say("Delete"), role: .destructive) {
                shelf.change { $0.remove([bookmark.id]) }
                dismiss()
            }
            Spacer()
            Button(say("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button(say("Save")) { save() }.buttonStyle(.main).keyboardShortcut(.defaultAction).disabled(
                !bookmark.isFolder && url == nil)
        }
        .onAppear {
            title = bookmark.title
            address = bookmark.url?.absoluteString ?? ""
            folder = shelf.bookmarks.parent(of: bookmark.id)
        }
    }

    /// A folder cannot go into itself or into what it holds.
    private var places: [(folder: Bookmark, depth: Int)] {
        let inside = Set(Bookmarks([bookmark]).folders.map(\.folder.id))
        return shelf.bookmarks.folders.filter { !inside.contains($0.folder.id) }
    }

    private var url: URL? {
        URL(string: address.trimmingCharacters(in: .whitespaces)).flatMap { History.remembers($0) ? $0 : nil }
    }

    private func save() {
        let id = bookmark.id, title = title.trimmingCharacters(in: .whitespacesAndNewlines), url = url, folder = folder
        let moves = folder != shelf.bookmarks.parent(of: id)
        shelf.change {
            $0.rename(id, title)
            if let url { $0.setURL(url, of: id) }
            if moves { $0.move([id], to: folder) }
        }
        dismiss()
    }
}

// MARK: - Downloads

private struct DownloadList: View {
    let shell: ShellModel
    let search: LibrarySearch
    @State private var chosen: Set<UUID> = []

    private var center: DownloadCenter { shell.space.downloads }

    var body: some View {
        let query = search.text
        let list = center.list.all.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
        PanelHead(title: say("Downloads")) {
            Button(say("Open Folder")) { NSWorkspace.shared.open(DownloadCenter.folder) }
            if !center.list.all.isEmpty {
                Button(say("Clear List")) { center.clear() }.disabled(center.list.all.allSatisfy(\.isRunning))
            }
        }
        if list.isEmpty {
            EmptyState(
                symbol: "arrow.down.circle",
                text: query.isEmpty ? say("Files you download appear here.") : say("No file matches “\(query)”."))
        } else {
            List(list, selection: $chosen) { row($0).listRowSeparator(.hidden) }
                .calmList()
                .onDeleteCommand { center.remove(chosen) }
                .contextMenu(forSelectionType: UUID.self) { ids in
                    if ids.count == 1, let one = ids.first.flatMap({ center.list[$0] }), one.state == .done {
                        Button(say("Open")) { center.open(one) }
                        Button(say("Show in Finder")) { center.show(one) }
                        Divider()
                    }
                    Button(say("Remove from List")) { center.remove(ids) }
                } primaryAction: { ids in
                    if let one = ids.first.flatMap({ center.list[$0] }) { center.open(one) }
                }
        }
    }

    @ViewBuilder private func row(_ download: Download) -> some View {
        if download.isRunning, let danger = download.danger {
            HeldDownload(download: download, danger: danger) { keeps in
                if keeps { center.keep(download.id) } else { center.cancel(download.id) }
            }
        } else {
            plainRow(download)
        }
    }

    private func plainRow(_ download: Download) -> some View {
        HStack(spacing: 10) {
            Image(
                nsImage: NSWorkspace.shared.icon(
                    for: .init(filenameExtension: (download.name as NSString).pathExtension) ?? .data)
            )
            .resizable().frame(width: 28, height: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(download.name).words(13).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                if download.isRunning { ProgressView(value: download.progress ?? 0).controlSize(.small).labelsHidden() }
                Text(download.detail).words(12).monospacedDigit()
                    .foregroundStyle(isFailed(download) ? Theme.warning : Theme.quiet).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if download.isPaused || download.canResume {
                RowButton(symbol: "arrow.clockwise", label: say("Go On"), reach: .around(5)) { center.resume(download.id) }
            } else if download.isRunning, center.canPause(download.id) {
                RowButton(symbol: "pause.fill", label: say("Pause Download"), reach: .around(5)) { center.pause(download.id) }
            }
            if download.isRunning {
                RowButton(symbol: "xmark", label: say("Stop Download"), reach: .around(5)) { center.cancel(download.id) }
            } else if download.state == .done {
                RowButton(symbol: "magnifyingglass", label: say("Show in Finder"), reach: .around(5)) { center.show(download) }
            }
        }
        .padding(.vertical, 5)
    }

    private func isFailed(_ download: Download) -> Bool { if case .failed = download.state { true } else { false } }
}

/// The engine keeps this file from being opened. Only these two buttons decide.
private struct HeldDownload: View {
    let download: Download
    let danger: Download.Danger
    let answer: (_ keeps: Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Sign("exclamationmark.triangle.fill").font(.system(size: 18)).foregroundStyle(Theme.warning)
                    .frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(download.name).words(13, .semibold).foregroundStyle(Theme.ink).lineLimit(1)
                        .truncationMode(.middle)
                    Text(danger.warning).words(12).foregroundStyle(Theme.quiet)
                        .fixedSize(horizontal: false, vertical: true)
                    if let site = download.source?.siteName {
                        Text(say("From \(site)")).words(12).foregroundStyle(Theme.quiet).lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            HStack {
                Spacer()
                Button(danger == .harmful ? say("Keep Anyway") : say("Keep")) { answer(true) }
                Button(say("Delete")) { answer(false) }
            }
        }
        .padding(12)
        .background(Rounded(10).fill(Theme.warning.opacity(0.08)))
        .padding(.vertical, 5)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Selancar held back \(download.name)"))
    }
}
