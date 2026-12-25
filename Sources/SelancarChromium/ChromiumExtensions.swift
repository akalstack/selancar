import AppKit
import CSelancarBridge
import SelancarEngine

extension ChromiumEngine: ExtensionEngine {
    public func setExtensionDelegate(_ delegate: any ExtensionEngineDelegate, in window: NSWindow) {
        row(window)?.extensionDelegate = delegate
    }

    public func extensionButtons(in window: NSWindow) -> [ExtensionButton] {
        guard let row = row(window) else { return [] }
        let list = Box<[ExtensionButton]>([])
        withExtendedLifetime(list) {
            bridge.extensions_visit(
                row.id,
                { context, found in
                    guard let found = found?.pointee else { return }
                    let button = ExtensionButton(
                        id: String(cString: found.id), name: String(cString: found.name),
                        tooltip: String(cString: found.tooltip), isEnabled: found.enabled,
                        icon: found.icon.image.map { NSImage(cgImage: $0, size: NSSize(width: 28, height: 28)) })
                    Box<[ExtensionButton]>.from(context).value.append(button)
                }, Unmanaged.passUnretained(list).toOpaque())
        }
        return list.value
    }

    public func pressExtension(_ id: String, in window: NSWindow) {
        if let row = row(window) { bridge.extension_press(row.id, id) }
    }
    public func closeExtensionPopup(in window: NSWindow) { if let row = row(window) { bridge.popup_close(row.id) } }

    public func loadExtension(at folder: URL) async -> String? {
        await ready()
        do {
            _ = try await answer { bridge.extension_load(id, folder.path, $0, $1) }
            return nil
        } catch {
            return error.reason
        }
    }

    public func reply(to question: ExtensionQuestion.ID, _ isAllowed: Bool) { bridge.extension_answer(question, isAllowed) }

    public func installedExtensions() async throws(PageControlError) -> [InstalledExtension] {
        await ready()
        let text = try await answer { bridge.extensions_list(id, $0, $1) }
        do { return try JSONDecoder().decode([InstalledExtension].self, from: Data(text.utf8)) } catch {
            throw PageControlError(reason: say("The answer could not be read."))
        }
    }

    public func setExtension(_ id: String, isOn: Bool) { bridge.extension_set_enabled(self.id, id, isOn) }
    public func setExtension(_ id: String, isPrivateAllowed: Bool) {
        bridge.extension_set_private(self.id, id, isPrivateAllowed)
    }
    public func setExtension(_ id: String, keys: String, for command: String) {
        bridge.extension_set_shortcut(self.id, id, command, keys)
    }
    public func removeExtension(_ id: String) { bridge.extension_remove(self.id, id) }

    public func pressKeys(_ event: NSEvent, in window: NSWindow) -> Bool {
        guard event.type == .keyDown, let row = row(window) else { return false }
        return bridge.extensions_key(row.id, Unmanaged.passUnretained(event).toOpaque())
    }
    public func closeSidePanel(in window: NSWindow) { if let row = row(window) { bridge.side_panel_close(row.id) } }
}

extension ExtensionQuestion {
    fileprivate struct About: Decodable {
        let name: String
        let permissions: [ExtensionPermission]
    }

    init?(id: UInt64, _ kind: SelancarExtensionQuestion, about: String, icon: CGImage?, page: ChromiumPage?) {
        guard let about = try? JSONDecoder().decode(About.self, from: Data(about.utf8)) else { return nil }
        let kind: Kind =
            switch kind {
            case SELANCAR_EXTENSION_ENABLE: .turnOn
            case SELANCAR_EXTENSION_ALLOW_MORE: .allowMore
            default: .install
            }
        self.init(
            id: id, kind: kind, name: about.name, permissions: about.permissions,
            icon: icon.map { NSImage(cgImage: $0, size: NSSize(width: 32, height: 32)) }, page: page)
    }
}
