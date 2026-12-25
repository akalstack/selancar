import Foundation

/// What a site can ask for.
public enum SitePermission: String, CaseIterable, Sendable, Codable, Identifiable {
    case camera, microphone, location, notifications
    // Only Chromium asks for the rest.
    case cameraMovement, clipboard, downloads, localNetwork, thisMac, screens, music, fonts, presence, pointer, keyboard
    /// Its cookies while it is inside another site. The answer belongs to both, so it stands in no list.
    case embedded
    public var id: Self { self }

    public var title: String {
        switch self {
        case .camera: say("Camera")
        case .microphone: say("Microphone")
        case .location: say("Location")
        case .notifications: say("Notifications")
        case .clipboard: say("Clipboard")
        case .fonts: say("Fonts")
        case .cameraMovement: say("Moving the camera")
        case .downloads: say("Several downloads")
        case .localNetwork: say("Your network")
        case .thisMac: say("Apps on this Mac")
        case .screens: say("Screens")
        case .music: say("Music devices")
        case .presence: say("Whether you are here")
        case .pointer: say("Holding the pointer")
        case .keyboard: say("All keys")
        case .embedded: say("Inside other sites")
        }
    }
    public var symbol: String {
        switch self {
        case .cameraMovement: "arrow.up.and.down.and.arrow.left.and.right"
        case .clipboard: "doc.on.clipboard"
        case .downloads: "square.and.arrow.down.on.square"
        case .localNetwork: "network"
        case .thisMac: "desktopcomputer"
        case .screens: "rectangle.on.rectangle"
        case .music: "pianokeys"
        case .fonts: "textformat"
        case .presence: "person"
        case .pointer: "cursorarrow"
        case .keyboard: "keyboard"
        case .embedded: "square.on.square"
        case .camera: "video"
        case .microphone: "mic"
        case .location: "location"
        case .notifications: "bell"
        }
    }

    /// "use your camera and microphone"
    public static func phrase(_ kinds: [SitePermission]) -> String {
        var parts: [String] =
            switch (kinds.contains(.camera), kinds.contains(.microphone)) {
            case (true, true): [say("use your camera and microphone")]
            case (true, false): [say("use your camera")]
            case (false, true): [say("use your microphone")]
            case (false, false): []
            }
        let others: [(SitePermission, String)] = [
            (.location, say("know where you are")), (.notifications, say("send you notifications")),
            (.cameraMovement, say("move and zoom your camera")), (.clipboard, say("read what you copied")),
            (.downloads, say("download several files")), (.localNetwork, say("reach devices in your network")),
            (.thisMac, say("reach other apps on this Mac")), (.screens, say("place windows on all your screens")),
            (.music, say("use your music devices")), (.fonts, say("see which fonts you have")),
            (.presence, say("know when you are away")), (.pointer, say("hold your pointer")),
            (.keyboard, say("take every key you press")), (.embedded, say("know you while you are on another site")),
        ]
        parts += others.filter { kinds.contains($0.0) }.map(\.1)
        return say(all: parts)
    }
}

/// A camera, microphone or speaker, and the name it had when it was chosen.
public struct SiteDevice: Equatable, Sendable, Codable {
    public enum Kind: String, Sendable, Codable, CaseIterable, CodingKeyRepresentable { case camera, microphone, speaker }
    public var id: String
    public var name: String

    public init(id: String, name: String) { (self.id, self.name) = (id, name) }
}

/// What the person decided for single sites: permissions, zoom, and which ones never sleep.
public struct SiteRules: Equatable, Sendable, Codable {
    /// By the site as the engine names it, such as "https://meet.example".
    public private(set) var permissions: [String: [SitePermission: Bool]] = [:]
    /// By host. A site with the usual size is not listed.
    public private(set) var zooms: [String: Double] = [:]
    public private(set) var awake: [String] = []
    /// By the site as in `permissions`. Nil in older files.
    private var chosenDevices: [String: [SiteDevice.Kind: SiteDevice]]?
    /// Hosts whose articles always open in the reader view. Nil in older files.
    private var readerSites: [String]?
    /// Hosts whose pages are never translated. Nil in older files.
    private var untranslated: [String]?
    /// An engine that remembers the zoom itself has taken over what is listed here. The list stays as it was, for the
    /// engine that does not. Nil is no: older files do not have it.
    private var isZoomTaken: Bool?
    /// The same for the permissions.
    private var arePermissionsTaken: Bool?

    public init() {}

    // MARK: Permissions

