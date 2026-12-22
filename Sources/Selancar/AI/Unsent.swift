import Foundation
import SelancarCore

/// What waits in the inputs, for the next start. Pictures and long texts are copied into a folder of their own, and the
/// copies go away with the message.
enum Unsent {
    private nonisolated static let queue = DispatchQueue(label: "selancar.unsent", qos: .utility)
    private static var folder: URL { AppFolders.root.appending(path: "unsent") }
    /// Copies that are on the disk already.
    private static var kept: Set<UUID> = []

    static func saved(_ model: TabModel, chat: String?) -> SavedInput? {
        let input = model.input
        let files = input.drafts.map { draft in
            let path: String? = if case .file(let url) = draft.content { url.path } else { nil }
            return SavedInput.File(id: draft.id, name: draft.name, mime: draft.mime, size: draft.size, path: path)
        }
        let hasMessage = !input.text.isEmpty || !files.isEmpty || !input.sharedTabs.isEmpty
        let saved = SavedInput(tabs: input.sharedTabs, files: files, chat: hasMessage ? chat ?? input.returnsTo : nil)
        return saved.isEmpty ? nil : saved
    }

    /// Writes what is new, and removes what no input holds any more.
    static func keep(_ drafts: [Draft]) {
        let own = drafts.filter { if case .file = $0.content { false } else { true } }
        let ids = Set(own.map(\.id))
        guard ids != kept else { return }
        let new = own.filter { !kept.contains($0.id) }, folder = folder
        kept = ids
        queue.async {
            let files = FileManager.default
            try? files.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            for draft in new {
                let data: Data? =
                    switch draft.content {
                    case .picture(let data): data
                    case .text(let text): Data(text.utf8)
                    case .file: nil
                    }
                try? data?.write(to: folder.appending(path: draft.id.uuidString), options: .atomic)
            }
            let names = Set(ids.map(\.uuidString))
            for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where !names.contains(name) {
                try? files.removeItem(at: folder.appending(path: name))
            }
        }
    }

    /// Everything is on the disk when this returns.
    static func flush() async { await withCheckedContinuation { done in queue.async { done.resume() } } }

    static func drafts(of saved: SavedInput) async -> [Draft] {
        let folder = folder
        var drafts: [Draft] = []
        for file in saved.files {
            if let path = file.path {
                // It may have been moved or changed since.
                if let draft = await Attachments.draft(of: URL(filePath: path)) { drafts.append(draft) }
            } else if let data = await read(folder.appending(path: file.id.uuidString)) {
                let content: Draft.Content =
                    file.mime.hasPrefix("image/") ? .picture(data) : .text(String(decoding: data, as: UTF8.self))
                drafts.append(Draft(id: file.id, name: file.name, content: content, size: file.size, mime: file.mime))
            }
        }
        kept.formUnion(drafts.filter { draft in saved.files.contains { $0.id == draft.id } }.map(\.id))
        return drafts
    }

    @concurrent private nonisolated static func read(_ url: URL) async -> Data? { try? Data(contentsOf: url) }
}
