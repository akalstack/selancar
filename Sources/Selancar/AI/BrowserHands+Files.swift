import AppKit
import PDFKit
import SelancarAI
import SelancarCore
import SelancarEngine

/// Files in Downloads, and what is wrong with a page.
extension BrowserHands {
    // MARK: Saving

    func save(_ name: String, _ format: FileFormat, _ text: String, for chat: String) async throws -> Outcome {
        let data: Data?
        switch format {
        case .markdown, .csv: data = Data(text.utf8)
        case .pdf: data = PaperPrint.pdf(of: text)
        }
        guard let data else { throw BrowserError.NotPossible(reason: "This could not be made into a PDF.") }
        let downloads = try place(of: chat).space.downloads
        guard let saved = await downloads.keep(data, as: name) else {
            throw BrowserError.NotPossible(reason: "The Downloads folder cannot be written to.")
        }
        ownFiles[chat, default: []].insert(saved.name)
        return Outcome(
            undo: keepUndo { [weak downloads] in
                guard let file = saved.file, (try? Data(contentsOf: file)) == data,
                    Self.discard(file)
                else { return false }
                downloads?.remove([saved.id])
                return true
            }, note: "It is saved as \(saved.name).")
    }

    /// Into the Trash, so it can still be found. Tests leave nothing there.
    private static func discard(_ file: URL) -> Bool {
        if AppFolders.usesScratch { return (try? FileManager.default.removeItem(at: file)) != nil }
        return (try? FileManager.default.trashItem(at: file, resultingItemURL: nil)) != nil
    }

    // MARK: Reading

    private var downloads: [DownloadCenter] {
        host.shells.map(\.space.downloads).reduce(into: []) { all, one in
            if !all.contains(where: { $0 === one }) { all.append(one) }
        }
    }

    /// Only what is in the list of downloads, never any other file.
    func download(named name: String) -> Download? {
        downloads.lazy.flatMap(\.list.all).first { $0.state == .done && $0.file != nil && $0.name == name }
    }

    func isOwn(_ file: Download, of chat: String) -> Bool { ownFiles[chat]?.contains(file.name) == true }

    func readDownload(_ name: String) async throws -> Outcome {
        guard let file = download(named: name)?.file else { throw BrowserError.NotFound(what: "that file in the downloads") }
        guard let text = await FileText.read(file) else {
            throw BrowserError.NotPossible(reason: "Only PDFs, tables as CSV and plain texts can be read.")
        }
        guard !PasswordFile.isOne(text) else {
            throw BrowserError.NotPossible(reason: "This file seems to hold passwords, so only the person can read it.")
        }
        return Outcome(page: [.text(text: text)])
    }

    // MARK: What is wrong

    func problems(_ tab: TabID, _ expected: Facts, _ chat: String) async throws -> Outcome {
        try mayLook(tab)
        if let failure = host.model(tab)?.page?.engine.state.failure {
            let problem = PageProblem(failure)
            return Outcome(found: [Found(title: problem.title, key: problem.what, detail: problem.advice)])
        }
        let (page, watch) = try await enter(tab, chat)
        let found = await PageProblem.all(of: page)
        var outcome = try await outcome(tab, watch)
        try compare(expected, outcome.tab?.url ?? "")
        outcome.found = found.map { Found(title: $0.title, key: $0.what, detail: $0.advice) }
        return outcome
    }
}

/// The words of a file: a PDF, a table or a plain text.
nonisolated enum FileText {
    static let longest = 20_000_000

    @concurrent static func read(_ file: URL) async -> String? {
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), size.isRegularFile == true,
            size.fileSize ?? 0 <= longest * 5
        else { return nil }
        if file.pathExtension.lowercased() == "pdf" {
            guard let document = PDFDocument(url: file), !document.isLocked else { return nil }
            return (0..<min(document.pageCount, 500)).compactMap { index in
                document.page(at: index)?.string.map { "Page \(index + 1)\n\($0)" }
            }.joined(separator: "\n\n")
        }
        guard size.fileSize ?? 0 <= longest, let data = try? Data(contentsOf: file), !data.prefix(8_000).contains(0) else {
            return nil
        }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }
}

/// Markdown as pages of paper.
enum PaperPrint {
    static func pdf(of markdown: String) -> Data? {
        let size = CGSize(width: 595, height: 842), margin: CGFloat = 56
        let storage = NSTextStorage(attributedString: text(markdown)), layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: size)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else {
            return nil
        }
        let area = CGSize(width: size.width - margin * 2, height: size.height - margin * 2)
        for _ in 0..<2_000 {
            let container = NSTextContainer(size: area)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            let glyphs = layout.glyphRange(for: container)
            guard glyphs.length > 0 else { break }
            context.beginPDFPage(nil)
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            let before = NSGraphicsContext.current
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            layout.drawBackground(forGlyphRange: glyphs, at: CGPoint(x: margin, y: margin))
            layout.drawGlyphs(forGlyphRange: glyphs, at: CGPoint(x: margin, y: margin))
            NSGraphicsContext.current = before
            context.endPDFPage()
            if NSMaxRange(glyphs) >= layout.numberOfGlyphs { break }
        }
        context.closePDF()
        return data as Data
    }

    /// Headings, lists, tables as lines, and bold and links inside of them.
    private static func text(_ markdown: String) -> NSAttributedString {
        let all = NSMutableAttributedString()
        for line in markdown.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("|"), trimmed.allSatisfy({ "|-: ".contains($0) }) { continue }
            let level = trimmed.prefix { $0 == "#" }.count
            let isHeading = (1...6).contains(level) && trimmed.dropFirst(level).first == " "
            var words = isHeading ? String(trimmed.dropFirst(level + 1)) : line
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") { words = "•  " + trimmed.dropFirst(2) }
            if trimmed.hasPrefix("|") {
                words = trimmed.trimmingCharacters(in: ["|"]).replacing("\\|", with: "\u{1}").split(
                    separator: "|", omittingEmptySubsequences: false
                ).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "   ·   ").replacing("\u{1}", with: "|")
            }
            let size: CGFloat = isHeading ? [20, 16, 14][min(level, 3) - 1] : 11
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = isHeading ? 6 : 4
            style.paragraphSpacingBefore = isHeading ? 8 : 0
            style.lineSpacing = 2
            let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            let rich = (try? AttributedString(markdown: words, options: options)) ?? AttributedString(words)
            for run in rich.runs {
                let isStrong = isHeading || run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true
                var attributes: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: size, weight: isStrong ? .semibold : .regular),
                    .foregroundColor: NSColor.black, .paragraphStyle: style,
                ]
                if let link = run.link { attributes[.link] = link }
                all.append(NSAttributedString(string: String(rich[run.range].characters), attributes: attributes))
            }
            all.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: size)]))
        }
        return all
    }
}
