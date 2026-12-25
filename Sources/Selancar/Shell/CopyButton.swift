import AppKit
import SelancarCore
import SwiftUI

enum Clipboard {
    /// Tests have their own, so that nobody's clipboard changes.
    static var board = NSPasteboard.general

    /// - Returns: False when the clipboard did not take it.
    @discardableResult static func take(_ text: String) -> Bool {
        board.clearContents()
        return board.setString(text, forType: .string)
    }

    static func take(_ item: NSPasteboardItem) -> Bool {
        board.clearContents()
        return board.writeObjects([item])
    }
}

/// Whether something was copied just now.
@Observable
final class CopyMark {
    private(set) var isCopied = false
    @ObservationIgnored private var forgetting: Task<Void, Never>?
    @ObservationIgnored private let pause: () async throws -> Void

    init(pause: @escaping () async throws -> Void = { try await Task.sleep(for: .seconds(2)) }) { self.pause = pause }

    /// Copying once more starts the time again.
    func show(fade: Animation? = nil) {
        withAnimation(fade) { isCopied = true }
        AccessibilityNotification.Announcement(say("Copied")).post()
        forgetting?.cancel()
        forgetting = Task { [weak self, pause] in
            guard (try? await pause()) != nil, !Task.isCancelled else { return }
            withAnimation(fade) { self?.isCopied = false }
        }
    }
}

/// Every button that copies: for a moment it shows that it worked, and only when it did.
struct Copying<Drawn: View>: View {
    let copy: () async -> Bool
    @ViewBuilder let drawn: (_ isCopied: Bool, _ press: @escaping () -> Void) -> Drawn
    @State private var mark = CopyMark()
    @Environment(MotionSettings.self) private var motion: MotionSettings?

    var body: some View {
        drawn(mark.isCopied) { Task { if await copy() { mark.show(fade: motion?.fade) } } }
    }
}

/// With a symbol. It turns into a check in the same place.
struct CopyButton: View {
    let label: String
    var size: CGFloat = ShellLayout.button
    var iconSize: CGFloat = 14
    var reach = ShellLayout.buttonReach
    let copy: () -> Bool

    var body: some View {
        Copying(copy: copy) { isCopied, press in
            IconButton(
                symbol: "square.on.square", label: isCopied ? say("Copied") : label, size: size, iconSize: iconSize,
                isDone: isCopied,
                reach: reach, action: press)
        }
    }
}

/// The words of a button that copies. It has room for both from the start, so its width stays.
struct CopyWords: View {
    let title: String
    let isCopied: Bool

    var body: some View {
        ZStack {
            Text(title).opacity(isCopied ? 0 : 1)
            Text(say("Copied")).opacity(isCopied ? 1 : 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isCopied ? say("Copied") : title)
    }
}
