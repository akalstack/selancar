import CoreGraphics
import Foundation
import Testing

@testable import SelancarCore

/// Drawings come from an AI or in the file of a stranger.
@Suite struct ThemeDrawingTests {
    private func svg(_ inside: String, _ more: String = "") -> String {
        #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"\#(more)>\#(inside)</svg>"#
    }

    private func color(_ text: String, at x: Int, _ y: Int) throws -> UInt32 {
        let picture = try #require(try ThemeDrawing(text).picture(width: 10, height: 10))
        var pixels = [UInt8](repeating: 0, count: 400)
        pixels.withUnsafeMutableBytes {
            CGContext(
                data: $0.baseAddress, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 40,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?
                .draw(picture, in: CGRect(x: 0, y: 0, width: 10, height: 10))
        }
        let at = (y * 10 + x) * 4
        return UInt32(pixels[at]) << 16 | UInt32(pixels[at + 1]) << 8 | UInt32(pixels[at + 2])
    }

    @Test(arguments: [
        ##"<rect width="10" height="5" fill="#f00"/>"##, #"<path d="M0 0h10v5H0z" fill="red"/>"#,
        #"<g fill="rgb(255 0 0)"><polygon points="0,0 10,0 10,5 0,5"/></g>"#,
        #"<path d="M0,0L10-0 10 5,0 5" style="fill:hsl(0,100%,50%)"/>"#,
        #"<rect width="1" height="1" transform="scale(10 5)" fill="red"/>"#,
        #"<line x1="0" x2="10" y1="2.5" y2="2.5" stroke="red" stroke-width="5"/>"#,
        ##"<defs><linearGradient id="a"><stop stop-color="red"/><stop offset="1" stop-color="#ff0000"/></linearGradient></defs><rect width="10" height="5" fill="url(#a)"/>"##,
    ])
    func `the same red half, written in many ways`(inside: String) throws {
        #expect(try color(svg(inside), at: 5, 1) == 0xFF0000)
        #expect(try color(svg(inside), at: 5, 8) == 0xFFFFFF)
    }

    @Test func `arcs, curves and gradients end where they should`() throws {
        let circle = #"<path d="M1 5A4 4 0 1 1 9 5 4 4 0 0 1 1 5Z" fill="blue"/>"#
        #expect(try color(svg(circle), at: 5, 5) == 0x0000FF && color(svg(circle), at: 0, 0) == 0xFFFFFF)
        let light =
            ##"<radialGradient id="g"><stop stop-color="#000"/><stop offset="1" stop-color="#fff"/></radialGradient><rect width="10" height="10" fill="url(#g)"/>"##
        #expect(try color(svg(light), at: 5, 5) < 0x404040 && color(svg(light), at: 0, 0) > 0xF0F0F0)
    }

    @Test(arguments: [
        "<script>alert(1)</script>", #"<image href="https://example.com/a.png" width="10" height="10"/>"#,
        #"<foreignObject><rect width="10" height="10"/></foreignObject>"#,
        #"<a href="https://example.com"><rect width="10" height="10"/></a>"#,
        #"<style>rect{fill:url(https://example.com)}</style>"#, #"<text>Not secure</text>"#, #"<use href="file:///etc/passwd"/>"#,
        #"<rect width="10" height="10" fill="url(https://example.com/a#b)"/>"#,
    ])
    func `what is more than a shape is not there`(inside: String) throws {
        #expect(throws: ThemeDrawing.Problem.notADrawing) { try ThemeDrawing(svg(inside)) }
        let beside = svg(inside + #"<rect width="1" height="1" onload="alert(1)" fill="red"/>"#)
        #expect(try color(beside, at: 5, 5) == 0xFFFFFF)
    }

    @Test func `definitions that grow or name files are refused`() {
        for text in [
            #"<!DOCTYPE svg [<!ENTITY a "aaaa"><!ENTITY b "&a;&a;">]>"# + svg("<rect width='1' height='1'/>&b;"),
            #"<!DOCTYPE svg SYSTEM "file:///etc/passwd">"# + svg("<rect width='1' height='1'/>"),
            svg("<![CDATA[<rect/>]]>"),
        ] { #expect(throws: ThemeDrawing.Problem.notAllowed) { try ThemeDrawing(text) } }
        #expect(throws: Never.self) { try ThemeDrawing("<!-- By nobody -->" + svg("<!-- one --><rect width='1' height='1'/>")) }
    }

    @Test func `too much of anything is refused, and quickly`() {
        let one = "<rect width='1' height='1'/>"
        let start = ContinuousClock.now
        for text in [
            svg(String(repeating: one, count: ThemeDrawing.mostShapes + 1)), svg(String(repeating: "<g>", count: 100) + one),
            svg("<path d='M0 0" + String(repeating: "h1", count: 180_000) + "'/>"),
            String(repeating: "x", count: ThemeDrawing.mostBytes + 1),
        ] { #expect(throws: ThemeDrawing.Problem.self) { try ThemeDrawing(text) } }
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test(arguments: [
        "", "<svg", "<html/>", #"<svg viewBox="0 0 0 0"/>"#, #"<svg viewBox="a b c d"/>"#,
        #"<svg viewBox="0 0 1e99 1"><rect width="1" height="1"/></svg>"#,
        #"<svg viewBox="0 0 9 9"><rect width="nan" height="inf"/><path d="L1 1"/><circle r="-4"/></svg>"#,
    ])
    func `what is no drawing says so`(text: String) {
        #expect(throws: ThemeDrawing.Problem.notADrawing) { try ThemeDrawing(text) }
    }

    @Test func `wrong numbers never end the app`() throws {
        var chance = SeededChance(seed: 7)
        let letters = Array("MLHVCSQTAZmlhvcsqtaz0123456789.-e ,")
        for _ in 0..<2_000 {
            let path = "M1 1" + String((0..<60).map { _ in letters.randomElement(using: &chance)! })
            let turn = "matrix(\(path.dropFirst(4)))"
            if let drawing = try? ThemeDrawing(svg("<path stroke='red' transform='\(turn)' d='\(path)'/>")) {
                _ = drawing.picture(width: 8, height: 8)
            }
        }
    }
}
