import AppKit
import SwiftUI
import Testing

@testable import Selancar

extension AppTests {
    /// Somebody works on this Mac while the tests run.
    @Suite struct HandsOffTests {
        private var ours: Set<Int> { Set(NSApp.windows.filter(\.isVisible).map(\.windowNumber)) }

        /// Whose window a click would go to, where our windows are.
        private func takesClick(_ window: NSWindow) -> Bool {
            let frame = window.frame
            return [0.1, 0.5, 0.9].contains { part in
                let point = CGPoint(x: frame.minX + frame.width * part, y: frame.minY + frame.height * part)
                return ours.contains(NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0))
            }
        }

        @Test func `no window of a test takes a click or lies over another app`() async throws {
            let (_, window) = testWindow()
            let panel = NSPanel(
                contentRect: CGRect(x: 200, y: 300, width: 300, height: 200), styleMask: [.titled, .nonactivatingPanel],
                backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.orderFrontRegardless()
            let popover = NSPopover()
            popover.contentViewController = NSHostingController(rootView: Text("Low tide").frame(width: 200, height: 80))
            popover.show(relativeTo: CGRect(x: 400, y: 400, width: 10, height: 10), of: window.stage, preferredEdge: .maxY)
            let shown = NSApp.windows.filter(\.isVisible)
            #expect(shown.count >= 3)
            for one in shown {
                #expect(!takesClick(one), "\(type(of: one)) \(one.frame)")
            }
            #expect(window.level < .normal && panel.level < .normal)
            popover.close()
        }

        @Test func `a test never comes to the front`() async throws {
            let (_, window) = testWindow()
            NSApp.activate(ignoringOtherApps: true)
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            await window.rest()
            #expect(!NSApp.isActive)
            #expect(NSWorkspace.shared.frontmostApplication?.processIdentifier != getpid())
        }
    }
}
