import AppKit
import SelancarAI
import UniformTypeIdentifiers

/// A file, a picture or a long text that waits in the input. The core makes its own copy when it is sent.
nonisolated struct Draft: Identifiable, Equatable {
    enum Content: Equatable {
        case file(URL)
        case picture(Data)
        case text(String)
    }

    var id = UUID()
    var name: String
    var content: Content
    var size: Int
    var mime: String
    /// Said on the card, before anything is sent.
    var problem: String?

    var isPicture: Bool { mime.hasPrefix("image/") }
}

enum Attachments {
    /// The core refuses more than this.
    nonisolated static let limit = 20 * 1024 * 1024
    /// Longer text becomes a card when it is pasted.
    static let longText = (lines: 40, characters: 4000)

    static func isLong(_ text: String) -> Bool {
        text.utf16.count > longText.characters || text.utf8.count { $0 == 10 } >= longText.lines
    }

    /// Kinds that every AI gets as text.
    nonisolated static func mime(of url: URL) -> String {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return "application/octet-stream" }
        if type.conforms(to: .image) || type.conforms(to: .pdf) { return type.preferredMIMEType ?? "application/octet-stream" }
        if type.conforms(to: .commaSeparatedText) { return "text/csv" }
        if type.conforms(to: .text) || type.conforms(to: .json) || type.conforms(to: .xml) { return "text/plain" }
        return type.preferredMIMEType ?? "application/octet-stream"
    }

    @concurrent nonisolated static func draft(of url: URL) async -> Draft? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey]) else { return nil }
        let size = values.fileSize ?? 0, mime = mime(of: url)
        var draft = Draft(name: url.lastPathComponent, content: .file(url), size: size, mime: mime)
        let isKnown = mime.hasPrefix("text/") || mime.hasPrefix("image/") || mime == "application/pdf"
        if values.isDirectory == true {
            draft.problem = say("Folders cannot be added")
        } else if size > limit {
            draft.problem = say("Too large. The limit is 20 MB")
        } else if !isKnown {
            // Code often has an ending the Mac does not know.
            let isText = (try? FileHandle(forReadingFrom: url).read(upToCount: 4096)).map { !$0.contains(0) } ?? false
            if isText { draft.mime = "text/plain" } else { draft.problem = say("AI cannot read this kind of file yet") }
        }
        return draft
    }

    static func draft(ofText text: String) -> Draft {
        let first = text.split(whereSeparator: \.isNewline).first.map { String($0.prefix(32)) } ?? say("Text")
        return Draft(name: first, content: .text(text), size: text.utf8.count, mime: "text/plain")
    }

    static func draft(ofPicture data: Data, name: String) -> Draft {
        Draft(name: name, content: .picture(data), size: data.count, mime: "image/png")
    }

    static func forCore(_ draft: Draft) -> NewAttachment {
        switch draft.content {
        case .file(let url): .fileAt(path: url.path, mime: draft.mime)
        case .picture(let data): .data(name: draft.name, mime: draft.mime, data: data)
        case .text(let text): .data(name: draft.name + ".txt", mime: draft.mime, data: Data(text.utf8))
        }
    }

    /// What is on the pasteboard, when that is not just text to type.
    static func drafts(from pasteboard: NSPasteboard) async -> [Draft] {
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !files.isEmpty {
            var drafts: [Draft] = []
            for file in files.prefix(20) { if let draft = await draft(of: file) { drafts.append(draft) } }
            return drafts
        }
        if let png = pasteboard.data(forType: .png) { return [draft(ofPicture: png, name: say("Picture.png"))] }
        if let tiff = pasteboard.data(forType: .tiff), let png = await png(from: tiff) {
            return [draft(ofPicture: png, name: say("Picture.png"))]
        }
        return []
    }

    @concurrent nonisolated private static func png(from tiff: Data) async -> Data? {
        NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }

    static func hasFiles(_ pasteboard: NSPasteboard) -> Bool {
        pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            || pasteboard.string(forType: .string) == nil && pasteboard.availableType(from: [.png, .tiff]) != nil
    }
}
