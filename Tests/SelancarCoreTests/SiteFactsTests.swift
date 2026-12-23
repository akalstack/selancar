import Foundation
import SelancarCore
import Testing

@Suite struct SiteFactsTests {
    @Test(arguments: [
        ("https://waves.example/", SiteConnection.encrypted), ("http://waves.example/", .open),
        ("http://127.0.0.1:80/", .thisMac),
        ("HTTP://LOCALHOST/", .thisMac), ("file:///tmp/a.html", .file), ("chrome-extension://abc/page.html", .ofExtension),
        ("about:blank", .none),
    ])
    func `the connection is told by how the page came here`(address: String, connection: SiteConnection) {
        #expect(SiteConnection(URL(string: address)) == connection)
        #expect(connection.isWarning == (connection == .open))
        #expect(SiteConnection(URL(string: address), hasFailed: true) == .failed, "nothing is claimed about a page that failed")
    }

    @Test func `what a site keeps is said in a few words`() {
        #expect(KeptData(cookies: 0).text == "Nothing kept" && KeptData(cookies: 0, bytes: 0).isEmpty)
        #expect(KeptData(cookies: 1).text == "1 cookie")
        #expect(KeptData(cookies: 12, bytes: 3_400_000).text.hasPrefix("12 cookies, 3"))
        #expect(!KeptData(cookies: 0, bytes: 5000).text.contains("cookie"))
    }

    @Test(arguments: [760.0, 1280, 2560], TabLayout.allCases)
    func `the panel of a site opens below its icon and stays in the window`(width: Double, tabs: TabLayout) {
        for height in [420.0, 900] {
            let layout = ShellLayout(
                window: CGSize(width: width, height: height), tabs: tabs, isSidebarOpen: true, isAssistantOpen: false)
            let panel = layout.sitePanel(size: CGSize(width: 320, height: 500))
            #expect(CGRect(origin: .zero, size: layout.window).contains(panel))
            #expect(panel.minX == layout.addressBar.minX && panel.minY > layout.addressBar.maxY)
        }
    }
}
