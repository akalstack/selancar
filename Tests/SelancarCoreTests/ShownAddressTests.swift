import Foundation
import SelancarCore
import Testing

@Suite struct ShownAddressTests {
    @Test(arguments: [
        ("https://waves.example/", "https://", "waves.example/"),
        ("https://www.waves.example/tides?day=2#noon", "https://www.", "waves.example/tides?day=2#noon"),
        ("http://127.0.0.1:8124/waves", "http://", "127.0.0.1:8124/waves"),
        ("file:///tmp/waves.html", "", "file:///tmp/waves.html"),
        ("https://finn:secret@waves.example/", "", "https://finn:secret@waves.example/"),
    ])
    func `an address begins with its site, and nothing of it is lost`(address: String, hidden: String, text: String) throws {
        let url = try #require(URL(string: address))
        let shown = ShownAddress(url)
        #expect(shown.hidden == hidden && shown.text == text)
        #expect(shown.whole(of: shown.text) == address)
        if !hidden.isEmpty { #expect(shown.text.hasPrefix(url.siteName), "the name stays where it is") }
    }

    @Test func `what is hidden belongs only to the same site`() {
        let shown = ShownAddress(URL(string: "http://www.waves.example/tides"))
        #expect(shown.whole(of: "waves.example/storms") == "http://www.waves.example/storms")
        for other in ["waves.example.evil.example", "waves.examples", "waves.example tides", "waves", ""] {
            #expect(shown.whole(of: other) == other)
        }
        #expect(ShownAddress(nil).whole(of: "waves") == "waves")
    }
}
