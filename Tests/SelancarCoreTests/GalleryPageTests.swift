import CoreGraphics
import Foundation
import ImageIO
import Testing

@testable import SelancarCore

/// What the Gallery's page is made of: its addresses, whose icon stands where, and which pictures are let in.
struct GalleryPageTests {
    @Test func `every page has an address of its own, and nothing else is taken for one`() {
        let pages: [GalleryAddress] =
            GalleryAddress.Part.allCases.map(GalleryAddress.part)
            + [
                .app("github"), .item("check-offer"), .skill("a b/ü"), .connector("0F"), .theme("selancar-paper"),
                .yours(.macros), .macro("1B"),
            ]
        for page in pages { #expect(GalleryAddress(page.url) == page && page.url.isGallery && page.url.isOwnPage) }
        #expect(Set(pages.map(\.url)).count == pages.count)
        #expect(GalleryAddress(URL(string: "selancar:gallery")) == .part(.discover))
        #expect(GalleryAddress(URL(string: "selancar:gallery/nothing/here")) == .part(.discover))
        #expect(GalleryAddress(URL(string: "selancar:gallery/added/discover")) == .part(.added))
        for other in ["https://gallery.example/", "selancar:settings/ai", "selancar:gallerys", "file:///gallery"] {
            #expect(URL(string: other)?.isGallery == false, "\(other)")
        }
        #expect(pages.allSatisfy { $0.url.host() == nil })
    }

    @Test func `only the address in the reviewed list gives a connector the icon of a service`() {
        let known = ["https://api.example.com/mcp": "github"]
        func mark(_ address: String?, hasPicture: Bool = false) -> ServiceMark {
            ServiceMark.connector(id: "c1", name: "GitHub", address: address, known: known, hasPicture: hasPicture)
        }
        #expect(mark("https://api.example.com/mcp") == .service("github"))
        for other in [
            "https://api.example.com/mcp/", "https://api.example.com/mcp?x=1", "http://api.example.com/mcp",
            "https://api.example.com.evil.example/mcp", "https://API.example.com/mcp", nil,
        ] {
            #expect(mark(other) == .letter("GitHub"), "\(other ?? "a program")")
            #expect(mark(other, hasPicture: true) == .own("c1"))
        }
    }

    @Test func `a skill has the icon of its service only when all of its sites belong to it`() {
        #expect(ServiceMark.service(ofSites: ["github.com"]) == "github")
        #expect(ServiceMark.service(ofSites: ["gist.github.com", "github.com"]) == "github")
        #expect(ServiceMark.service(ofSites: ["mail.google.com"]) == "gmail")
        for sites in [[], ["github.com", "notion.so"], ["notgithub.com"], ["github.com.evil.example"], ["google.com"]] {
            #expect(ServiceMark.service(ofSites: sites) == nil, "\(sites)")
        }
    }

    private func drawing(_ inside: String, _ attributes: String = "viewBox=\"0 0 24 24\"") -> Data {
        Data("<svg xmlns=\"http://www.w3.org/2000/svg\" \(attributes)>\(inside)</svg>".utf8)
    }

    @Test func `a plain drawing is let in`() {
        let colors = """
            <defs><linearGradient id="a"><stop offset="0" stop-color="#20a7fa"/></linearGradient></defs>
            <title>Harbor</title><g transform="scale(2)"><path fill="url(#a)" d="M0 0h8v8z"/></g>
            """
        #expect(SafePicture.kind(of: drawing(colors)) == .drawing)
        #expect(
            SafePicture.kind(of: Data("<?xml version=\"1.0\"?><!-- made by hand -->".utf8) + drawing("<path d=\"M0 0h8v8z\"/>"))
                == .drawing)
    }

    @Test(arguments: [
        "<script>alert(1)</script><path d='M0 0h1'/>", "<path d='M0 0h1' onload='x()'/>",
        "<style>path{fill:url(https://a.example)}</style><path d='M0 0h1'/>", "<image href='https://a.example/a.png'/>",
        "<path d='M0 0h1' fill='url(https://a.example/#a)'/>", "<path d='M0 0h1' style='fill:url(//a.example)'/>",
        "<path d='M0 0h1' style='fill:u\\72l(//a.example)'/>", "<a href='javascript:x()'><path d='M0 0h1'/></a>",
        "<use href='#a'/><path id='a' d='M0 0h1'/>", "<text>GitHub</text><path d='M0 0h1'/>",
        "<foreignObject><path d='M0 0h1'/></foreignObject>", "<g>Sign in here<path d='M0 0h1'/></g>",
        "<animate attributeName='d'/><path d='M0 0h1'/>", "<filter id='f'/><path d='M0 0h1' filter='url(#f)'/>",
        "<svg><path d='M0 0h1'/></svg>", "<path d='M0 0h1'/><![CDATA[x]]>", "", "<path d='M0 0h1'",
    ])
    func `a drawing that holds more than shapes and colors is refused`(inside: String) {
        #expect(SafePicture.kind(of: drawing(inside)) == nil)
    }

    @Test func `a drawing with entities, a huge size or far too much in it is refused`() {
        let path = "<path d=\"M0 0h1\"/>"
        #expect(SafePicture.kind(of: Data("<!DOCTYPE svg [<!ENTITY a \"b\">]>".utf8) + drawing(path)) == nil)
        #expect(SafePicture.kind(of: Data("<?xml-stylesheet href=\"https://a.example/a.css\"?>".utf8) + drawing(path)) == nil)
        #expect(SafePicture.kind(of: drawing(path, "width=\"9000000\" height=\"9000000\"")) == nil)
        #expect(SafePicture.kind(of: drawing(path, "viewBox=\"0 0 1e30 1e30\"")) == nil)
        #expect(SafePicture.kind(of: drawing(String(repeating: path, count: SafePicture.mostShapes + 1))) == nil)
        let deep = String(repeating: "<g>", count: 40) + path + String(repeating: "</g>", count: 40)
        #expect(SafePicture.kind(of: drawing(deep)) == nil)
        #expect(SafePicture.kind(of: drawing(path) + Data(repeating: 32, count: SafePicture.largest)) == nil)
        #expect(SafePicture.kind(of: drawing(path).map { [$0, 0] }.reduce(Data()) { $0 + $1 }) == nil, "another encoding")
    }

    @Test func `pictures of points are let in up to a size`() throws {
        func png(_ side: Int) throws -> Data {
            let context = try #require(
                CGContext(
                    data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            let data = NSMutableData()
            let end = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(end, try #require(context.makeImage()), nil)
            #expect(CGImageDestinationFinalize(end))
            return data as Data
        }
        #expect(SafePicture.kind(of: try png(64)) == .pixels)
        #expect(SafePicture.kind(of: try png(SafePicture.mostPixels + 1)) == nil)
        #expect(SafePicture.kind(of: Data("GIF89a".utf8)) == nil && SafePicture.kind(of: Data()) == nil)
    }
}
