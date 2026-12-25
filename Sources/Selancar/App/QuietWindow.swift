import AppKit

/// A window where a key nobody has a use for makes no sound. A web page hands back every key it did not keep for itself,
/// also Space and Return, and macOS would sound its alert each time.
class QuietWindow: NSWindow {
    private var lastKeyHadCommand = false

    override func sendEvent(_ event: NSEvent) {
        KeyboardRing.shared.note(event)
        if event.type == .keyDown { lastKeyHadCommand = event.modifierFlags.contains(.command) }
        super.sendEvent(event)
    }

    /// Chromium already takes a shortcut when it is offered here, and hands it back later. Then nobody sends it as a key.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown { lastKeyHadCommand = event.modifierFlags.contains(.command) }
        return super.performKeyEquivalent(with: event)
    }

    /// A shortcut that does not exist still sounds: there somebody waits for something to happen.
    override func noResponder(for eventSelector: Selector) {
        if eventSelector == #selector(NSResponder.keyDown(with:)), !lastKeyHadCommand { return }
        super.noResponder(for: eventSelector)
    }
}
