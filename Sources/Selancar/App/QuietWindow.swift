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

    /// A shortcut that does not exist still sounds: there somebody waits for something to happen.
    override func noResponder(for eventSelector: Selector) {
        if eventSelector == #selector(NSResponder.keyDown(with:)), !lastKeyHadCommand { return }
        super.noResponder(for: eventSelector)
    }
}
