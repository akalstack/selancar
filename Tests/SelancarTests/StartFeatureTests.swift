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
