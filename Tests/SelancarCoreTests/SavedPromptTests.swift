import Foundation
import Testing
@testable import SelancarCore

struct SavedPromptTests {
    @Test(arguments: [
        ("https://mail.google.com/mail/u/0", true), ("https://MAIL.google.com", true), ("https://google.com", false),
        ("https://mail.google.com.bad.example/", false), ("https://notmail.google.com", false),
        ("https://bad.example/?u=mail.google.com", false), ("https://mail.google.com@bad.example/", false),
        ("javascript:mail.google.com", false),
    ])
    func `only the site itself is inside`(address: String, isInside: Bool) {
        #expect(SavedPrompt.isInside(URL(string: address)!, ["mail.google.com"]) == isInside)
    }

    @Test func `a port has to be the same`() {
        #expect(SavedPrompt.isInside(URL(string: "http://127.0.0.1:81/")!, ["127.0.0.1:81"]))
        #expect(!SavedPrompt.isInside(URL(string: "http://127.0.0.1:82/")!, ["127.0.0.1:81"]))
    }

    @Test func `every ready one has a site and says what it leaves alone`() {
        #expect(Set(SavedPrompt.ready.map(\.id)).count == SavedPrompt.ready.count)
        for prompt in SavedPrompt.ready {
            #expect(!prompt.sites.isEmpty && prompt.app != nil)
            #expect(!prompt.title.hasPrefix("Draft") || prompt.text.contains("do not send it"), "\(prompt.title)")
        }
    }
}
