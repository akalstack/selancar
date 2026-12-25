import CoreImage
import CoreGraphics
import Foundation
import ImageIO
import SelancarCore
import UniformTypeIdentifiers

/// The pictures a person put on the new tab. Copies in the folder of the profile, in the size of a large screen, upright,
/// with their colors, and without the place and the camera they came from. The original is only read.
nonisolated struct OwnPictures: Sendable {
    let folder: URL

    enum Problem: Error, Equatable {
        case notAPicture, tooLarge, notSaved

        var words: String {
            switch self {
            case .notAPicture: say("This file can't be read as a picture.")
            case .tooLarge: say("This picture is too large. Up to 200 MB and 250 megapixels work.")
            case .notSaved: say("The picture couldn't be saved. The disk may be full.")
            }
        }
    }

    /// Ready to be drawn. What would make text hard to read is covered already.
    struct Ready: Sendable {
        let image: CGImage
        /// With the colors at the two ends of what is left.
        let placed: PlacedPicture
    }

    struct Added: Sendable {
        let picture: PlacedPicture
        /// What a theme could take from it.
        let colors: [Shade]
    }

    /// The longer side, in pixels. As wide as the largest built-in screen of a Mac.
    static let side = 3456
    static let figureSide = 900
    /// Below this it looks soft on a large window.
    static let small = 800

    @concurrent func add(_ original: URL, isFigure: Bool = false) async throws(Problem) -> Added {
        let isOpen = original.startAccessingSecurityScopedResource()
        defer { if isOpen { original.stopAccessingSecurityScopedResource() } }
        let size = (try? original.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= 200_000_000 else { throw .tooLarge }
        guard let source = CGImageSourceCreateWithURL(original as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { throw .notAPicture }
        return try add(source, isFigure: isFigure)
    }

    /// One that came in a theme, or that an AI made.
    @concurrent func add(_ data: Data, isFigure: Bool = false) async throws(Problem) -> Added {
        guard data.count <= 200_000_000 else { throw .tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { throw .notAPicture }
        return try add(source, isFigure: isFigure)
    }

    private func add(_ source: CGImageSource, isFigure: Bool) throws(Problem) -> Added {
        // Drawings and documents can hold more than a picture.
        guard let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }), type.conforms(to: .image),
            !type.conforms(to: .pdf), !type.conforms(to: .svg),
            let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int,
            width > 0, height > 0
        else { throw .notAPicture }
        guard width.multipliedReportingOverflow(by: height).partialValue <= 250_000_000, width < 65_536, height < 65_536
        else { throw .tooLarge }
        guard let picture = Self.read(source, side: isFigure ? Self.figureSide : Self.side) else { throw .notAPicture }
        return try add(picture, isFigure: isFigure)
    }

    /// Only the pixels and their color space are kept, so nothing else of the original can come along.
    func add(_ picture: CGImage, isFigure: Bool = false) throws(Problem) -> Added {
        let reading = PictureReading(pixels: Self.pixels(Self.small(picture)))
        let name = "\(UUID().uuidString).\(isFigure ? "png" : "jpg")", file = folder.appending(path: name)
        try write(picture, to: file, isFigure: isFigure)
        guard let placed = PlacedPicture(file: name, reading: reading) else { throw .notSaved }
        return Added(picture: placed, colors: reading.colors)
    }

    /// A drawing by an AI, after the narrow reader let it in.
    @concurrent func add(_ drawing: ThemeDrawing, for spot: ThemeWish.Spot) async throws(Problem) -> PlacedPicture {
        let size = ThemeWish.size(of: spot), isFigure = spot == .figure
        guard let picture = drawing.picture(width: size.width * 2, height: size.height * 2, fills: !isFigure, isClear: isFigure)
        else { throw .notAPicture }
        return try add(picture, isFigure: isFigure).picture
    }

    private func write(_ picture: CGImage, to file: URL, isFigure: Bool) throws(Problem) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let copy = Self.flat(picture, isFigure: isFigure),
            let target = CGImageDestinationCreateWithURL(
                file as CFURL, (isFigure ? UTType.png : .jpeg).identifier as CFString, 1, nil)
        else { throw .notSaved }
        CGImageDestinationAddImage(target, copy, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(target) else {
            try? FileManager.default.removeItem(at: file)
            throw .notSaved
        }
    }

    /// Enough to know its colors.
    private static func small(_ picture: CGImage) -> CGImage {
        let share = 512 / Double(max(picture.width, picture.height, 1))
        guard share < 1,
            let context = CGContext(
                data: nil, width: max(1, Int(Double(picture.width) * share)), height: max(1, Int(Double(picture.height) * share)),
                bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return picture }
        context.interpolationQuality = .medium
        context.draw(picture, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
        return context.makeImage() ?? picture
    }

    /// - Parameter size: The longer side, in pixels, at most.
    @concurrent func load(
        _ file: String, side size: Int, for palette: Palette, at place: PicturePlace, _ side: Side
    ) async -> Ready? {
        guard let source = CGImageSourceCreateWithURL(folder.appending(path: file) as CFURL, nil),
            let image = Self.read(source, side: size), let covered = Self.cover(image, with: Veils(palette, at: place, side)),
            let placed = PlacedPicture(file: file, reading: PictureReading(pixels: Self.pixels(Self.small(covered))))
        else { return nil }
        return Ready(image: covered, placed: placed)
    }

    @concurrent func figure(_ file: String) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(folder.appending(path: file) as CFURL, nil) else { return nil }
        return Self.read(source, side: Self.figureSide)
    }

    private static let graphics = CIContext(options: [.cacheIntermediates: false])
    /// Steps of each channel in the table. Between them the colors are mixed.
    private static let steps = 48

    /// Every color gets as much of the ground as it needs, by the graphics card. A large picture takes 25 ms.
    static func cover(_ picture: CGImage, with veils: Veils) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let filter = CIFilter(
                name: "CIColorCubeWithColorSpace",
                parameters: [
                    "inputCubeDimension": steps, "inputCubeData": veils.table(steps).withUnsafeBufferPointer { Data(buffer: $0) },
                    "inputColorSpace": space, kCIInputImageKey: CIImage(cgImage: picture),
                ]), let output = filter.outputImage
        else { return nil }
        return graphics.createCGImage(
            output, from: CGRect(x: 0, y: 0, width: picture.width, height: picture.height), format: .BGRA8, colorSpace: space)
    }

    @concurrent func colors(of picture: PlacedPicture) async -> [Shade] {
        guard let source = CGImageSourceCreateWithURL(folder.appending(path: picture.file) as CFURL, nil),
            let sample = Self.read(source, side: 512)
        else { return [] }
        return PictureReading(pixels: Self.pixels(sample)).colors
    }

    // MARK: Painted or drawn for the ready themes

    /// A copy lies beside the others and stays, so a look is whole without the app. The number goes up when a painting changes.
    static func name(_ scene: ThemeScene, _ place: PicturePlace, isDark: Bool) -> String {
        "scene-\(scene.painting(place, isDark: isDark))" + (scene.isPainted ? "-2.heic" : drawnEnding)
    }

    private static let drawnEnding = "-1.jpg"

    /// The ready theme that had this picture before it was painted. Its pictures were drawn from shapes then.
    static func scene(ofDrawn file: String) -> ThemeScene? {
        guard file.hasSuffix(drawnEnding) else { return nil }
        return ThemeScene.allCases.first { $0.isPainted && file.hasPrefix("scene-\($0.rawValue)-") }
    }

    /// The painting itself, as it comes with the app.
    static func painting(_ scene: ThemeScene, _ place: PicturePlace, isDark: Bool) -> URL {
        let name = scene.painting(place, isDark: isDark)
        // In tests there is no app around the code.
        return Bundle.main.url(forResource: name, withExtension: "heic", subdirectory: "Themes")
            ?? URL(filePath: #filePath).appending(path: "../../../../Resources/Themes/\(name).heic").standardized
    }

    @concurrent func ready(_ scene: ThemeScene) async throws(Problem) -> BrowserTheme {
        var pictures: [PicturePlace: ThemePicture] = [:]
        for place in ThemeScene.places {
            let light = try picture(scene, place, isDark: false), dark = try picture(scene, place, isDark: true)
            pictures[place] = ThemePicture(light, dark: dark)
        }
        return scene.theme(pictures)
    }

    private func picture(_ scene: ThemeScene, _ place: PicturePlace, isDark: Bool) throws(Problem) -> PlacedPicture {
        let name = Self.name(scene, place, isDark: isDark), file = folder.appending(path: name)
        if !scene.isPainted, !FileManager.default.fileExists(atPath: file.path) {
            guard let image = Self.drawn(scene, place, isDark: isDark, scale: 2) else { throw .notAPicture }
            try write(image, to: file, isFigure: false)
        }
        do {
            if !FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: Self.painting(scene, place, isDark: isDark), to: file)
            }
        } catch { throw .notSaved }
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let small = Self.read(source, side: 512),
            // A photo of a sky has more than one color, so where it lies matters less than that nothing is cut at the bottom.
            let picture = PlacedPicture(file: name, reading: PictureReading(pixels: Self.pixels(small)))
        else { throw .notAPicture }
        return picture
    }

    private static func drawn(_ scene: ThemeScene, _ place: PicturePlace, isDark: Bool, scale: Double) -> CGImage? {
        let size = ThemeScene.size(of: place)
        guard let drawing = scene.drawing(width: size.width, height: size.height, isDark: isDark) else { return nil }
        return try? ThemeDrawing(drawing).picture(width: Int(size.width * scale), height: Int(size.height * scale))
    }

    /// The pictures of a theme in small, for a list of themes.
    @concurrent func small(_ theme: BrowserTheme) async -> SmallPictures {
        var small = SmallPictures()
        let scene = ThemeScene.allCases.first { $0.theme().id == theme.id }
        for place in PicturePlace.allCases {
            small.opacity[place] = theme.look.picture(at: place)?.opacity(at: place) ?? place.usualOpacity
        }
        for isDark in [false, true] {
            func image(_ place: PicturePlace) -> CGImage? {
                if let scene, !scene.isPainted { return Self.drawn(scene, place, isDark: isDark, scale: 0.36) }
                let file =
                    scene.map { Self.painting($0, place, isDark: isDark) }
                    ?? theme.look.picture(at: place).map { folder.appending(path: $0[Side(isDark: isDark)].file) }
                guard let file, let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
                return Self.read(source, side: 600)
            }
            small.sidebar[isDark] = image(.sidebar)
            small.page[isDark] = image(.newTab)
        }
        return small
    }

    /// Ones that no look uses any more.
    func removeAll(but kept: Set<String>) {
        for file in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !kept.contains(file) {
            // Only what this wrote.
            guard file.hasSuffix(".jpg") || file.hasSuffix(".png"), UUID(uuidString: String(file.dropLast(4))) != nil else {
                continue
            }
            try? FileManager.default.removeItem(at: folder.appending(path: file))
        }
    }

    /// Upright, and not larger than asked.
    private static func read(_ source: CGImageSource, side: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(
            source, 0,
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary)
    }

    /// On white where it lets something through, in its own wide colors. A figure stays clear there.
    private static func flat(_ picture: CGImage, isFigure: Bool) -> CGImage? {
        let own = picture.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
        guard let space = own ?? CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: (isFigure ? CGImageAlphaInfo.premultipliedFirst : .noneSkipFirst).rawValue
                    | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        let whole = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        if !isFigure {
            context.setFillColor(.white)
            context.fill(whole)
        }
        context.draw(picture, in: whole)
        return context.makeImage()
    }

    private static func pixels(_ picture: CGImage) -> [UInt8] {
        let width = picture.width, height = picture.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { bytes in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return }
            let whole = CGRect(x: 0, y: 0, width: width, height: height)
            context.setFillColor(.white)
            context.fill(whole)
            context.draw(picture, in: whole)
        }
        return pixels
    }
}
