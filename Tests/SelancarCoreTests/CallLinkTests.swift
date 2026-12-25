import Foundation
import Testing

@testable import SelancarCore

/// Whoever sends an invitation writes the link, so only exact addresses of known services count.
@Suite struct CallLinkTests {
    private func service(_ text: String) -> String? { URL(string: text).flatMap(CallLink.init)?.service }

    @Test func `links of known services are named by us`() {
        #expect(service("https://meet.google.com/abc-defg-hij") == "Google Meet")
        #expect(service("https://us02web.zoom.us/j/123?pwd=x") == "Zoom")
        #expect(service("https://teams.microsoft.com/l/meetup-join/19%3ameeting") == "Microsoft Teams")
    }

    @Test(arguments: [
        "http://meet.google.com/abc", "https://meet.google.com.evil.example/abc", "https://meet.google.com@evil.example/abc",
        "https://evil.example/meet.google.com/abc", "https://meet.google.com:8443/abc", "https://notzoom.us/j/1",
        "https://zoom.us/rec/1", "https://zoom.us/j/../rec/1", "https://xn--zoom-0qa.us/j/1", "javascript:alert(1)",
        "file:///etc/hosts", "zoommtg://zoom.us/join", "https://meet.google.com/",
        "https://meet.google.com/linkredirect?dest=https://evil.example", "https://meet.jit.si/a/b", "https://whereby.com/",
    ])
    func `everything else is no call`(address: String) {
        #expect(service(address) == nil)
    }

    @Test func `the first call in the words of an event is taken, and no other link`() {
        let notes = "Agenda: https://evil.example/zoom.us/j/1 and then https://zoom.us/j/42"
        #expect(CallLink.first(in: nil, "Room 3", notes)?.url.absoluteString == "https://zoom.us/j/42")
        #expect(CallLink.first(in: URL(string: "https://evil.example"), nil, nil) == nil)
    }
}
