import AppKit
import SelancarCore
import SelancarEngine
import SwiftUI

/// What is searched in the page in view.
@Observable
final class FindModel {
    var isOpen = false
    var text = ""
    var result: FindResult?
    /// Goes up when the keyboard should return to the field.
    var focus = 0
}

/// A site that wants to use something. Its page waits until there is an answer.
struct SiteQuestion: Identifiable {
    var id = UUID()
    let tab: TabID
    let kinds: [SitePermission]
    /// Such as "https://meet.example".
    let site: String
    /// The page is of the engine that remembers the answer itself.
    var isKeptByEngine = true
    /// For the camera and the microphone, when the engine can choose one.
    var devices: QuestionDevices?
    /// Nil when nobody answered.
    let answer: (Bool?) -> Void

    var name: String { URL(string: site)?.siteName ?? site }
    var text: String { say("\(name) wants to \(SitePermission.phrase(kinds))") }
}

/// What can be done with the page in view.
extension ShellModel {
    private var page: PageModel? { peekPage ?? (view == .page ? store.activePage : nil) }

    // MARK: Find

    func openFind() {
        guard page != nil else { return }
        withAnimation(motion.move(.commandBar, from: .keyboard) ?? motion.fade) { find.isOpen = true }
        find.focus += 1
    }

    func closeFind(returnsKeyboard: Bool = true) {
        guard find.isOpen else { return }
        withAnimation(motion.fade) { find.isOpen = false }
        find.result = nil
        if returnsKeyboard {
            // What was found stays marked, so work goes on from there.
            stage?.focusPage()
        } else {
            for model in store.models.values { model.page?.engine.endFind() }
        }
    }

    /// The text changed: the first place from here on.
    func findTyped() {
        guard let engine = page?.engine else { return }
        guard !find.text.isEmpty else {
            engine.endFind()
            return find.result = nil
        }
        look(forward: true, in: engine)
    }

    func findNext(forward: Bool) {
        guard let engine = page?.engine else { return }
        if find.text.isEmpty { return openFind() }
        look(forward: forward, in: engine)
    }

    private func look(forward: Bool, in engine: any PageEngine) {
        let text = find.text
        Task {
            let result = await engine.find(text, forward: forward)
            guard text == find.text, engine === page?.engine else { return }
            if result != find.result, let words = Self.words(for: result) { announce(words) }
            find.result = result
        }
    }

    static func words(for result: FindResult?) -> String? {
        guard let result else { return nil }
        guard result.isFound else { return say("Not found") }
        guard let count = result.count else { return nil }
        if let current = result.current { return say("\(current) of \(count)") }
        return count >= 1000 ? "1000+" : say("\(count) found")
    }

    // MARK: Zoom

    func zoom(_ direction: Int) {
        guard let page, let url = page.url else { return }
        let zoom: Double
        if space.engine.engine(of: page.engine).keepsZoom {
            // It tells the other tabs of that site by itself.
            zoom = SiteRules.zoom(after: page.engine.zoom, direction)
            page.engine.zoom = zoom
        } else {
            guard let next = space.sites.change({ $0.changeZoom(of: url, direction) }) else { return }
            zoom = next
            // Every tab of that site, also the one beside it.
            for model in store.models.values where model.page?.url?.host() == url.host() { model.page?.engine.zoom = zoom }
        }
        let percent = "\(Int((zoom * 100).rounded())) %"
        notify(
            Notice(
                text: say("\(url.siteName) at \(percent)", meaning: "how large it is shown"), kind: "zoom",
                action: zoom == 1 ? nil : (say("Actual Size"), { [weak self] in self?.zoom(0) })))
    }

    // MARK: Bookmarks

    func toggleBookmark() {
        guard let page, let url = page.url else { return }
        if let known = space.library.bookmarks.bookmark(of: url) {
            space.library.shelf.change { $0.remove([known.id]) }
            let parent = space.library.bookmarks.parent(of: known.id)
            notify(
                Notice(
                    text: say("Bookmark removed"),
                    action: (say("Undo"), { [space] in space.library.shelf.change { $0.insert([known], in: parent) } })))
        } else {
            let new = Bookmark(page.displayTitle, url: url)
            space.library.shelf.change { $0.insert([new]) }
            notify(
                Notice(text: say("Bookmarked"), action: (say("Edit"), { [weak self] in self?.showLibrary(.bookmark(new.id)) })))
        }
    }

