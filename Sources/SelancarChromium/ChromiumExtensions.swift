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
                        icon: found.icon.image.map { NSImage(cgImage: $0, size: NSSize(width: 28, height: 28)) },
                        badge: found.badge.map { String(cString: $0) } ?? "", hasPanel: found.has_panel,
                        access: ExtensionAccess(found.access), canChangeAccess: found.can_change_access)
                    Box<[ExtensionButton]>.from(context).value.append(button)
                }, Unmanaged.passUnretained(list).toOpaque())
        }
        return list.value
    }

    public func pressExtension(_ id: String, in window: NSWindow) {
        guard let row = row(window) else { return }
        // Whoever uses it wants to hear from it again.
        for page in row.order where page.refusedDriver == id { page.refusedDriver = nil }
        bridge.extension_press(row.id, id)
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
    public func openSidePanel(_ id: String, in window: NSWindow) {
        if let row = row(window) { bridge.side_panel_open(row.id, id) }
    }
    public func coverSidePanel(_ isCovered: Bool, in window: NSWindow) {
        if let row = row(window) { bridge.side_panel_cover(row.id, isCovered) }
    }
    public func setAccess(_ access: ExtensionAccess, of id: String, in window: NSWindow) {
        if let row = row(window) { bridge.extension_set_access(row.id, id, access.number) }
    }
    public func stopDriving(_ id: String, on page: any PageEngine) {
        guard let page = page as? ChromiumPage, page.id != 0 else { return }
        if page.state.driver?.state == .wanted {
            page.refusedDriver = id
            page.driven(by: nil, extension: id)
        } else {
            bridge.extension_stop_driving(page.id, id)
        }
    }
    public func allowDriving(_ id: String, on page: any PageEngine) {
        guard let page = page as? ChromiumPage, page.id != 0 else { return }
        bridge.extension_allow_driving(page.id, id)
        page.driven(by: nil, extension: id)
    }
}

extension ExtensionAccess {
    fileprivate init(_ access: SelancarSiteAccess) {
        self =
            switch access {
            case SELANCAR_SITE_ON_CLICK: .onClick
            case SELANCAR_SITE_READS: .reads
            case SELANCAR_SITE_READS_ALL: .readsAll
            case SELANCAR_SITE_OFF: .off
            default: .none
            }
    }

    fileprivate var number: SelancarSiteAccess {
        switch self {
        case .none: SELANCAR_SITE_NONE
        case .onClick: SELANCAR_SITE_ON_CLICK
        case .reads: SELANCAR_SITE_READS
        case .readsAll: SELANCAR_SITE_READS_ALL
        case .off: SELANCAR_SITE_OFF
        }
    }
}

extension ExtensionQuestion {
    fileprivate struct About: Decodable {
        let name: String
        let drives: Bool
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
            icon: icon.map { NSImage(cgImage: $0, size: NSSize(width: 32, height: 32)) }, drives: about.drives, page: page)
    }
}
