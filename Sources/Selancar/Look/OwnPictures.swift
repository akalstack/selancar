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
            case .notAPicture: "This file can't be read as a picture."
            case .tooLarge: "This picture is too large. Up to 200 MB and 250 megapixels work."
            case .notSaved: "The picture couldn't be saved. The disk may be full."
            }
        }
    }

    struct Added: Sendable {
        let picture: PlacedPicture
        /// What a theme could take from it.
        let colors: [Shade]
    }

    /// The longer side, in pixels. As wide as the largest built-in screen of a Mac.
    static let side = 3456
    /// Below this it looks soft on a large window.
    static let small = 800

    @concurrent func add(_ original: URL) async throws(Problem) -> Added {
        let isOpen = original.startAccessingSecurityScopedResource()
        defer { if isOpen { original.stopAccessingSecurityScopedResource() } }
        let size = (try? original.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= 200_000_000 else { throw .tooLarge }
        guard let source = CGImageSourceCreateWithURL(original as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
            // Drawings and documents can hold more than a picture.
            let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }), type.conforms(to: .image),
            !type.conforms(to: .pdf), !type.conforms(to: .svg),
            let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int,
            width > 0, height > 0
        else { throw .notAPicture }
        guard width.multipliedReportingOverflow(by: height).partialValue <= 250_000_000, width < 65_536, height < 65_536
        else { throw .tooLarge }
        guard let picture = Self.read(source, side: Self.side), let sample = Self.read(source, side: 512) else {
            throw .notAPicture
        }
        let reading = PictureReading(pixels: Self.pixels(sample))
        let name = "\(UUID().uuidString).jpg", file = folder.appending(path: name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Only the pixels and their color space are handed over, so nothing else of the original can come along.
        guard let copy = Self.flat(picture),
            let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw .notSaved }
        CGImageDestinationAddImage(target, copy, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        guard CGImageDestinationFinalize(target), let placed = PlacedPicture(file: name, reading: reading) else {
            try? FileManager.default.removeItem(at: file)
            throw .notSaved
        }
        return Added(picture: placed, colors: reading.colors)
    }

    /// Ready to be drawn. Nil when it is missing or broken.
    @concurrent func load(_ picture: PlacedPicture) async -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(folder.appending(path: picture.file) as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    @concurrent func colors(of picture: PlacedPicture) async -> [Shade] {
        guard let source = CGImageSourceCreateWithURL(folder.appending(path: picture.file) as CFURL, nil),
            let sample = Self.read(source, side: 512)
        else { return [] }
        return PictureReading(pixels: Self.pixels(sample)).colors
    }

    /// Ones that no look uses any more.
    func removeAll(but kept: Set<String>) {
        for file in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !kept.contains(file) {
            // Only what this wrote.
            guard file.hasSuffix(".jpg"), UUID(uuidString: String(file.dropLast(4))) != nil else { continue }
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

    /// On white where it lets something through, in its own wide colors.
    private static func flat(_ picture: CGImage) -> CGImage? {
        let own = picture.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
        guard let space = own ?? CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        let whole = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        context.setFillColor(.white)
        context.fill(whole)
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
