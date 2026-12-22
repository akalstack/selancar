import CSelancarBridge
import CoreGraphics
import Foundation
import SelancarEngine

/// Carries a value or a waiting task through a C function's context.
final class Box<Value> {
    var value: Value
    init(_ value: Value) { self.value = value }

    static func from(_ context: UnsafeMutableRawPointer?) -> Box {
        Unmanaged<Box>.fromOpaque(context!).takeUnretainedValue()
    }

    /// For a context handed over with `passRetained`. Each may be taken once.
    static func take(_ context: UnsafeMutableRawPointer?) -> Value {
        Unmanaged<Box>.fromOpaque(context!).takeRetainedValue().value
    }

    static func hand(over value: Value) -> UnsafeMutableRawPointer {
        Unmanaged.passRetained(Box(value)).toOpaque()
    }
}

/// Waits for an answer that comes as text or as an error.
func answer(_ ask: (SelancarTextDone, UnsafeMutableRawPointer) -> Void) async throws(PageControlError) -> String {
    typealias Waiting = CheckedContinuation<Result<String, PageControlError>, Never>
    let result = await withCheckedContinuation { (waiting: Waiting) in
        ask(
            { context, isFine, text in
                let text = text.map { String(cString: $0) } ?? ""
                Box<Waiting>.take(context).resume(
                    returning: isFine ? .success(text) : .failure(PageControlError(reason: text)))
            }, Box.hand(over: waiting))
    }
    return try result.get()
}

extension SelancarImage {
    /// A copy, because the pixels are only borrowed.
    var image: CGImage? {
        guard let pixels, width > 0, height > 0,
            let data = CFDataCreate(nil, pixels, bytes_per_row * Int(height)),
            let provider = CGDataProvider(data: data)
        else { return nil }
        let layout = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Little)
        return CGImage(
            width: Int(width), height: Int(height), bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytes_per_row,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: layout, provider: provider, decode: nil,
            shouldInterpolate: true, intent: .defaultIntent)
    }
}
