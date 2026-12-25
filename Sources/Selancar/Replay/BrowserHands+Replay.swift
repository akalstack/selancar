import AppKit
import SelancarAI
import SelancarCore
import SelancarEngine
import UniformTypeIdentifiers

/// Pictures for Replay. They are small, they are made while AI thinks about its next step, and what is private is painted
/// over before anything is written. A page that does not hold still long enough to be sure about that gets no picture.
extension BrowserHands {
    /// What a script in the page says about its private parts.
    struct PrivateParts: Decodable, Equatable {
        struct Field: Decodable, Equatable {
            var box: [Double]
            var label: String
            var type: String
            var hint: String
            var text: String
        }
        var width: Double
        var height: Double
        var page: String
        var boxes: [[Double]]
        var frames: [[Double]]
        var fields: [Field]
        var words: [String]

        /// Nothing moved, so what was asked before the picture and after it holds for the picture too.
        func isSame(as other: PrivateParts) -> Bool {
            page == other.page && width == other.width && height == other.height && boxes.count == other.boxes.count
                && zip(boxes, other.boxes).allSatisfy { zip($0, $1).allSatisfy { abs($0 - $1) < 1.5 } }
        }
    }

    /// Private words of earlier pages, only for pages of the same site.
    struct KnownWords {
        var site = ""
        var words: Set<String> = []
    }

    /// A step that is under way, and the picture that was made before it.
    struct ReplayShot {
        var chat: String
        var step: ReplayStep
        var tab: TabID?
        var element: UInt64?
        var isTaken = false
        var picture: Data?
    }

    private var replays: Replays { center.shared.replays }

    /// A press is shown before it happens, because the page can be another one afterwards. Everything else after it.
    func beginShot(_ chat: String, _ step: String?, _ action: BrowserAction, _ did: [MacroHabits.Did]?) async -> ReplayShot? {
        guard let step, replays.isOn, replays.files != nil, host.shells.first?.space.isPrivate != true else { return nil }
        var shot = ReplayShot(chat: chat, step: ReplayStep(id: step, acts: did?.map(ReplayStep.Act.init)))
        var isBefore = false
        switch action {
        case .click(let tab, let element), .upload(let tab, let element, _, _):
            (shot.tab, shot.element, isBefore) = (TabID(text: tab), element, true)
        case .typeText(let tab, let element, _, let submit):
            (shot.tab, shot.element, isBefore) = (TabID(text: tab), element, submit)
        case .fillIn(let tab, let fields): (shot.tab, shot.element) = (TabID(text: tab), fields.first?.element)
        case .choose(let tab, let element, _): (shot.tab, shot.element) = (TabID(text: tab), element)
        case .readPage(let tab), .takePicture(let tab), .findInPage(let tab, _), .scroll(let tab, _), .goBack(let tab),
            .useOffer(let tab, _, _, _), .runMacro(let tab, _, _, _, _):
            shot.tab = TabID(text: tab)
        case .openAddress, .search: break
        default: return nil
        }
        // The picture of the step before still needs the page as it is.
        if let tab = shot.tab { await shooting[tab]?.value }
        guard isBefore, let tab = shot.tab else { return shot }
        if let taken = await limited(0.8, { await self.shoot(tab, shot.element) }) {
            (shot.picture, shot.step.mark) = (taken.picture, taken.mark)
        }
        shot.isTaken = true
        return shot
    }

    func endShot(_ shot: ReplayShot?, _ outcome: Outcome?) {
        guard var shot else { return }
        let tab = outcome?.tab.flatMap { TabID(text: $0.id) } ?? shot.tab, profile = host.id, replays = replays
        // It did not happen, so there is nothing to do again.
        if outcome == nil { shot.step.acts = nil }
        let work = Task {
            if !shot.isTaken, let tab, let taken = await self.limited(1.5, { await self.shoot(tab, shot.element) }) {
                (shot.picture, shot.step.mark) = (taken.picture, taken.mark)
            }
            await replays.keep(shot.step, shot.picture, of: shot.chat, in: profile)
        }
        if let tab { shooting[tab] = work }
    }

