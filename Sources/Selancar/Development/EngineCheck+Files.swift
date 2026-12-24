import AppKit
import SelancarCore
import SelancarEngine

/// Files from the web: their way into our list, stopping and going on, and one that can do harm.
extension EngineCheck {
    private var center: DownloadCenter { store.space.downloads }
    private var newest: Download? { center.list.all.first }

    func files() async {
        // The home of this check is made up. A file must never land in the real one.
        guard DownloadCenter.folder.resolvingSymlinksInPath().path.contains("/T/") else {
            return check("files go to a folder of this check", false, DownloadCenter.folder.path)
        }
        await show("files")
        await small()
        await waiting()
        await stopping()
        await breakingOff()
        // The system's engine looks at no file. macOS does when it is opened.
        if store.space.engine.hasMemorySaver { await held() }
    }

    /// As a site does it by itself, without a click of the person.
    private func fetch(_ name: String) async {
        let script =
            "const a = document.createElement('a'); a.href = '/file/' + name; document.body.append(a); a.click(); return ''"
        let before = center.list.all.count
        _ = try? await (page.engine as? any PageActions)?.run(script, ["name": name])
        _ = await wait(5) { self.center.list.all.count > before || self.shell.question != nil }
        // Chromium asks once when a site sends more than one by itself.
        guard let question = shell.question, question.kinds == [.downloads] else { return }
        check("a site asks before it sends more files by itself", center.list.all.count == before)
        shell.answer(question, true)
        _ = await wait(5) { self.center.list.all.count > before }
    }

    private func isThere(_ file: URL?) -> Bool { file.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    private func leftovers() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: DownloadCenter.folder.path)) ?? []
        return names.filter { $0.hasSuffix(".crdownload") || $0.contains("Unconfirmed") }
    }

    private func small() async {
        await fetch("tides.txt")
        let isDone = await wait { self.newest?.state == .done }
        check(
            "a file arrives in the list and in its folder",
            isDone && newest?.name == "tides.txt" && newest?.received == 2_000 && isThere(newest?.file),
            "\(newest?.name ?? "none"), \(newest?.detail ?? "")")
        let mark = newest?.file.flatMap { try? $0.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties }
        check("and macOS looks at it before it is opened", mark != nil)
        await fetch("tides.txt")
        let isSecond = await wait { self.newest?.state == .done && self.center.list.all.count > 1 }
        let files = center.list.all.prefix(2).compactMap(\.file)
        check(
            "a second one with this name gets another", isSecond && Set(files).count == 2 && files.allSatisfy(isThere),
            files.map(\.lastPathComponent).joined(separator: ", "))
    }

    private func waiting() async {
        await fetch("slow.bin")
        guard let id = newest?.id, center.canPause(id) else {
            // Selancar would ask before it ends in the middle of one.
            return check("a longer file arrives", await wait(15) { self.newest?.state == .done }, newest?.detail ?? "")
        }
        let hasBegun = await wait(5) { (self.newest?.received ?? 0) > 0 }
        center.pause(id)
        let isPaused = await wait(3) { self.newest?.isPaused == true }
        await pause(0.6)
        let amount = newest?.received ?? 0
        await pause(1.2)
        check(
            "a download waits", hasBegun && isPaused && newest?.received == amount && amount < 4_000_000,
            "\(amount), then \(newest?.received ?? 0)")
        center.resume(id)
        let isDone = await wait(15) { self.newest?.state == .done }
        check("and goes on to its end", isDone && newest?.received == 4_000_000, newest?.detail ?? "")
    }

    private func stopping() async {
        await fetch("slow.bin")
        _ = await wait(5) { (self.newest?.received ?? 0) > 0 }
        guard let entry = newest else { return check("a download can be stopped", false) }
        center.cancel(entry.id)
        let isGone = await wait(5) { !self.isThere(self.newest?.file) && self.leftovers().isEmpty }
        check(
            "a download can be stopped, and nothing of it stays", isGone && newest?.state == .cancelled,
            leftovers().joined(separator: ", "))
    }

    private func breakingOff() async {
        await fetch("broken.bin")
        let hasFailed = await wait(10) { if case .failed = self.newest?.state { true } else { false } }
        check("one that breaks off says why", hasFailed && !(newest?.detail.isEmpty ?? true), newest?.detail ?? "none")
        if let entry = newest { center.remove([entry.id]) }
        check("and leaves nothing behind", await wait(5) { self.leftovers().isEmpty }, leftovers().joined(separator: ", "))
    }

    private func held() async {
        for keeps in [false, true] {
            await fetch("tool.command")
            let isHeld = await wait { self.newest?.danger != nil }
            await pause(1)
            guard isHeld, let entry = newest else {
                return check("a file that can change the Mac is held back", false, newest?.detail ?? "none")
            }
            check(
                "a file that can change the Mac is held back", entry.isRunning && !isThere(entry.file),
                "\(entry.danger.map(\.rawValue) ?? "")")
            if keeps { center.keep(entry.id) } else { center.cancel(entry.id) }
            if keeps {
                check(
                    "after a yes it is there", await wait { self.newest?.state == .done && self.isThere(self.newest?.file) },
                    newest?.detail ?? "")
            } else {
                let isGone = await wait(5) { self.leftovers().isEmpty }
                check("after a no nothing of it stays", isGone && !isThere(entry.file) && newest?.state == .cancelled)
            }
        }
    }
}
