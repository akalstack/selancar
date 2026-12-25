import AppKit
import SelancarCore
import SwiftUI
import Testing

@testable import Selancar

extension AppTests {
    /// What stands below the input of a new tab.
    @Suite struct StartFeatureTests {
        let shell: ShellModel
        let window: BrowserWindow

        init() {
            Preferences.useScratch()
            (shell, window) = testWindow(ai: .temporary(api: PretendAI.shared.api))
            shell.ai.set(.all)
        }

        @Test func `skills open in the input of the same tab, and the rest where it always is`() async throws {
            try await until("every feature") { shell.startFeatures == StartFeature.allCases }
            let tab = shell.store.activeID
            shell.open(.skills)
            #expect(shell.picker.kind == .skills && shell.store.activeID == tab)
            shell.open(.skills)
            #expect(!shell.picker.isOpen, "a second click closes it")
            shell.open(.tasks)
            #expect(shell.isListOpen)
            shell.open(.gallery)
            try await until("the Gallery") { shell.store.activePage?.url?.isOwnPage == true }
        }

        @Test func `the logo stands still, also when its window gets the keyboard`() async throws {
            func logos(_ view: NSView) -> [LogoLayerView] {
                (view as? LogoLayerView).map { [$0] } ?? view.subviews.flatMap(logos)
            }
            let content = try #require(window.contentView)
            try await until("the logo") { !logos(content).isEmpty }
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            #expect(logos(content).allSatisfy { $0.motion == .still && !$0.isPlaying })
        }

        private func pictures(_ view: NSView) -> [FeaturePictureView] {
            (view as? FeaturePictureView).map { [$0] } ?? view.subviews.flatMap(pictures)
        }

        @Test func `each feature has a picture that moves once, and not at all with Reduce Motion`() async throws {
            try await until("every feature") { shell.startFeatures == StartFeature.allCases }
            let content = try #require(window.contentView)
            try await until("the pictures") { Set(pictures(content).map(\.feature)) == Set(StartFeature.allCases) }
            #expect(pictures(content).allSatisfy { !$0.isPlaying }, "nothing moves by itself")
            for picture in pictures(content) {
                picture.isLit = false
                picture.isStill = true
                picture.isLit = true
                #expect(!picture.isPlaying)
            }
        }

        @Test func `a hand that trembles did not leave, and one that went away did`() {
            var rest = PictureRest()
            rest.pointerCameOrWent(at: .zero)
            #expect(!rest.isResting, "nobody clicked")
            rest.click(at: CGPoint(x: 100, y: 100))
            rest.pointerCameOrWent(at: CGPoint(x: 102, y: 99))
            #expect(rest.isResting)
            rest.pointerCameOrWent(at: CGPoint(x: 100, y: 180))
            #expect(!rest.isResting)
        }

        /// What a Mac would say, without touching this one.
        private final class PretendMac {
            var current = "chrome", installed: Set = ["chrome", "selancar"], says = true, asked: [String] = []
            var now = Date(timeIntervalSinceReferenceDate: 0)
            func system() -> DefaultBrowser.System {
                DefaultBrowser.System(
                    current: { .init(name: self.current.capitalized, id: self.current) },
                    isThere: { self.installed.contains($0) },
                    makeDefault: {
                        self.asked.append($0)
                        if self.says { self.current = $0 }
                    }, ownID: "selancar")
            }
        }

        @Test func `a week as the default browser ends with one question, and no is no`() async {
            let mac = PretendMac(), browser = DefaultBrowser(mac.system(), now: { mac.now })
            #expect(browser.line == .offer)
            mac.says = false
            await browser.tryForAWeek()
            #expect(browser.line == .offer && !browser.offer.isTrying, "macOS asked, and the answer was no")
            mac.says = true
            await browser.tryForAWeek()
            #expect(browser.isMine && browser.line == nil && browser.offer.isTrying)
            mac.now += DefaultBrowserOffer.week
            browser.look()
            #expect(browser.line == .keep(.init(name: "Chrome", id: "chrome")))
            await browser.goBack()
            #expect(mac.current == "chrome" && browser.line == nil && mac.asked == ["selancar", "selancar", "chrome"])
        }

        @Test func `pins chosen in setup are in the picture at once and in the window at its end`() throws {
            let setup = SetupModel(shell: shell), sites = Array(KnownSite.all.prefix(3))
            #expect(setup.steps.contains(.pins) && setup.pins.isEmpty, "none is chosen for them")
            for site in sites { setup.toggle(site) }
            setup.toggle(sites[1])
            #expect(setup.tiles == [sites[0].name, sites[2].name])
            shell.space.search.choose(.ecosia)
            setup.leave()
            #expect(shell.store.tabs.pinned.map(\.url) == [sites[0].url, sites[2].url])
            #expect(shell.store.tabs.pinned.allSatisfy { shell.store.models[$0.id]?.page == nil }, "they sleep")
            #expect(!SetupModel(shell: shell).steps.contains(.pins), "who has some is not asked")
        }

        @Test(arguments: [CGSize(width: 1000, height: 640), CGSize(width: 1440, height: 900), CGSize(width: 2400, height: 1300)])
        func `the picture of the window runs off the right edge and has its shape`(size: CGSize) {
            let picture = SetupView.picture(in: size)
            #expect(picture.maxX > size.width && picture.minX > 376 && picture.minY > 0 && picture.maxY < size.height)
            #expect(abs(picture.width / picture.height - size.width / size.height) < 0.001)
        }

        @Test func `a test can never change the default browser of this Mac`() async {
            let before = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
            #expect(AppFolders.isApart && DefaultBrowser.System.mac.current() == nil && DefaultBrowser.shared.line == nil)
            await DefaultBrowser.shared.ask()
            #expect(NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) == before)
        }

        @Test func `without AI nothing below the input needs it`() async throws {
            try await until("every feature") { shell.startFeatures == StartFeature.allCases }
            shell.ai.set(.none)
            #expect(!shell.startFeatures.contains(.skills) && !shell.startFeatures.contains(.tasks))
            #expect(!shell.startFeatures.contains(.routines))
        }
    }
}
