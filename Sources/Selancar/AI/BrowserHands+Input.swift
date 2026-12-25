import Foundation
import SelancarAI
import SelancarCore
import SelancarEngine

/// Real presses and keys in a page, and what lies in frames of other sites. Only Chromium can do it. With macOS's own
/// engine, a script does the step, and such frames stay closed.
extension BrowserHands {
    typealias FramePlace = PageHand.FramePlace
    typealias Spot = PageHand.Spot
    typealias Step = PageHand.Step

    /// The most frames that are read. Pages with more of them are full of advertisements.
    private static let mostFrames = 12

    // MARK: Frames

    /// Frames that AI may look into. After the person's turn there are none, because nobody knows what they typed there.
    private func frames(of tab: TabID, _ page: any PageActions) async -> [PageFrame] {
        guard let input = page as? any PageInput, turns[tab] == nil else { return [] }
        return await input.frames().filter { frame in
            guard let url = URL(string: frame.url), url.scheme == "https" || url.scheme == "http" else { return false }
            return !PersonCheck.isPart(url)
        }
    }

    /// Reads the frames of other sites that the page shows, each in its place.
    func readFrames(of said: PageReader.Page, in tab: TabID, _ page: any PageActions) async -> PageReader.Page {
        places[tab] = [:]
        guard !said.gaps.isEmpty, let input = page as? any PageInput else { return said }
        let frames = await frames(of: tab, page)
        guard !frames.isEmpty else { return said }
        var paths: [String: PageFrame] = [:]
        for frame in frames.prefix(60) {
            guard let path = try? await input.run(PageScript.path, [:], in: frame.id) else { continue }
            paths[path] = frame
        }
        var left = Self.mostFrames
        return await fill(said, from: paths, frames, in: tab, input, &left)
    }

    private func fill(
        _ said: PageReader.Page, from paths: [String: PageFrame], _ frames: [PageFrame], in tab: TabID, _ page: any PageInput,
        _ left: inout Int
    ) async -> PageReader.Page {
        var result = said
        // From the end, so the numbers of the others stay right.
        for gap in said.gaps.reversed() where left > 0 {
            guard let frame = paths[gap.path] else { continue }
            left -= 1
            guard let json = try? await page.run(PageScript.read, [:], in: frame.id),
                var inner = try? await PageReader.page(json)
            else { continue }
            inner = await fill(inner, from: paths, frames, in: tab, page, &left)
            for case .element(let facts, _) in inner.parts { places[tab]?[facts.id] = FramePlace(frame: frame, frames: frames) }
            let host = URL(string: frame.url)?.host() ?? ""
            result.parts.replaceSubrange(
                gap.index...gap.index,
                with: [.text(text: "(This part is from \(host):)")] + inner.parts + [
                    .text(text: "(End of the part from \(host).)")
                ])
            result.otherSites.insert(frame.url)
            result.otherSites.formUnion(inner.otherSites)
        }
        result.gaps = []
        return result
    }

    /// Where these elements are. All of one step are in the same document.
    func spot(of elements: [UInt64], in tab: TabID, _ page: any PageActions & PageEngine) throws -> Spot {
        let found = elements.map { places[tab]?[$0] }
        guard let first = found.first, let place = first else {
            guard found.allSatisfy({ $0 == nil }) else { throw BrowserError.PageChanged }
            return Spot(page, nil)
        }
        guard found.allSatisfy({ $0?.frame == place.frame }), turns[tab] == nil else { throw BrowserError.PageChanged }
        return Spot(page, place)
    }
}
