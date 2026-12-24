import AppKit
import SelancarCore
import Testing

@testable import Selancar

struct PagePictureTests {
    private func picture() throws -> CGImage {
        let paper = try #require(
            CGContext(
                data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return try #require(paper.makeImage())
    }

    @Test func `a part is cut in the pixels of the screen`() throws {
        let part = try #require(
            PagePicture.cut(picture(), CGRect(x: 10, y: 20, width: 50, height: 40), of: CGSize(width: 200, height: 100)))
        #expect(part.width == 100 && part.height == 80)
        #expect(PagePicture.png(part)?.isEmpty == false)
    }

    @Test func `dragging in any direction gives the same part, and never leaves the page`() {
        let size = CGSize(width: 100, height: 100)
        #expect(
            PicturePart.part(CGPoint(x: 60, y: 50), CGPoint(x: 20, y: 10), in: size)
                == CGRect(x: 20, y: 10, width: 40, height: 40))
        #expect(PicturePart.part(CGPoint(x: 60, y: 50), CGPoint(x: 300, y: 300), in: size).maxX == 100)
    }

    @Test func `the name of the file has nothing that makes a folder`() {
        #expect(!PagePicture.name(of: "a/b:c\\d", at: .now).contains { "/:\\".contains($0) })
    }

    @Test func `the work of a process is counted from one look to the next`() throws {
        let meter = TabMeter(), me = ProcessInfo.processInfo.processIdentifier, one = TabID(), two = TabID()
        #expect(meter.measure([(one, me)]).first?.work == 0)
        let second = meter.measure([(one, me), (two, me)])
        #expect(second.count == 2 && second.allSatisfy { $0.sharedBy == 2 && $0.memory > 0 })
        #expect(TabUseSettings.words(second[0]).contains("together with 1 more"))
    }
}