    /// The part of an address that a permission is for. Another port is another site.
    public static func origin(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), let host = url.host()?.lowercased(), !host.isEmpty else { return nil }
        let usual = ["http": 80, "https": 443][scheme]
        return "\(scheme)://\(host)" + (url.port.flatMap { $0 == usual ? nil : ":\($0)" } ?? "")
    }

    /// Nil when it has to be asked. One "no" is enough for a request that wants several things.
    public func answer(_ origin: String, _ kinds: [SitePermission]) -> Bool? {
        Self.answer(permissions[origin], kinds)
    }

    public static func answer(_ known: [SitePermission: Bool]?, _ kinds: [SitePermission]) -> Bool? {
        let answers = kinds.map { known?[$0] }
        if answers.contains(false) { return false }
        return answers.contains(nil) ? nil : true
    }

    /// - Parameter isAllowed: Nil asks again next time.
    public mutating func set(_ isAllowed: Bool?, _ kinds: [SitePermission], for origin: String) {
        var answers = permissions[origin] ?? [:]
        for kind in kinds { answers[kind] = isAllowed }
        permissions[origin] = answers.isEmpty ? nil : answers
    }

    /// For an engine that remembers the answers itself.
    /// - Returns: What was answered before. Only the first time, because from then on the engine knows better.
    public mutating func takePermissions() -> [String: [SitePermission: Bool]] {
        guard arePermissionsTaken != true else { return [:] }
        arePermissionsTaken = true
        return permissions
    }

    // MARK: Devices

    public var devices: [String: [SiteDevice.Kind: SiteDevice]] { chosenDevices ?? [:] }

    /// - Parameter device: Nil for the one that all sites get.
    public mutating func choose(_ device: SiteDevice?, _ kind: SiteDevice.Kind, for origin: String) {
        var all = devices, mine = all[origin] ?? [:]
        mine[kind] = device
        all[origin] = mine.isEmpty ? nil : mine
        chosenDevices = all.isEmpty ? nil : all
    }

    // MARK: Zoom

    public static let steps: [Double] = [0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]

    public func zoom(of url: URL?) -> Double { (url?.host()?.lowercased()).flatMap { zooms[$0] } ?? 1 }

    /// - Parameter direction: 1 is larger, -1 smaller, 0 the usual size.
    /// - Returns: The new size, or nil when this address has no site.
    @discardableResult
    public mutating func changeZoom(of url: URL?, _ direction: Int) -> Double? {
        guard let host = url?.host()?.lowercased(), !host.isEmpty else { return nil }
        let next = Self.zoom(after: zooms[host] ?? 1, direction)
        zooms[host] = next == 1 ? nil : next
        return next
    }

    /// - Parameter direction: 1 is larger, -1 smaller, 0 the usual size.
    public static func zoom(after now: Double, _ direction: Int) -> Double {
        if direction == 0 { return 1 }
        return direction > 0 ? steps.first { $0 > now + 0.001 } ?? now : steps.last { $0 < now - 0.001 } ?? now
    }

    /// For an engine that remembers the zoom itself.
    /// - Returns: What was chosen before. Only the first time, because from then on the engine knows better.
    public mutating func takeZooms() -> [String: Double] {
        guard isZoomTaken != true else { return [:] }
        isZoomTaken = true
        return zooms
    }

    // MARK: Sleeping

    /// - Returns: False when the text is not a site.
    @discardableResult
    public mutating func keepAwake(_ text: String) -> Bool {
        // Here every name with a dot is a site, also one with a rare ending.
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let typed = text.contains("://") || !text.contains(".") ? text : "https://" + text
        guard case .address(let url)? = AddressInput(typed),
            let host = url.host()?.lowercased()
        else { return false }
        let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        if !awake.contains(site) { awake = (awake + [site]).sorted() }
        return true
    }

    public var alwaysRead: [String] { readerSites ?? [] }
    public func alwaysReads(_ url: URL?) -> Bool { (url?.host()?.lowercased()).map(alwaysRead.contains) ?? false }
    public mutating func setAlwaysReads(_ reads: Bool, _ url: URL) {
        guard let host = url.host()?.lowercased() else { return }
        let others = alwaysRead.filter { $0 != host }
        readerSites = reads ? (others + [host]).sorted() : others
    }

    public var neverTranslated: [String] { untranslated ?? [] }
    public func neverTranslates(_ url: URL?) -> Bool {
        (url?.host()?.lowercased()).map { neverTranslated.contains($0) } ?? false
    }
    public mutating func setNeverTranslates(_ never: Bool, _ url: URL) {
        guard let host = url.host()?.lowercased() else { return }
        let others = neverTranslated.filter { $0 != host }
        untranslated = never ? (others + [host]).sorted() : others
    }

    public mutating func allowSleep(_ site: String) { awake.removeAll { $0 == site } }

    /// Also for the parts of a site: "example.com" keeps "mail.example.com" awake.
    public func staysAwake(_ url: URL?) -> Bool {
        guard let host = url?.host()?.lowercased() else { return false }
        return awake.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