    /// Several tabs get a folder of their own.
    func bookmark(_ ids: [TabID]) {
        let known = Set(space.library.bookmarks.pages.compactMap(\.url))
        let new = ids.compactMap { id -> Bookmark? in
            guard let tab = store.tabs[id], let url = tab.url, History.remembers(url), ids.count > 1 || !known.contains(url)
            else {
                return nil
            }
            return Bookmark(tab.displayTitle, url: url)
        }
        guard !new.isEmpty else { return notify(Notice(text: say("Already in Bookmarks"))) }
        let group = ids.first.flatMap { store.tabs[$0]?.groupID }.flatMap { store.tabs[group: $0]?.name } ?? ""
        let items = new.count == 1 ? new : [Bookmark(folder: group.isEmpty ? say("\(new.count) tabs") : group, new)]
        space.library.shelf.change { $0.insert(items) }
        notify(
            Notice(
                text: say(new.count, "Bookmarked", "Bookmarked \(new.count) pages"),
                action: (say("Edit"), { [weak self] in self?.showLibrary(.bookmark(items[0].id)) })))
    }

    // MARK: Permissions

    /// The question for the page in view. Others wait until their tab is looked at.
    var question: SiteQuestion? {
        guard view == .page else { return nil }
        let panes = store.idsInView
        // The page the person uses comes first.
        return questions.first { $0.tab == store.activeID } ?? questions.first { panes.contains($0.tab) }
    }

