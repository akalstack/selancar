import AppKit
import SelancarCore
import SelancarEngine

/// Pictures that are kept for Replay, on made-up pages with something private in many places. It is all bright magenta, so
/// it is found in a finished picture by its color.
extension EngineCheck {
    func replays() async {
        guard let hands = shell.center?.hands else { return skip("pictures for Replay", "AI is off") }
        var times: [Double] = [], bare: [String] = []
        /// How many points of the finished picture have the color. Nil without a picture.
        func seen(_ name: String, tries: Int = 1) async -> Int? {
            await show("replay/\(name)")
            await pause(0.3)
            guard let tab = store.tabs.activeID else { return nil }
            // It has to be there without the cover.
            let raw = await page.engine.snapshot().flatMap {
                NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:])
            }
            if raw.map(Self.magenta) ?? 0 < 100 { bare.append(name) }
            var most: Int?
            for _ in 0..<tries {
                let start = CACurrentMediaTime()
                let taken = try? await hands.shoot(tab).get()
                times.append(CACurrentMediaTime() - start)
                guard let taken else { continue }
                most = max(most ?? 0, Self.magenta(in: taken.picture))
            }
            return most
        }
        let open = await seen("open")
        check("the check sees the color when nothing is private", (open ?? 0) > 100, "\(open ?? -1)")
        for name in [
            "password", "shown", "card", "words", "digits", "echo", "next", "same", "shadow", "closed", "turned", "long",
        ] {
            let left = await seen(name)
            check("nothing private is left: \(name)", left == 0, left.map { "\($0) points" } ?? "no picture")
        }
        // Frames of other sites. With macOS's own engine they are closed as a whole.
        for name in ["other", "nested", "preview"] {
            let left = await seen(name)
            check("nor in frames of other sites: \(name)", left == 0, left.map { "\($0) points" } ?? "no picture")
        }
        if page.engine is any PageInput {
            let left = await seen("beside")
            check(
                "a frame with nothing private stays beside one that is covered",
                (left ?? 0) > 100 && (left ?? 0) < (open ?? 0) * 2,
                left.map { "\($0) points" } ?? "no picture")
        }
        var both: [Data] = []
        for name in ["brief", "lengthy"] {
            await show("replay/\(name)")
            await pause(0.3)
            guard let tab = store.tabs.activeID, let taken = try? await hands.shoot(tab).get() else { continue }
            both.append(taken.picture)
        }
        check(
            "nobody can tell how long a secret is", both.count == 2 && Self.points(in: both[0]) == Self.points(in: both[1]),
            "\(both.count) pictures")
        for name in ["moves", "jumps", "glides"] {
            let left = await seen(name, tries: 8)
            check(
                "a page that moves shows nothing either: \(name)", (left ?? 0) == 0, left.map { "\($0) points" } ?? "no picture")
        }
        check("each page showed it before", bare.isEmpty, bare.joined(separator: ", "))
        let usual = times.sorted()
        print("info   one picture: \(Int(usual[usual.count / 2] * 1000)) ms, at most \(Int((usual.last ?? 0) * 1000)) ms")
    }

    private static func magenta(in data: Data) -> Int {
        guard let bytes = points(in: data) else { return -1 }
        return stride(from: 0, to: bytes.count, by: 4).count { bytes[$0] > 170 && bytes[$0 + 1] < 110 && bytes[$0 + 2] > 170 }
    }

    /// Red, green, blue and nothing, for each point.
    private static func points(in data: Data) -> [UInt8]? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            let context = CGContext(
                data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.data.map { Array(UnsafeRawBufferPointer(start: $0, count: image.width * image.height * 4)) }
    }
}
