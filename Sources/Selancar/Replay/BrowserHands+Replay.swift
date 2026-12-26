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
        /// Which frame each of them is: numbers from the page down to it.
        var ways: [String]
        var scroll: Double
        var fields: [Field]
        var words: [String]
        /// All its text without gaps, and the pieces of up to three letters. Empty unless it was asked for that.
        var whole: String
        var short: [String]

        /// It shows something that another site keeps private.
        func says(_ words: Set<String>) -> Bool { words.contains { $0.count > 3 ? whole.contains($0) : short.contains($0) } }

        /// Nothing moved, so what was asked before the picture and after it holds for the picture too.
        func isSame(as other: PrivateParts) -> Bool {
            page == other.page && width == other.width && height == other.height && boxes.count == other.boxes.count
                && zip(boxes, other.boxes).allSatisfy { zip($0, $1).allSatisfy { abs($0 - $1) < 1.5 } }
        }
    }

    /// Private words of earlier pages, only for pages of the same site.
    struct KnownWords {
        var site = ""
        /// By the host they were typed in. No other site is ever told them, so a frame with an
        /// advertisement does not learn the password of the page around it.
        var words: [String: Set<String>] = [:]

        func others(than host: String) -> Set<String> {
            words.filter { $0.key != host }.values.reduce(into: []) { $0.formUnion($1) }
        }
    }

    /// The last picture of a chat, so the next one can say how it goes on from there.
    struct ShownPlace {
        var tab: TabID
        var page: String
        var scroll: Double
        /// Of what was painted, and what came of it. The same page again is the same picture.
        var print: Int
        var picture: Data
    }

    /// A finished picture, with everything private painted over.
    struct ReplayPicture {
        var picture: Data
        var mark: CGRect?
        var covers: [CGRect] = []
        var moved: Double?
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
        shot.take(await limited(0.8) { await self.shoot(tab, shot.element, of: chat) })
        shot.isTaken = true
        return shot
    }

    func endShot(_ shot: ReplayShot?, _ outcome: Outcome?) {
        guard var shot else { return }
        let tab = outcome?.tab.flatMap { TabID(text: $0.id) } ?? shot.tab, profile = host.id, replays = replays
        // It did not happen, so there is nothing to do again.
        if outcome == nil { shot.step.acts = nil }
        let work = Task {
            var after: Data?
            if !shot.isTaken, let tab {
                shot.take(await self.limited(1.5) { await self.shoot(tab, shot.element, of: shot.chat) })
            } else if shot.isTaken, outcome != nil, let tab {
                // What came of the press. AI thinks meanwhile.
                after = try? await self.limited(1.5) { await self.shoot(tab, of: shot.chat) }.get().picture
            }
            await replays.keep(shot.step, shot.picture, after: after, of: shot.chat, in: profile)
        }
        if let tab { shooting[tab] = work }
    }

    /// Gives up after a while. AI never waits for a picture of a page that does not answer.
    private func limited(
        _ seconds: Double, _ body: @escaping @MainActor () async -> Result<ReplayPicture, ReplayStep.Missing>
    ) async -> Result<ReplayPicture, ReplayStep.Missing> {
        await withCheckedContinuation { (waiting: CheckedContinuation<Result<ReplayPicture, ReplayStep.Missing>, Never>) in
            var waiting: CheckedContinuation<Result<ReplayPicture, ReplayStep.Missing>, Never>? = waiting
            let end = { (value: Result<ReplayPicture, ReplayStep.Missing>) in
                waiting?.resume(returning: value)
                waiting = nil
            }
            let work = Task { @MainActor in end(await body()) }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(seconds))
                work.cancel()
                end(.failure(.silent))
            }
        }
    }

    // MARK: One picture

    /// - Parameter chat: Nil keeps nothing in mind about it.
    func shoot(
        _ tab: TabID, _ element: UInt64? = nil, of chat: String? = nil
    ) async -> Result<ReplayPicture, ReplayStep.Missing> {
        // Made after the step, when nothing of the core waits for it any more: the window may be gone by now, or go meanwhile.
        do { return try await whileOpen { await $0.shootOpen(tab, element, of: chat) } } catch { return .failure(.closed) }
    }

    private func shootOpen(
        _ tab: TabID, _ element: UInt64?, of chat: String?
    ) async -> Result<ReplayPicture, ReplayStep.Missing> {
        guard (try? mayLook(tab)) != nil, let page = try? page(tab) else { return .failure(.closed) }
        await know(tab, page)
        var spot: CGRect?
        if let element { spot = await reveal(element, in: tab, page, isCalm: true) }
        guard var before = await privateParts(tab, page) else { return .failure(.silent) }
        for _ in 0..<3 {
            // What stands on the screen has to be at least as new as the answer.
            await page.didRenderCurrentSize()
            guard !Task.isCancelled, let image = await page.snapshot(), let after = await privateParts(tab, page)
            else { return .failure(.silent) }
            guard (try? mayLook(tab)) != nil else { return .failure(.closed) }
            guard before.isSame(as: after) else {
                before = after
                continue
            }
            let boxes = (before.boxes + after.boxes).compactMap(PageReader.rect),
                size = CGSize(width: after.width, height: after.height)
            guard let painted = await Picture.covered(image, of: size, boxes) else { return .failure(.silent) }
            var taken = ReplayPicture(picture: painted.data, covers: painted.covers)
            if let spot {
                let mark = CGRect(
                    x: spot.minX / page.zoom / size.width, y: spot.minY / page.zoom / size.height,
                    width: spot.width / page.zoom / size.width, height: spot.height / page.zoom / size.height)
                // The light around a word that is covered must not show how long it is.
                let part = taken.covers.first { $0.intersects(mark) } ?? mark
                if part.intersects(CGRect(x: 0, y: 0, width: 1, height: 1)) { taken.mark = part }
            }
            guard let chat, !Task.isCancelled else { return .success(taken) }
            if let last = shownPlaces[chat], last.tab == tab, last.page == after.page {
                taken.moved = (after.scroll - last.scroll) / size.height
                if last.print == painted.print { taken.picture = last.picture }
            }
            shownPlaces[chat] = ShownPlace(
                tab: tab, page: after.page, scroll: after.scroll, print: painted.print, picture: taken.picture)
            return .success(taken)
        }
        return .failure(.moving)
    }

    /// Nil when the page does not say it. Then there is no picture.
    private func privateParts(_ tab: TabID, _ page: any PageActions & PageEngine) async -> PrivateParts? {
        let site = Self.site(of: page.documentURL)
        if shownWords[tab]?.site != site { shownWords[tab] = KnownWords(site: site) }
        /// Nil also when it shows something private of another site: where, nobody could ask without telling it.
        func ask(_ frame: Int?, _ host: String) async -> PrivateParts? {
            let words = Array(shownWords[tab]?.words[host] ?? []), others = shownWords[tab]?.others(than: host) ?? []
            guard let list = (try? JSONEncoder().encode(words)).map({ String(decoding: $0, as: UTF8.self) }) else { return nil }
            let known: [String: any Sendable] = ["known": list, "isAsked": !others.isEmpty]
            let json: String? =
                if let frame { try? await (page as? any PageInput)?.run(PageScript.privateParts, known, in: frame) } else {
                    try? await page.run(PageScript.privateParts, known)
                }
            guard var parts = PageReader.decode(PrivateParts.self, json), !parts.says(others) else { return nil }
            for field in parts.fields
            where fieldKind(label: field.label, inputType: field.type, autocomplete: field.hint) == .secret {
                // As wide as the page, like all covers. One with several lines can grow with its text.
                let y = field.box.count > 3 ? field.box[1] : 0, tall = field.box.count > 3 ? field.box[3] : parts.height
                parts.boxes.append([
                    0, y, parts.width, ["textarea", ""].contains(field.type) ? max(tall, parts.height - y) : tall,
                ])
                if field.text.count > 2 { parts.words.append(field.text) }
            }
            return parts
        }
        let host = page.documentURL?.host() ?? ""
        // What one part of the page keeps private may stand in another too, so all are asked again after a new word.
        for _ in 0..<4 {
            guard var parts = await ask(nil, host) else { return nil }
            var words = [host: Set(parts.words)]
            if !parts.frames.isEmpty {
                let closed = await closedFrames(of: parts, isPersonsTurn: turns[tab] != nil, page as? any PageInput, ask)
                words.merge(closed.words) { $0.union($1) }
                // Frames that changed places meanwhile: nobody knows which answer belongs to which.
                guard let now = await ask(nil, host) else { return nil }
                parts.boxes += now.ways == parts.ways && now.frames == parts.frames ? closed.boxes : parts.frames + now.frames
            }
            let known = shownWords[tab]?.words ?? [:]
            guard words.contains(where: { !$1.isSubset(of: known[$0] ?? []) }) else { return parts }
            shownWords[tab]?.words.merge(words) { $0.union($1) }
        }
        return nil
    }

    /// Frames of other sites that say nothing, or have something private in them, with all others of the same site: one
    /// likes to repeat what was typed in the next. Frames of the rest are open, so a video stays beside a sign-in.
    private func closedFrames(
        of parts: PrivateParts, isPersonsTurn: Bool, _ page: (any PageInput)?,
        _ ask: (Int?, String) async -> PrivateParts?
    ) async -> (boxes: [[Double]], words: [String: Set<String>]) {
        let all = (parts.frames, [String: Set<String>]())
        guard !isPersonsTurn, let page, parts.ways.count == parts.frames.count else { return all }
        let frames = await page.frames()
        guard frames.count <= 24 else { return all }
        var found: [String: FrameCovers.Frame] = [:], words: [String: Set<String>] = [:]
        for frame in frames {
            // Without its place nobody knows which one is meant.
            guard let way = try? await page.run(PageScript.path, [:], in: frame.id) else { return all }
            guard !way.isEmpty else { continue }
            guard found[way] == nil else { return all }
            let site = URL(string: frame.url)?.host() ?? ""
            let inner = await ask(frame.id, site)
            words[site, default: []].formUnion(inner?.words ?? [])
            found[way] = .init(
                site: site, isPrivate: inner?.boxes.isEmpty != true, inside: inner?.ways ?? [""])
        }
        let open = FrameCovers.open(found)
        return (zip(parts.frames, parts.ways).compactMap { open.contains($1) ? nil : $0 }, words)
    }
}

