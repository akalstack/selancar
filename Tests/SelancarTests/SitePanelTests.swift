import AppKit
import SelancarCore
import SelancarEngine
import SelancarWebKit
import SwiftUI
import Testing

@testable import Selancar

extension AppTests {
    /// What opens below the icon of the site in the address bar.
    @Suite struct SitePanelTests {
        private let shell: ShellModel
        private let window: BrowserWindow
        private let engine = BlankEngine()
        private var panel: SitePanelModel { shell.sitePanel }
        private var rules: SiteRules { shell.space.sites.rules }

        init() { (shell, window) = testWindow(engine: engine) }

        private func open(_ address: String) async throws {
            shell.store.open(try #require(URL(string: address)), from: .keyboard)
            await window.rest()
        }

        /// The view that gets a click there, from where the icon and the name of the site begin.
        private func press(_ x: CGFloat) throws {
            let stage = window.stage, bar = stage.layout.addressBar
            let point = CGPoint(x: bar.minX + shell.addressStart(in: bar.width) + x, y: bar.midY)
            let view = try #require(stage.hitTest(stage.convert(point, to: stage.superview)))
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(
                    NSEvent.mouseEvent(
                        with: type, location: stage.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                type == .leftMouseDown ? view.mouseDown(with: event) : view.mouseUp(with: event)
            }
        }

        @Test func `a click on the icon tells about the site, and one on the name opens the address`() async throws {
            try await open("https://www.waves.example/tides")
            try press(20)
            #expect(panel.site?.name == "waves.example" && panel.site?.connection == .encrypted)
            #expect(!shell.bar.isOpen)
            await window.rest()
            #expect(panel.height > 60, "it is there to be read")
            let icon = try #require(window.stage.subviews.compactMap { $0 as? AddressBarView }.first).button
            let bar = window.stage.layout.addressBar, place = SitePanelView.frame(in: window.stage.layout, shell: shell)
            #expect(abs(place.minX - bar.minX - icon.frame.minX) < 10 && place.minY > bar.maxY, "right below the icon")
            #expect(!window.stage.addressHead.isGliding, "nothing moves")
            #expect(icon.isChosen && !icon.isHidden, "the icon shows what it belongs to")
            try press(20)
            #expect(!panel.isOpen, "the same click closes it")

            try press(20)
            try press(60)
            #expect(shell.bar.isOpen && !panel.isOpen, "only one of them is open")
        }

        @Test func `only what the site asked for is listed, and every answer can be changed`() async throws {
            shell.space.sites.change {
                $0.set(true, [.camera], for: "https://waves.example")
                $0.set(false, [.location], for: "https://waves.example")
                $0.set(true, [.microphone], for: "https://other.example")
            }
            try await open("https://waves.example/")
            shell.perform(.showSite, from: .keyboard)
            #expect(panel.kinds == [.camera, .location])

            // With the keyboard: camera from Allow to Ask, then on to Block.
            #expect(panel.line == 0)
            #expect(shell.pressInSitePanel(.rightArrow))
            #expect(rules.answer("https://waves.example", [.camera]) == nil)
            #expect(panel.kinds == [.camera, .location], "it stays in the list, so it can be changed back")
            _ = shell.pressInSitePanel(.rightArrow)
            #expect(rules.answer("https://waves.example", [.camera]) == false && panel.hasChanged)
            #expect(rules.answer("https://other.example", [.microphone]) == true, "another site is not touched")
        }

        @Test func `a site is cleared only after a second click`() async throws {
            try await open("https://waves.example/")
            shell.toggleSitePanel(from: .pointer)
            panel.isAsking = true
            _ = shell.pressInSitePanel(.return)
            #expect(engine.cleared.isEmpty, "Return alone never clears")
            _ = shell.pressInSitePanel(.escape)
            #expect(!panel.isAsking && panel.isOpen, "Escape takes back the question first")
            shell.clearSite()
            try await until("the site to be cleared") { panel.kept?.isEmpty == true && !panel.isClearing }
            #expect(engine.cleared == ["waves.example"])
            _ = shell.pressInSitePanel(.escape)
            #expect(!panel.isOpen)
        }

        @Test func `it names what is really cleared, which can be more than the part in view`() async throws {
            try await open("https://mail.waves.example/")
            shell.toggleSitePanel(from: .pointer)
            try await until("the count") { panel.kept != nil }
            #expect(panel.question == "You will be signed out of waves.example.")
        }

        @Test func `the system's engine says how far clearing goes`() async throws {
            let (shell, window) = testWindow(engine: WebKitEngine())
            shell.store.open(PretendAI.shared.pages.appending(path: "page/1"), from: .keyboard)
            let page = try #require(shell.store.activePage?.engine as? any PageActions)
            try await until("the page") { shell.store.activePage?.isLoading == false && shell.store.activePage?.title != "" }
            _ = try await page.run("localStorage.setItem('tide', 'high'); return ''", [:])
            shell.toggleSitePanel(from: .pointer)
            try await until("the count") { shell.sitePanel.kept?.isEmpty == false }
            let host = try #require(PretendAI.shared.pages.host())
            #expect(shell.sitePanel.question == "You will be signed out of \(host).")
            #expect(!shell.sitePanel.keptText.contains(host), "all of it is counted")
            await window.rest()
        }

        @Test func `a site finds no passkeys where they cannot work`() async throws {
            let (shell, window) = testWindow(engine: WebKitEngine())
            shell.store.open(PretendAI.shared.pages.appending(path: "page/1"), from: .keyboard)
            let page = try #require(shell.store.activePage?.engine as? any PageActions)
            try await until("the page") { shell.store.activePage?.isLoading == false && shell.store.activePage?.title != "" }
            // The page itself writes it down, because our own scripts live in a world of their own.
            let script = """
                const ask = document.createElement('script');
                ask.textContent = `document.title = isSecureContext + ' ' + ('PublicKeyCredential' in window) + ' '
                  + ('credentials' in navigator)`;
                document.head.append(ask);
                return '';
                """
            _ = try await page.run(script, [:])
            try await until("the answer", sees: { shell.store.activePage?.title ?? "" }) {
                shell.store.activePage?.title == "true false false"
            }
            // The first script of a frame, which runs before anything else of it.
            let frame = """
                const frame = document.createElement('iframe');
                frame.srcdoc = `<script>parent.document.title = 'frame ' + ('PublicKeyCredential' in window) + ' '
                  + ('credentials' in navigator)</` + `script>`;
                document.body.append(frame);
                return '';
                """
            _ = try await page.run(frame, [:])
            try await until("the answer of the frame", sees: { shell.store.activePage?.title ?? "" }) {
                shell.store.activePage?.title == "frame false false"
            }
            await window.rest()
        }

        @Test func `it never stands over another site`() async throws {
            try await open("https://waves.example/")
            let page = try #require(shell.store.activePage?.engine as? BlankPage)
            shell.toggleSitePanel(from: .pointer)
            await window.rest()
            page.load(try #require(URL(string: "https://waves.example/tides")))
            await window.rest()
            #expect(panel.isOpen, "the same site")
            page.load(try #require(URL(string: "http://waves.example/tides")))
            try await until("it to close") { !panel.isOpen }

            shell.toggleSitePanel(from: .pointer)
            #expect(panel.site?.connection == .open)
            page.fail(.couldNotLoad(page.state.url, reason: "No connection."))
            try await until("it to close for the message") { !panel.isOpen }

            shell.toggleSitePanel(from: .pointer)
            #expect(panel.site?.connection == .failed)
            try await open("https://other.example/")
            #expect(!panel.isOpen, "another tab")
        }

        @Test func `a page of an extension and a file have no permissions and nothing to clear`() async throws {
            let pages = [("chrome-extension://abc/page.html", SiteConnection.ofExtension), ("file:///tmp/a.html", .file)]
            for (address, connection) in pages {
                try await open(address)
                shell.toggleSitePanel(from: .pointer)
                #expect(panel.site?.connection == connection && panel.kinds.isEmpty && !panel.hasData)
            }
            shell.store.openNewTab(from: .keyboard)
            #expect(!panel.isOpen && shell.currentSite == nil, "a new tab is no site")
        }

        @Test func `the keyboard gets into it and back to the page`() async throws {
            try await open("https://waves.example/")
            shell.perform(.showSite, from: .keyboard)
            await window.rest()
            let view = try #require(window.firstResponder as? NSView)
            #expect(view !== shell.store.activePage?.engine.view, "it has the keyboard")
            shell.closeSitePanel()
            #expect(window.firstResponder !== view)
        }
    }
}
