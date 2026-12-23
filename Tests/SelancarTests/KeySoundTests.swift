import AppKit
import ObjectiveC
import SelancarCore
import SelancarEngine
import SelancarWebKit
import SwiftUI
import Testing

@testable import Selancar

/// Counts the alert sound macOS makes for a key nobody wanted, without making it.
@MainActor private enum KeySound {
    static var count = 0
    /// The one window that counts as the key window, which macOS only gives to the app in front. WebKit hands a key back
    /// through the app, and it would be lost on its way.
    static weak var keyWindow: NSWindow?

    static let listen: Void = {
        let selector = #selector(NSResponder.noResponder(for:))
        guard let method = class_getInstanceMethod(NSWindow.self, selector) else { return }
        let counts: @convention(block) (NSObject, Selector) -> Void = { _, wanted in
            if wanted == #selector(NSResponder.keyDown(with:)) { MainActor.assumeIsolated { count += 1 } }
        }
        class_replaceMethod(NSWindow.self, selector, imp_implementationWithBlock(counts), method_getTypeEncoding(method))

        let send = #selector(NSApplication.sendEvent(_:))
        guard let method = class_getInstanceMethod(NSApplication.self, send) else { return }
        typealias Send = @convention(c) (NSApplication, Selector, NSEvent) -> Void
        let usual = unsafeBitCast(method_getImplementation(method), to: Send.self)
        let delivers: @convention(block) (NSApplication, NSEvent) -> Void = { app, event in
            let isKey = event.type == .keyDown, number = event.windowNumber
            let window = MainActor.assumeIsolated { isKey && keyWindow?.windowNumber == number ? keyWindow : nil }
            guard let window else { return usual(app, send, event) }
            _ = window.perform(#selector(NSWindow.sendEvent(_:)), with: event)
        }
        method_setImplementation(method, imp_implementationWithBlock(delivers))
    }()
}

extension AppTests {
    /// A key that a page or a surface has no use for makes no sound.
    @Suite struct KeySoundTests {
        private let shell: ShellModel
        private let window: BrowserWindow

        init() {
            KeySound.listen
            (shell, window) = testWindow(engine: WebKitEngine())
            KeySound.keyWindow = window
        }

        private func press(_ key: String, _ code: UInt16, _ modifiers: NSEvent.ModifierFlags = [], in window: NSWindow) throws {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                window.sendEvent(
                    try #require(
                        NSEvent.keyEvent(
                            with: type, location: .zero, modifierFlags: modifiers,
                            timestamp: ProcessInfo.processInfo.systemUptime,
                            windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
                            isARepeat: false, keyCode: code)))
            }
        }

        private static let keys: [(String, UInt16)] = [(" ", 49), ("\r", 36), ("j", 38), ("\u{1B}", 53)]

        private func openPage() async throws -> any PageActions & PageEngine {
            let tab = shell.store.open(PretendAI.shared.pages.appending(path: "waves"), from: .keyboard)
            try await until("the page") {
                let state = shell.store.models[tab]?.page?.engine.state
                return state?.isLoading == false && state?.title.isEmpty == false
            }
            await window.rest()
            let page = try #require(shell.store.activePage?.engine as? any PageActions & PageEngine)
            #expect(window.makeFirstResponder(page.view))
            return page
        }

        /// How many keys the page has heard of so far.
        private func heard(_ page: any PageActions) async throws -> String {
            "\(try await page.run("return String(window.heard)", [:]) ?? "")"
        }

        @Test(arguments: ["", "document.title = event.key", "document.body.focus()"])
        func `a key makes no sound on a page, whether it uses the key or not`(use: String) async throws {
            let page = try await openPage()
            _ = try await page.run(
                "window.heard = 0; document.addEventListener('keydown', event => { window.heard += 1; \(use) }); return ''", [:])
            KeySound.count = 0
            for (index, (key, code)) in Self.keys.enumerated() {
                try press(key, code, in: window)
                try await until("the page to hear \(code)") { (try? await heard(page)) == "\(index + 1)" }
            }
            // WebKit hands a key back only after the page is done with it.
            try await Task.sleep(for: .milliseconds(200))
            #expect(KeySound.count == 0)
        }

        @Test func `Escape in a text field of a page makes no sound`() async throws {
            let page = try await openPage()
            _ = try await page.run(
                """
                window.heard = 0; document.addEventListener('keydown', () => window.heard += 1);
                const field = document.createElement('input'); document.body.prepend(field); field.focus(); return ''
                """, [:])
            KeySound.count = 0
            try press("\u{1B}", 53, in: window)
            try await until("the page to hear it") { (try? await heard(page)) == "1" }
            try await Task.sleep(for: .milliseconds(200))
            #expect(KeySound.count == 0)
        }

        @Test func `the sidebar and an empty tab make no sound either`() async throws {
            await window.rest()
            KeySound.count = 0
            for (key, code) in Self.keys {
                window.makeFirstResponder(nil)
                try press(key, code, in: window)
                window.makeFirstResponder(window.stage.tabs)
                try press(key, code, in: window)
            }
            #expect(KeySound.count == 0)
        }

        @Test func `Settings and the Library make no sound`() async throws {
            let other = QuietWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: false)
            other.isReleasedWhenClosed = false
            KeySound.count = 0
            for (key, code) in Self.keys { try press(key, code, in: other) }
            #expect(KeySound.count == 0)
        }

        @Test func `a shortcut that does not exist still sounds`() async throws {
            _ = try await openPage()
            window.makeFirstResponder(nil)
            KeySound.count = 0
            try press("j", 38, [.command, .control, .option], in: window)
            try await until("the sound") { KeySound.count == 1 }
        }
    }
}
