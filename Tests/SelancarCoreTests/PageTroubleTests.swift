import SelancarCore
import Testing

struct PageTroubleTests {
    private func trouble(_ reason: String) -> PageTrouble {
        PageTrouble(reason: reason) { [-1009: "Kein Internet.", -1003: "Kein Server.", -1202: "Kein Vertrauen."][$0] }
    }

    @Test(arguments: [
        ("ERR_INTERNET_DISCONNECTED", PageTrouble.offline), ("ERR_NAME_NOT_RESOLVED", .notFound),
        ("ERR_CONNECTION_REFUSED", .silent), ("net::ERR_TIMED_OUT", .silent), ("ERR_CERT_DATE_INVALID", .notPrivate),
        ("ERR_SSL_PROTOCOL_ERROR", .notPrivate),
        ("ERR_PROXY_CONNECTION_FAILED", .proxy), ("ERR_TUNNEL_CONNECTION_FAILED", .proxy),
        ("ERR_SOCKS_CONNECTION_FAILED", .proxy), ("ERR_TOO_MANY_REDIRECTS", .other), ("", .other),
    ])
    func `a name of Chromium says what is wrong`(_ reason: String, _ expected: PageTrouble) {
        #expect(trouble(reason) == expected)
    }

    @Test func `a sentence of macOS is understood in every language`() {
        #expect(trouble("Kein Internet.") == .offline)
        #expect(trouble("Kein Server.") == .notFound)
        #expect(trouble("Kein Vertrauen.") == .notPrivate)
        #expect(trouble("Etwas anderes.") == .other)
    }

    @Test func `only the name itself is shown, without what stands around it`() {
        #expect(PageTrouble.name(in: "net::ERR_TIMED_OUT (the site)") == "ERR_TIMED_OUT")
        #expect(PageTrouble.name(in: "The request timed out.") == nil)
    }
}