extension BrowserHands.ReplayShot {
    fileprivate mutating func take(_ taken: Result<BrowserHands.ReplayPicture, ReplayStep.Missing>) {
        switch taken {
        case .success(let taken):
            picture = taken.picture
            (step.mark, step.covers, step.moved) = (taken.mark, taken.covers.isEmpty ? nil : taken.covers, taken.moved)
            // What was written there is covered in the picture, so it stands nowhere else either. Without its place
            // nobody knows whether it is.
            guard let mark = taken.mark, !taken.covers.contains(where: { $0.intersects(mark) }) else { return forgetWriting() }
        case .failure(let missing):
            step.missing = missing
            forgetWriting()
        }
    }

    private mutating func forgetWriting() {
        if step.acts?.contains(where: \.writes) == true { step.acts = nil }
    }
}

extension Picture {
    nonisolated static let widest = 1_600

    /// With nothing of the image left below the boxes.
    /// - Parameter size: Of the page in the measure of the boxes.
    /// - Returns: Also the covered places as parts of the picture, and a number that is the same for the same picture.
    @concurrent static func covered(
        _ image: CGImage, of size: CGSize, _ boxes: [CGRect]
    ) async -> (data: Data, covers: [CGRect], print: Int)? {
        let width = min(widest, image.width), height = max(1, image.height * width / max(1, image.width))
        guard size.width > 0, size.height > 0,
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        // The same factor for both sides, as the picture is never stretched.
        let factor = Double(width) / size.width, all = CGRect(x: 0, y: 0, width: width, height: height)
        let places = joined(
            boxes.map {
                CGRect(x: $0.minX * factor, y: $0.minY * factor, width: $0.width * factor, height: $0.height * factor)
                    .insetBy(dx: -4, dy: -4).integral
            }.map { $0.intersection(all) }.filter { !$0.isEmpty })
        // All colors first: one that is painted already would only give its own color on.
        let colors = places.map { ground(around: $0, in: context, but: places) }
        for (place, color) in zip(places, colors) {
            context.setFillColor(red: color.red, green: color.green, blue: color.blue, alpha: 1)
            context.fill(CGRect(x: place.minX, y: Double(height) - place.maxY, width: place.width, height: place.height))
        }
        guard let finished = context.makeImage(), let bytes = context.data else { return nil }
        var hasher = Hasher()
        hasher.combine(bytes: UnsafeRawBufferPointer(start: bytes, count: context.bytesPerRow * height))
        guard let data = file(finished, .heic) ?? file(finished, .jpeg) else { return nil }
        let covers = places.map {
            CGRect(
                x: $0.minX / all.width, y: $0.minY / all.height, width: $0.width / all.width, height: $0.height / all.height)
        }
        return (data, covers, hasher.finalize())
    }