    /// Gives up after a while. AI never waits for a picture of a page that does not answer.
    private func limited<Value: Sendable>(_ seconds: Double, _ body: @escaping @MainActor () async -> Value?) async -> Value? {
        await withCheckedContinuation { (waiting: CheckedContinuation<Value?, Never>) in
            var waiting: CheckedContinuation<Value?, Never>? = waiting
            let end = { (value: Value?) in
                waiting?.resume(returning: value)
                waiting = nil
            }
            let work = Task { @MainActor in end(await body()) }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(seconds))
                work.cancel()
                end(nil)
            }
        }
    }

    // MARK: One picture

    func shoot(_ tab: TabID, _ element: UInt64? = nil) async -> (picture: Data, mark: CGRect?)? {
        guard (try? mayLook(tab)) != nil, let page = try? page(tab) else { return nil }
        await know(tab, page)
        var spot: CGRect?
        if let element { spot = await reveal(element, in: tab, page, isCalm: true) }
        guard var before = await privateParts(tab, page) else { return nil }
        for _ in 0..<3 {
            // What stands on the screen has to be at least as new as the answer.
            await page.didRenderCurrentSize()
            guard !Task.isCancelled, let image = await page.snapshot(), let after = await privateParts(tab, page),
                (try? mayLook(tab)) != nil
            else { return nil }
            guard before.isSame(as: after) else {
                before = after
                continue
            }
            let boxes = (before.boxes + after.boxes).compactMap(PageReader.rect),
                size = CGSize(width: after.width, height: after.height)
            guard let picture = await Picture.covered(image, of: size, boxes) else { return nil }
            let mark = spot.map { spot in
                CGRect(
                    x: spot.minX / page.zoom / size.width, y: spot.minY / page.zoom / size.height,
                    width: spot.width / page.zoom / size.width, height: spot.height / page.zoom / size.height)
            }
            return (picture, mark.flatMap { $0.intersects(CGRect(x: 0, y: 0, width: 1, height: 1)) ? $0 : nil })
        }
        return nil
    }

    /// Nil when the page does not say it. Then there is no picture.
    private func privateParts(_ tab: TabID, _ page: any PageActions & PageEngine) async -> PrivateParts? {
        let site = Self.site(of: page.documentURL)
        if shownWords[tab]?.site != site { shownWords[tab] = KnownWords(site: site) }
        func ask(_ frame: Int?) async -> PrivateParts? {
            let words = frame == nil ? Array(shownWords[tab]?.words ?? []) : []
            guard let list = (try? JSONEncoder().encode(words)).map({ String(decoding: $0, as: UTF8.self) }) else { return nil }
            let known: [String: any Sendable] = ["known": list]
            let json: String? =
                if let frame { try? await (page as? any PageInput)?.run(PageScript.privateParts, known, in: frame) } else {
                    try? await page.run(PageScript.privateParts, known)
                }
            guard var parts = PageReader.decode(PrivateParts.self, json) else { return nil }
            for field in parts.fields
            where fieldKind(label: field.label, inputType: field.type, autocomplete: field.hint) == .secret {
                parts.boxes.append(field.box)
                if field.text.count > 2 { parts.words.append(field.text) }
            }
            return parts
        }
        guard var parts = await ask(nil) else { return nil }
        let known = shownWords[tab]?.words ?? []
        shownWords[tab]?.words.formUnion(parts.words)
        // A field that only the app knew to be private. What it holds may stand elsewhere on the page too.
        if !Set(parts.words).isSubset(of: known), let again = await ask(nil) { parts = again }
        guard !parts.frames.isEmpty else { return parts }
        // One private field in a frame of another site, or one that says nothing, and all of them stay closed.
        var isClosed = turns[tab] != nil || !(page is any PageInput)
        if !isClosed, let input = page as? any PageInput {
            let frames = await input.frames().filter { $0.parent != 0 || $0.url != page.documentURL?.absoluteString }
            isClosed = frames.count > 24
            for frame in frames where !isClosed {
                guard let inner = await ask(frame.id) else {
                    isClosed = true
                    break
                }
                isClosed = !inner.boxes.isEmpty
            }
        }
        if isClosed { parts.boxes += parts.frames }
        return parts
    }
}

extension Picture {
    /// Small, and with nothing of the image left below the boxes.
    /// - Parameter size: Of the page in the measure of the boxes.
    @concurrent static func covered(_ image: CGImage, of size: CGSize, _ boxes: [CGRect]) async -> Data? {
        let width = min(900, image.width), height = max(1, image.height * width / max(1, image.width))
        guard size.width > 0, size.height > 0,
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(gray: 0.55, alpha: 1)
        // The same factor for both sides, as the picture is never stretched.
        let factor = Double(width) / size.width
        for box in boxes {
            let place = CGRect(
                x: box.minX * factor, y: box.minY * factor, width: box.width * factor, height: box.height * factor
            ).insetBy(dx: -3, dy: -3).integral
            context.fill(CGRect(x: place.minX, y: Double(height) - place.maxY, width: place.width, height: place.height))
        }
        guard let small = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, small, [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }
}
