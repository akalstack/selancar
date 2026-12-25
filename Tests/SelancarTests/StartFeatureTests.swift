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

        @Test func `without AI nothing below the input needs it`() async throws {
            try await until("every feature") { shell.startFeatures == StartFeature.allCases }
            shell.ai.set(.none)
            #expect(!shell.startFeatures.contains(.skills) && !shell.startFeatures.contains(.tasks))
            #expect(!shell.startFeatures.contains(.routines))
        }
    }
}