    private nonisolated static func file(_ image: CGImage, _ type: UTType) -> Data? {
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.55] as CFDictionary)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }

    /// Places that touch are one.
    nonisolated static func joined(_ places: [CGRect]) -> [CGRect] {
        var left = places, all: [CGRect] = []
        while var place = left.popLast() {
            while let index = left.firstIndex(where: { $0.intersects(place) }) { place = place.union(left.remove(at: index)) }
            if let index = all.firstIndex(where: { $0.intersects(place) }) {
                left.append(place.union(all.remove(at: index)))
            } else {
                all.append(place)
            }
        }
        return all
    }

    /// The color that stands most often right around a place, never one from inside it or from another covered one.
    private nonisolated static func ground(
        around place: CGRect, in context: CGContext, but others: [CGRect]
    ) -> (red: Double, green: Double, blue: Double) {
        guard let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return (0.55, 0.55, 0.55) }
        let ring = place.insetBy(dx: -3, dy: -3)
        var points: [CGPoint] = []
        for part in stride(from: 0.0, through: 1, by: 1.0 / 32) {
            let (x, y) = (ring.minX + ring.width * part, ring.minY + ring.height * part)
            points += [
                CGPoint(x: x, y: ring.minY), CGPoint(x: x, y: ring.maxY), CGPoint(x: ring.minX, y: y),
                CGPoint(x: ring.maxX, y: y),
            ]
        }
        var seen: [Int: Int] = [:]
        for point in points {
            let (x, y) = (Int(point.x), Int(point.y))
            guard x >= 0, y >= 0, x < context.width, y < context.height, !others.contains(where: { $0.contains(point) })
            else { continue }
            let at = y * context.bytesPerRow + x * 4
            // In steps of four, so a soft change of color is still one.
            let color = Int(bytes[at] / 4) << 12 | Int(bytes[at + 1] / 4) << 6 | Int(bytes[at + 2] / 4)
            seen[color, default: 0] += 1
        }
        guard let most = seen.max(by: { ($0.value, $0.key) < ($1.value, $1.key) })?.key else { return (0.55, 0.55, 0.55) }
        return (Double(most >> 12 & 63) / 63, Double(most >> 6 & 63) / 63, Double(most & 63) / 63)
    }
}