    func ask(_ tab: TabID, _ kinds: [SitePermission], _ site: String) async -> Bool? {
        let page = store.models[tab]?.page?.engine
        var devices: QuestionDevices?
        if kinds.contains(.camera) || kinds.contains(.microphone), page is any PageDeviceChanger,
            let all = await space.engine.devices()
        {
            devices = QuestionDevices(kinds, all, chosen: space.sites.rules.devices[site] ?? [:])
        }
        // Its tab can be gone by now.
        guard store.models[tab] != nil, !Task.isCancelled else { return nil }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                let question = SiteQuestion(
                    id: id, tab: tab, kinds: kinds, site: site,
                    isKeptByEngine: page.map { space.engine.engine(of: $0).keepsPermissions } ?? true, devices: devices
                ) { done.resume(returning: $0) }
                withAnimation(motion.morph(.entry)) { questions.append(question) }
                announce(question.text)
            }
        } onCancel: {
            Task { @MainActor in self.withdraw(id) }
        }
    }

    /// The page went elsewhere, so it must not stand over the next site. That is no answer to remember.
    private func withdraw(_ id: UUID) {
        guard let index = questions.firstIndex(where: { $0.id == id }) else { return }
        let question = questions[index]
        question.devices?.preview.stop()
        withAnimation(motion.morph(.entry)) { _ = questions.remove(at: index) }
        question.answer(nil)
    }

    /// Remembered for the site, and can be changed in Settings. A private window forgets it.
    func answer(_ question: SiteQuestion, _ isAllowed: Bool) {
        guard let index = questions.firstIndex(where: { $0.id == question.id }) else { return }
        question.devices?.preview.stop()
        if isAllowed, let devices = question.devices {
            for (kind, device) in devices.changes { space.sites.choose(device, kind, for: question.site) }
        }
        space.sites.remember(isAllowed, question.kinds, for: question.site, byEngine: question.isKeptByEngine)
        withAnimation(motion.morph(.entry)) { _ = questions.remove(at: index) }
        question.answer(isAllowed)
    }

    /// Its tab is gone. That is no answer to remember.
    func endQuestions(of tab: TabID) {
        let mine = questions.filter { $0.tab == tab }
        questions.removeAll { $0.tab == tab }
        for question in mine { question.answer(nil) }
        let shares = shareQuestions.filter { $0.tab == tab }
        shareQuestions.removeAll { $0.tab == tab }
        for asked in shares { asked.question.answer(.no) }
    }

    // MARK: Sleeping

    func canSleep(_ id: TabID) -> Bool { store.mayRest(id) }

    /// The selected tabs. Without a selection the tab in view would sleep, and then the one before it comes into view.
    var sleepable: [TabID] {
        let chosen = chosenTabs.filter { store.models[$0]?.page != nil && store.models[$0]?.place.view == .page }
        return store.tabs.tabs.count > chosen.count ? chosen : []
    }

    func sleep(_ ids: [TabID]) {
        let inView = store.tabs.split(of: store.tabs.activeID)?.panes ?? [store.tabs.activeID].compactMap { $0 }
        if ids.contains(where: inView.contains) {
            let next =
                store.recentIDs.first { !ids.contains($0) && !inView.contains($0) && store.tabs[$0] != nil }
                ?? store.tabs.tabs.first { !ids.contains($0.id) && !inView.contains($0.id) }?.id
            guard let next else { return }
            store.select(next, from: .keyboard)
        }
        Task {
            let result = await store.sleep(ids)
            let left = ids.count - result.count
            guard result.count > 0 else {
                return notify(Notice(text: say("Still in use: it plays, records or holds text you typed")))
            }
            let count = result.count
            var text =
                result.memory > 0
                ? say(count, "1 tab sleeps, \(result.memory.bytes) freed", "\(count) tabs sleep, \(result.memory.bytes) freed")
                : say(count, "1 tab sleeps", "\(count) tabs sleep")
            if left > 0 { text += ". " + say(left, "1 is still in use", "\(left) are still in use") }
            notify(Notice(text: text))
        }
    }

    // MARK: Data of sites

    func clearSiteData() {
        guard let page, let host = page.url?.host()?.lowercased() else { return }
        Task {
            let reach = await space.engine.reach(ofSite: host)
            let alert = NSAlert()
            alert.messageText = say("Clear the data of \(reach ?? page.url?.siteName ?? host)?")
            alert.informativeText =
                reach.map { say("You will be signed out of \($0). History and bookmarks stay.") }
                ?? say("You will be signed out of every part of this site. History and bookmarks stay.")
            alert.addButton(withTitle: say("Clear"))
            alert.addButton(withTitle: say("Cancel"))
            let window = (stage as? NSView)?.window
            let answer = if let window { await alert.beginSheetModal(for: window) } else { alert.runModal() }
            guard answer == .alertFirstButtonReturn else { return }
            await space.engine.clearData(ofSite: host)
            page.engine.reload()
            notify(Notice(text: say("Cleared")))
        }
    }

    // MARK: A page that hangs

    /// Said for the page in view, for as long as it does not answer.
    func pageMayHang() {
        guard let page = store.activePage, page.isHanging else {
            if notice?.kind == "hanging" { closeNotice() }
            return
        }
        guard notice?.kind != "hanging" else { return }
        notify(
            Notice(
                text: say("\(page.displayTitle) does not answer"), kind: "hanging", lasts: .infinity,
                action: (say("Stop Page"), { page.engine.end() }), other: (say("Wait"), { page.engine.waitLonger() })))
    }

    // MARK: Downloads

    /// The answer itself is given in the list, where the warning can be read.
    func downloadAsks() {
        guard windows == nil || windows?.front === self, let download = space.downloads.list.held.first else { return }
        notify(
            Notice(
                text: say("\(download.name) was held back"), lasts: 12,
                action: (say("Look"), { [weak self] in self?.showLibrary(.downloads) })))
    }

    func downloadEnded() {
        guard windows == nil || windows?.front === self, let download = space.downloads.last else { return }
        switch download.state {
        case .done:
            notify(
                Notice(
                    text: say("\(download.name) is here"), action: (say("Show"), { [space] in space.downloads.show(download) })))
        case .failed: notify(Notice(text: say("\(download.name) could not be downloaded")))
        case .running, .cancelled: break
        }
    }
}
