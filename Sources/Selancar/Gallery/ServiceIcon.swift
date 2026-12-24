import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// The icon of a service, wherever it stands: the Gallery, a list, a label, a card or a step. Its own icon comes with the
/// app, unchanged and in its own colors. Nothing is loaded to show it.
struct ServiceIcon: View {
    let mark: ServiceMark
    let size: CGFloat
    /// The picture of a connector that sent one.
    var picture: NSImage?
    /// A light tile behind it, where it stands large.
    var hasTile = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let image = image
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit().padding(hasTile ? size * 0.2 : 0)
            } else {
                Text(letter).font(.system(size: size * (hasTile ? 0.42 : 0.55), weight: .semibold, design: .rounded))
                    .foregroundStyle(hasTile ? Theme.ink : Theme.accent)
            }
        }
        .frame(width: size, height: size)
        .background {
            let shape = RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            if hasTile {
                shape.fill(Theme.serviceTile).strokeBorder(Theme.hairline)
            } else if image == nil {
                shape.fill(Theme.accent.opacity(0.13))
            }
        }
        .accessibilityHidden(true)
    }

    private var letter: String { if case .letter(let name) = mark { name.siteLetter } else { "?" } }

    private var image: NSImage? {
        switch mark {
        case .service(let name): Self.image(name, isDark: scheme == .dark)
        case .own: picture
        case .letter: nil
        }
    }

    private static var images: [String: NSImage] = [:]

    /// A black icon has a version for dark surfaces.
    static func image(_ name: String, isDark: Bool) -> NSImage? {
        if isDark, let image = file(name + "-dark") { return image }
        return file(name)
    }

    private static func file(_ name: String) -> NSImage? {
        if let image = images[name] { return image }
        let brought = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "Services")
        // In tests there is no app around the code.
        let place = brought ?? URL(filePath: #filePath).appending(path: "../../../../Resources/Services/\(name).svg").standardized
        images[name] = NSImage(contentsOf: place)
        return images[name]
    }
}

/// The icon of a skill: the service it works on, or a symbol for what it does.
struct SkillIcon: View {
    let sites: [String]
    /// The id in the Gallery, for its own symbol.
    var id = ""
    let size: CGFloat
    var color: ThemeColor = Theme.quiet

    var body: some View {
        if let service = ServiceMark.service(ofSites: sites) {
            ServiceIcon(mark: .service(service), size: size)
        } else {
            Image(systemName: ServiceMark.symbol(ofSkill: id, hasSites: !sites.isEmpty))
                .font(.system(size: size * 0.78, weight: .medium)).foregroundStyle(color)
                .frame(width: size, height: size).accessibilityHidden(true)
        }
    }
}

/// Where a chat only kept the name of a skill, or a sentence with it.
struct NamedSkillIcon: View {
    let skills: Skills?
    let name: String
    let size: CGFloat
    var color: ThemeColor = Theme.quiet

    var body: some View {
        let skill = skills?.all.filter { name.contains($0.skill.title) }.max { $0.skill.title.count < $1.skill.title.count }
        SkillIcon(sites: skill?.skill.sites ?? [], id: skill?.galleryID ?? "", size: size, color: color)
    }
}

extension Skill {
    /// The id it has in the Gallery.
    var galleryID: String { if case .gallery(let id, _) = source { id } else { "" } }
}

/// A connector by its id, as small as a letter in a line.
struct ConnectorIcon: View {
    let connectors: Connectors?
    let id: String
    let size: CGFloat
    var hasTile = false

    var body: some View {
        if let connectors, let connector = connectors[id] {
            ServiceIcon(
                mark: connectors.mark(of: connector), size: size, picture: connectors.pictures[id], hasTile: hasTile)
        } else {
            Image(systemName: "powerplug").font(.system(size: size * 0.72, weight: .medium)).foregroundStyle(Theme.quiet)
                .frame(width: size, height: size).accessibilityHidden(true)
        }
    }
}

/// The pictures that connectors sent. Each was looked at first and drawn once, so nothing of what came is drawn again.
enum ConnectorPicture {
    static let size = 128

    private static func place(_ id: String, in folder: URL) -> URL {
        folder.appending(path: "ConnectorIcons", directoryHint: .isDirectory).appending(path: id + ".png")
    }

    static func read(_ id: String, in folder: URL) -> NSImage? { NSImage(contentsOf: place(id, in: folder)) }

    static func remove(_ id: String, in folder: URL) { try? FileManager.default.removeItem(at: place(id, in: folder)) }

    /// - Returns: Nil when it is refused.
    static func keep(_ data: Data, for id: String, in folder: URL) -> NSImage? {
        guard let drawn = draw(data) else { return nil }
        let place = place(id, in: folder)
        try? FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? drawn.write(to: place, options: .atomic)
        return NSImage(data: drawn)
    }

    static func draw(_ data: Data) -> Data? {
        guard SafePicture.kind(of: data) != nil, let image = NSImage(data: data), image.size.width > 0, image.size.height > 0,
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = context
        let side = CGFloat(size), scale = side / max(image.size.width, image.size.height)
        let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(
            in: CGRect(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2, width: drawn.width, height: drawn.height))
        return bitmap.representation(using: .png, properties: [:])
    }
}
