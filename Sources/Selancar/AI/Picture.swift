import AppKit
import UniformTypeIdentifiers

/// Pictures are made smaller away from the main thread.
nonisolated enum Picture {
    @concurrent static func shrink(_ image: CGImage, width: Int) async -> CGImage? { resized(image, width: width) }

    @concurrent static func jpeg(_ image: CGImage, width: Int) async -> Data? {
        guard let small = resized(image, width: width) else { return nil }
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, small, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }

    /// A small picture of a file, for its card.
    @concurrent static func thumbnail(of url: URL, size: Int) async -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { thumbnail(of: $0, size: size) }
    }

    private static func thumbnail(of source: CGImageSource, size: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// For looking at it before it is sent.
    static func large(_ draft: Draft.Content) async -> NSImage? {
        let image: CGImage? =
            switch draft {
            case .file(let url): await thumbnail(of: url, size: 1200)
            case .picture(let data): await thumbnail(of: data, size: 1200)
            case .text: nil
            }
        return image.map { NSImage(cgImage: $0, size: CGSize(width: $0.width / 2, height: $0.height / 2)) }
    }

    /// For a card in the input.
    static func small(_ draft: Draft.Content) async -> NSImage? {
        let image: CGImage? =
            switch draft {
            case .file(let url): await thumbnail(of: url, size: 64)
            case .picture(let data): await thumbnail(of: data, size: 64)
            case .text: nil
            }
        return image.map { NSImage(cgImage: $0, size: .zero) }
    }

    @concurrent private static func thumbnail(of data: Data, size: Int) async -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { thumbnail(of: $0, size: size) }
    }

    private static func resized(_ image: CGImage, width: Int) -> CGImage? {
        let width = min(width, image.width)
        let height = max(1, image.height * width / max(1, image.width))
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        context?.interpolationQuality = .medium
        context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context?.makeImage()
    }
}
