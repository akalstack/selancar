import Testing

@testable import SelancarCore

@Suite struct FrameCoversTests {
    private func open(_ frames: [String: FrameCovers.Frame]) -> [String] { FrameCovers.open(frames).sorted() }

    @Test func `a video stays beside a frame with something private`() {
        #expect(
            open(["0": .init(site: "video.example", isPrivate: false), "1": .init(site: "pay.test", isPrivate: true)]) == ["0"])
    }

    @Test func `no other frame of the same site is shown then`() {
        #expect(
            open([
                "0": .init(site: "preview.pay.test", isPrivate: false), "1": .init(site: "card.pay.test", isPrivate: true),
                "2": .init(site: "", isPrivate: false),
            ]).isEmpty)
    }

    @Test func `a frame is covered with what stands inside it`() {
        #expect(open(["0": .init(site: "a.test", isPrivate: false), "0/3": .init(site: "b.example", isPrivate: true)]).isEmpty)
        #expect(open(["0": .init(site: "a.test", isPrivate: false, inside: ["0/1"])]).isEmpty)
        #expect(open(["0": .init(site: "a.test", isPrivate: false, inside: [""])]).isEmpty)
        #expect(
            open([
                "0": .init(site: "a.test", isPrivate: false, inside: ["0/1"]), "0/1": .init(site: "b.example", isPrivate: false),
            ])
                == ["0", "0/1"])
    }
}
