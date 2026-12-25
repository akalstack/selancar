import SelancarCore
import SelancarEngine
import SwiftUI
import UniformTypeIdentifiers

/// A picture of a page, or of a part of it. It becomes a file and goes nowhere else.
extension ShellModel {
    func beginPicture() {
        guard let page = store.activePage, let id = store.activeID, page.trouble == nil else { return }
        labels.hide()
        page.choosesPicture = true
        store.activatePane(id)
        announce(say("Drag over a part of the page, or press Return for what you see"))
    }

    /// - Parameter part: In the page's own points. Nil for all that is in view.
    func takePicture(of page: PageModel, part: CGRect?, in size: CGSize) {
        page.choosesPicture = false
        // Developer tools can stand beside the page, and are in no picture of it.
        let place = page.engine.contentPlace, isAll = place.isEmpty || place.size == size
        let part = isAll ? part : part.map { $0.intersection(place).offsetBy(dx: -place.minX, dy: -place.minY) }
        guard part?.isEmpty != true else { return }
        Task { keep(await page.engine.snapshot().flatMap { PagePicture.cut($0, part, of: isAll ? size : place.size) }, of: page) }
    }

    func takeWholePicture(of page: PageModel) {
        page.choosesPicture = false
        Task { keep(await page.engine.wholePicture(), of: page) }
    }

    private func keep(_ picture: CGImage?, of page: PageModel) {
        guard let picture, let data = PagePicture.png(picture) else {
            return notify(Notice(text: say("This page could not be drawn"), kind: "picture"))
        }
        let name = PagePicture.name(of: page.url?.siteName ?? page.title, at: .now)
        guard let place = PagePicture.place(for: name, asks: DownloadCenter.asksWhere) else { return }
        do { try data.write(to: place, options: .withoutOverwriting) } catch {
            return notify(Notice(text: say("The picture could not be saved"), kind: "picture"))
        }
        let copy = {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setData(data, forType: .png)
        }
        notify(
            Notice(
                text: say("Picture saved"), kind: "picture",
                action: (say("Show"), { NSWorkspace.shared.activateFileViewerSelecting([place]) }), other: (say("Copy"), copy)))
    }

    // MARK: Sharing

    /// The Mac's own menu, below the address.
    func share() {
        guard let url = store.activePage?.url, let view = windows?.windows.first(where: { $0.shell === self })?.window.contentView
        else { return }
        var place = layout(in: view.bounds.size).addressBar
        if !view.isFlipped { place.origin.y = view.bounds.height - place.maxY }
        NSSharingServicePicker(items: [url]).show(relativeTo: place, of: view, preferredEdge: view.isFlipped ? .maxY : .minY)
    }
}

enum PagePicture {
    static func cut(_ picture: CGImage, _ part: CGRect?, of size: CGSize) -> CGImage? {
        guard let part, size.width > 0, size.height > 0 else { return picture }
        let x = CGFloat(picture.width) / size.width, y = CGFloat(picture.height) / size.height
        let pixels = CGRect(x: part.minX * x, y: part.minY * y, width: part.width * x, height: part.height * y).integral
        return picture.cropping(to: pixels)
    }

    static func png(_ picture: CGImage) -> Data? {
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, picture, nil)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }

    static func name(of page: String, at time: Date) -> String {
        let clean = page.map { "/:\\".contains($0) || $0.isNewline ? "-" : $0 }
        let day = time.formatted(.iso8601.year().month().day().timeZone(separator: .omitted))
        let clock = time.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute().second()).replacing(":", with: ".")
        return "\(String(clean).prefix(60)) \(day.prefix(10)) \(clock)"
    }

    /// Nil when the person changed their mind.
    @MainActor static func place(for name: String, asks: Bool) -> URL? {
        if asks {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "\(name).png"
            panel.allowedContentTypes = [.png]
            panel.directoryURL = DownloadCenter.folder
            guard panel.runModal() == .OK, let place = panel.url else { return nil }
            // The person was asked about this by the panel.
            try? FileManager.default.removeItem(at: place)
            return place
        }
        var place = DownloadCenter.folder.appending(path: "\(name).png"), number = 2
        while FileManager.default.fileExists(atPath: place.path) {
            place = DownloadCenter.folder.appending(path: "\(name) \(number).png")
            number += 1
        }
        return place
    }
}

/// Over the page while a part of it is chosen.
struct PicturePart: View {
    let shell: ShellModel
    let page: PageModel
    @State private var part: CGRect?
    @FocusState private var hasKeys: Bool

    var body: some View {
        GeometryReader { area in
            let size = area.size
            ZStack(alignment: .top) {
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: size))
                    if let part { path.addRect(part) }
                }
                .fill(Color.black.opacity(0.35), style: FillStyle(eoFill: true))
                if let part {
                    Rectangle().strokeBorder(Theme.accent, lineWidth: 1).frame(width: part.width, height: part.height)
                        .position(x: part.midX, y: part.midY)
                }
                if part == nil { choices(size).padding(.top, 16) }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 3)
                    .onChanged { part = Self.part($0.startLocation, $0.location, in: size) }
                    .onEnded { _ in
                        let chosen = part
                        part = nil
                        // A slip of the hand is no part.
                        if let chosen, chosen.width > 8, chosen.height > 8 { shell.takePicture(of: page, part: chosen, in: size) }
                    }
            )
            .focusable().focusEffectDisabled().focused($hasKeys)
            .onKeyPress(.return) {
                shell.takePicture(of: page, part: nil, in: size)
                return .handled
            }
            .onExitCommand { end() }
            .onAppear { hasKeys = true }
        }
        .background(Crosshair())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(say("Take a picture of the page"))
    }

    private func choices(_ size: CGSize) -> some View {
        HStack(spacing: 8) {
            Text(say("Drag over a part, or take")).words(13).foregroundStyle(Theme.ink).lineLimit(1)
            Button(say("What You See")) { shell.takePicture(of: page, part: nil, in: size) }.buttonStyle(.quiet)
            Button(say("The Whole Page")) { shell.takeWholePicture(of: page) }.buttonStyle(.quiet)
            IconButton(symbol: "xmark", label: say("Cancel"), iconSize: 11) { end() }
        }
        .padding(.leading, 14).padding(.trailing, 6).frame(height: 44)
        .background(FloatingPanel(shape: Rounded(Theme.cardRadius)))
        .fixedSize()
    }

    private func end() {
        page.choosesPicture = false
        shell.focusForView()
    }

    static func part(_ a: CGPoint, _ b: CGPoint, in size: CGSize) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
            .intersection(CGRect(origin: .zero, size: size))
    }
}

/// The pointer that marks a part.
private struct Crosshair: NSViewRepresentable {
    final class Area: NSView, ShapesPointer {
        var pointerShape: (area: CGRect, cursor: NSCursor)? { (bounds, .crosshair) }
        override func resetCursorRects() { addPointerShape() }
    }
    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) {}
}
