import AppKit
import PDFKit
import SelancarCore
import SwiftUI

/// A look at a file, a picture or a text before it is sent. Only what is on this Mac, and nothing in it runs.
struct DraftPreview: View {
    private enum Look {
        case picture(NSImage)
        case text(String)
        case pages(PDFDocument)
        case nothing
    }

    let draft: Draft
    @State private var look: Look?
    /// More than anybody reads in a small window.
    private nonisolated static let longest = 60_000

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                switch look {
                case nil: Color.clear.frame(width: 320, height: 200)
                case .picture(let image):
                    let size = Self.fit(image.size, in: CGSize(width: 440, height: 360))
                    Image(nsImage: image).resizable().interpolation(.high).frame(width: size.width, height: size.height)
                case .text(let text):
                    ScrollView {
                        Text(text.isEmpty ? "Empty" : text).font(.system(size: 12, design: .monospaced)).foregroundStyle(
                            Theme.ink
                        )
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14)
                    }
                    .frame(
                        width: 440, height: min(340, max(80, CGFloat(text.utf8.count { $0 == 10 } + text.count / 60) * 15 + 44)))
                case .pages(let document): PDFPages(document: document).frame(width: 440, height: 420)
                case .nothing:
                    Text(draft.problem ?? "There is no preview for this kind of file").font(.system(size: 12))
                        .foregroundStyle(Theme.quiet).frame(width: 300, height: 80)
                }
            }
            Rectangle().fill(Theme.hairline).frame(height: 1)
            HStack(spacing: 10) {
                Text(draft.name).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                Text(Int64(draft.size).formatted(.byteCount(style: .file))).font(.system(size: 11)).foregroundStyle(Theme.quiet)
                    .fixedSize()
            }
            .padding(.horizontal, 14).frame(height: 38)
        }
        .frame(minWidth: 260)
        .fixedSize()
        .presentationBackground(Theme.panel)
        .task { look = await Self.read(draft) }
        .accessibilityLabel("Preview of \(draft.name)")
    }

    private static func fit(_ size: CGSize, in room: CGSize) -> CGSize {
        let scale = min(1, room.width / max(size.width, 1), room.height / max(size.height, 1))
        return CGSize(width: max(1, size.width * scale), height: max(1, size.height * scale))
    }

    private static func read(_ draft: Draft) async -> Look {
        if draft.isPicture { return await Picture.large(draft.content).map(Look.picture) ?? .nothing }
        if case .text(let text) = draft.content { return .text(String(text.prefix(longest))) }
        guard draft.problem == nil, case .file(let url) = draft.content else { return .nothing }
        if draft.mime == "application/pdf" { return PDFDocument(url: url).map(Look.pages) ?? .nothing }
        return await beginning(of: url).map(Look.text) ?? .nothing
    }

    @concurrent private nonisolated static func beginning(of url: URL) async -> String? {
        guard let file = try? FileHandle(forReadingFrom: url), let data = try? file.read(upToCount: longest) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}

private struct PDFPages: NSViewRepresentable {
    let document: PDFDocument

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = document
        view.autoScales = true
        view.displaysPageBreaks = true
        view.backgroundColor = .clear
        return view
    }
    func updateNSView(_ view: PDFView, context: Context) {}
}

/// How the tab looks right now, when it is awake.
struct TabPreview: View {
    let shell: ShellModel
    let tab: BrowserTab
    @State private var picture: CGImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let picture {
                Image(decorative: picture, scale: 1).resizable().interpolation(.high)
                    .aspectRatio(CGFloat(picture.width) / CGFloat(max(picture.height, 1)), contentMode: .fit)
                    .frame(width: 320)
                Rectangle().fill(Theme.hairline).frame(height: 1)
            }
            HStack(spacing: 10) {
                TabIcon(shell: shell, id: tab.id, name: tab.url?.siteName ?? tab.title, size: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(tab.displayTitle).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink)
                    Text(tab.url?.shortAddress ?? "").font(.system(size: 11)).foregroundStyle(Theme.quiet)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).frame(width: 320, height: 50)
        }
        .presentationBackground(Theme.panel)
        .task {
            guard let page = shell.store.models[tab.id]?.page, !page.isAsleep, let image = await page.engine.snapshot() else {
                return
            }
            picture = await Picture.shrink(image, width: 640)
        }
    }
}
