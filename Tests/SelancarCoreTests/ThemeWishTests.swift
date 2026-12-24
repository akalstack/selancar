import Foundation
import Testing

@testable import SelancarCore

/// A theme in the words of an AI, which may say anything.
@Suite struct ThemeWishTests {
    @Test func `an answer with words around it is read, and its colors, letters and corners are worn`() throws {
        let answer = """
            Here it is:
            ```json
            {"name": "Harbor", "color": "#336699", "font": "serif", "icons": "Thin", "corners": "round",
             "pictures": {"new_tab": "A harbor at night", "sidebar": "Rain", "figure": "A lamp"}}
            ```
            """
        let wish = try #require(ThemeWish(answer: answer)), look = wish.applied(to: .standard)
        #expect(wish.name == "Harbor" && look.colors == .own(Blend(Shade(0x336699))))
        #expect(look.style.font.name == "Serif" && look.style.icons == .thin && look.style.corners == 1.5)
        #expect(wish.toMake.map(\.spot) == [.place(.newTab), .place(.sidebar), .figure])
        #expect(look.pictures.isEmpty && look.newTab.picture == nil, "nothing is taken away before the new one is there")
    }

    @Test(arguments: [
        "", "No.", "{}", "[1]", "{\"color\": \"url(https://a.example)\"}", "{\"pictures\": {\"passwords\": \"A lock\"}}",
    ])
    func `an answer without a theme is none`(_ answer: String) { #expect(ThemeWish(answer: answer) == nil) }

    @Test func `what makes no sense is left out and the rest still works`() throws {
        let answer = ##"{"color": "#0af", "font": "../../etc/passwd; x", "icons": "skulls", "corners": "1e999", "pictures": 7}"##
        let look = try #require(ThemeWish(answer: answer)).applied(to: .standard)
        #expect(look.colors == .own(Blend(Shade(0x00aaff))) && look.style == Look.standard.style)
        #expect(ThemeWish(corners: "-40").applied(to: .standard).style.corners >= 0)
        #expect(ThemeWish(corners: "nan").isEmpty)
    }

    @Test func `the words for a picture have a sensible length and one line`() throws {
        let wish = ThemeWish(pictures: ["new_tab": "A sea\n\n" + String(repeating: "wave ", count: 900)])
        let shows = try #require(wish.toMake.first?.shows)
        #expect(shows.count <= ThemeWish.mostWords && !shows.contains("\n") && shows.hasPrefix("A sea wave"))
    }

    @Test func `an empty text takes a picture away`() {
        var look = Look.standard
        look.figure = ThemeFigure(file: "a.png", size: 1)
        #expect(ThemeWish(pictures: ["figure": " "]).applied(to: look).figure == nil)
        #expect(ThemeWish(colors: ["#fff"]).applied(to: look).figure != nil)
    }

    @Test func `a drawing is found in an answer, and one with a script is refused`() throws {
        let good = "Sure!\n<svg viewBox=\"0 0 10 10\"><rect width=\"10\" height=\"10\" fill=\"#f00\"/></svg>\nDone."
        #expect(try ThemeWish.drawing(in: good).picture(width: 10, height: 10) != nil)
        #expect(throws: ThemeDrawing.Problem.self) { try ThemeWish.drawing(in: "I can't draw.") }
    }

    @Test func `the look in words has a color an AI can write back`() {
        var look = Look.standard
        look.colors = .own(Blend(Shade(0x0000ff)))
        #expect(look.inWords.contains("#0000ff") && look.inWords.hasSuffix("no pictures."))
    }
}

/// What Wikimedia Commons answers.
@Suite struct FreePictureTests {
    private func page(
        _ title: String = "File:Harbor.jpg", index: Int = 1, license: String = "cc-by-sa-4.0", name: String = "CC BY-SA 4.0",
        artist: String = "<a href=\\\"x\\\">Ann &amp; Bo</a>", width: Int = 4000, height: Int = 2500,
        file: String = "https://upload.wikimedia.org/a.jpg", more: String = ""
    ) -> String {
        """
        {"title": "\(title)", "index": \(index), "imageinfo": [{"url": "\(file)", "thumburl": "\(file)", "mime": "image/jpeg",
          "descriptionurl": "https://commons.wikimedia.org/wiki/File:Harbor.jpg", "width": \(width), "height": \(height),
          "extmetadata": {"License": {"value": "\(license)"}, "LicenseShortName": {"value": "\(name)"},
            "Artist": {"value": "\(artist)"}\(more)}}]}
        """
    }

    private func read(_ pages: String..., isWide: Bool = true) -> [FreePicture] {
        FreePicture.read(Data(#"{"query": {"pages": [\#(pages.joined(separator: ","))]}}"#.utf8), isWide: isWide)
    }

    @Test func `the best match comes first, with its maker and license in plain words`() throws {
        let found = read(page("File:Second.jpg", index: 2), "7", page())
        #expect(found.map(\.title) == ["Harbor", "Second"])
        let credit = try #require(found.first).credit
        #expect(credit.maker == "Ann & Bo" && credit.license == "CC BY-SA 4.0")
        #expect(credit.address == "https://commons.wikimedia.org/wiki/File:Harbor.jpg")
    }

    @Test(arguments: ["cc-by-nc-4.0", "cc-by-nd-3.0", "gfdl", "fair use", ""])
    func `a license that does not let everybody change it is left out`(_ license: String) {
        #expect(read(page(license: license)).isEmpty)
    }

    @Test func `without a maker only what needs none is taken`() {
        #expect(read(page(artist: "")).isEmpty)
        #expect(read(page(license: "cc0", artist: "")).first?.license == "CC0")
    }

    @Test func `other hosts, small pictures, the wrong shape and rights of others are left out`() {
        #expect(read(page(file: "https://upload.wikimedia.org.evil.example/a.jpg")).isEmpty)
        #expect(read(page(file: "http://upload.wikimedia.org/a.jpg")).isEmpty)
        #expect(read(page(width: 700, height: 500)).isEmpty && read(page(width: 1000, height: 3000)).isEmpty)
        #expect(read(page(width: 1000, height: 3000), isWide: false).count == 1)
        #expect(read(page(more: #", "Restrictions": {"value": "personality"}"#)).isEmpty)
    }

    @Test func `a search holds only words and goes to one place`() throws {
        let address = try #require(FreePicture.search("a harbor: \"night\" & rain | insource:/x/"))
        #expect(address.host() == "commons.wikimedia.org" && address.scheme == "https")
        let words = URLComponents(url: address, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "gsrsearch" }?
            .value
        #expect(words == "a harbor night rain insource x filetype:bitmap")
        #expect(FreePicture.search("…!") == nil)
    }
}
