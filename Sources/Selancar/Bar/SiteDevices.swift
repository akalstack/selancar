import AVFoundation
import SelancarCore
import SelancarEngine
import SwiftUI

extension SiteDevice.Kind {
    var known: PageDeviceKind {
        switch self {
        case .camera: .camera
        case .microphone: .microphone
        case .speaker: .speaker
        }
    }
    var title: String {
        switch self {
        case .camera: say("Camera")
        case .microphone: say("Microphone")
        case .speaker: say("Speaker")
        }
    }
    var symbol: String {
        switch self {
        case .camera: "video"
        case .microphone: "mic"
        case .speaker: "speaker.wave.2"
        }
    }
    var permission: SitePermission? {
        switch self {
        case .camera: .camera
        case .microphone: .microphone
        case .speaker: nil
        }
    }
}

extension PageDevices {
    subscript(_ kind: SiteDevice.Kind) -> [Device] {
        switch kind {
        case .camera: cameras
        case .microphone: microphones
        case .speaker: speakers
        }
    }
    func name(of id: String) -> String? { (cameras + microphones + speakers).first { $0.id == id }?.name }
}

/// What the question of a site for the camera or the microphone comes with. Only the person sees and changes it.
@Observable
final class QuestionDevices {
    let kinds: [SiteDevice.Kind]
    let all: PageDevices
    private(set) var chosen: [SiteDevice.Kind: String]
    /// macOS says no by itself, whatever is answered here.
    let blocked: [SiteDevice.Kind]
    /// macOS allowed them before, so they can be shown now.
    private let shown: [SiteDevice.Kind]
    @ObservationIgnored let preview = DevicePreview()
    /// The one that comes first without a choice.
    @ObservationIgnored private let usual: [SiteDevice.Kind: String]

    init?(
        _ kinds: [SitePermission], _ all: PageDevices, chosen: [SiteDevice.Kind: SiteDevice],
        access: @MainActor (SitePermission) -> AVAuthorizationStatus = DevicePreview.access
    ) {
        let kinds = SiteDevice.Kind.allCases.filter { $0.permission.map(kinds.contains) == true && !all[$0].isEmpty }
        guard !kinds.isEmpty else { return nil }
        self.kinds = kinds
        self.all = all
        var usual: [SiteDevice.Kind: String] = [:]
        for kind in kinds {
            // One that is not plugged in now stays the choice for another time.
            usual[kind] = all[kind].first { $0.id == chosen[kind]?.id }?.id ?? all[kind][0].id
        }
        self.usual = usual
        self.chosen = usual
        blocked = kinds.filter { [.denied, .restricted].contains(access($0.permission!)) }
        shown = kinds.filter { access($0.permission!) == .authorized }
    }

    func choose(_ id: String, _ kind: SiteDevice.Kind) {
        guard chosen[kind] != id else { return }
        chosen[kind] = id
        show()
    }

    func show() {
        preview.show(
            camera: shown.contains(.camera) ? chosen[.camera] : nil,
            microphone: shown.contains(.microphone) ? chosen[.microphone] : nil)
    }

    /// Only what the person changed. The others stay with the usual choice of all sites.
    var changes: [(SiteDevice.Kind, SiteDevice)] {
        kinds.compactMap { kind in
            guard let id = chosen[kind], id != usual[kind], let name = all.name(of: id) else { return nil }
            return (kind, SiteDevice(id: id, name: name))
        }
    }

    /// The card has to know its height before it is drawn.
    var height: CGFloat {
        var height: CGFloat = 12
        if showsPicture { height += QuestionDevicesView.picture + 8 }
        height += CGFloat(kinds.count) * QuestionDevicesView.row
        if !blocked.isEmpty { height += QuestionDevicesView.blocked }
        return height
    }
    var showsPicture: Bool { shown.contains(.camera) }
    var blockedText: String {
        if blocked.count > 1 { return say("macOS blocks the camera and the microphone for Selancar.") }
        return blocked == [.camera]
            ? say("macOS blocks the camera for Selancar.") : say("macOS blocks the microphone for Selancar.")
    }

    static func openSystemSettings(_ kind: SiteDevice.Kind) {
        let place = "x-apple.systempreferences:com.apple.preference.security?Privacy_\(kind.title)"
        if let url = URL(string: place) { NSWorkspace.shared.open(url) }
    }
}

struct QuestionDevicesView: View {
    let devices: QuestionDevices
    static let picture: CGFloat = 176
    static let row: CGFloat = 34
    static let blocked: CGFloat = 36

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if devices.showsPicture {
                ZStack {
                    Rounded(10).fill(Theme.field)
                    if devices.preview.hasPicture {
                        CameraPicture(session: devices.preview.session)
                    } else {
                        Sign("video").font(.system(size: 20)).foregroundStyle(Theme.quiet)
                    }
                }
                .frame(height: Self.picture).clipShape(Rounded(10)).padding(.bottom, 8)
                .accessibilityElement().accessibilityLabel(say("Picture of your camera. The site does not see it yet."))
            }
            ForEach(devices.kinds, id: \.self) { kind in
                HStack(spacing: 8) {
                    Sign(kind.symbol).font(.system(size: 13)).foregroundStyle(Theme.symbol).frame(width: 18)
                        .accessibilityHidden(true)
                    DeviceChoice(kind: kind, all: devices.all[kind], chosen: devices.chosen[kind] ?? "") {
                        devices.choose($0, kind)
                    }
                    Spacer(minLength: 0)
                    if kind == .microphone { SoundLevel(preview: devices.preview) }
                }
                .frame(height: Self.row)
            }
            if let first = devices.blocked.first {
                HStack(spacing: 8) {
                    Text(devices.blockedText).words(12).foregroundStyle(Theme.warning).lineLimit(2)
                    Spacer(minLength: 0)
                    Button(say("System Settings")) { QuestionDevices.openSystemSettings(first) }.buttonStyle(.quiet)
                }
                .frame(height: Self.blocked)
            }
        }
        .padding(.top, 12)
        .onAppear { devices.show() }
        .onDisappear { devices.preview.stop() }
    }
}

/// A menu with several, and only the name with one.
private struct DeviceChoice: View {
    let kind: SiteDevice.Kind
    let all: [PageDevices.Device]
    let chosen: String
    let choose: (String) -> Void

    var body: some View {
        if all.count > 1 {
            ChoiceMenu(kind.title, selection: Binding(get: { chosen }, set: choose)) {
                ForEach(all) { Text($0.name).lineLimit(1).truncationMode(.middle).frame(maxWidth: 200).tag($0.id) }
            }
        } else {
            Text(all.first?.name ?? "").words(12.5).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                .accessibilityLabel("\(kind.title): \(all.first?.name ?? "")")
        }
    }
}

/// How loud the microphone hears the person.
private struct SoundLevel: View {
    let preview: DevicePreview

    var body: some View {
        Capsule().fill(Theme.field).frame(width: 60, height: 4)
            .overlay(alignment: .leading) { Capsule().fill(Theme.accent).frame(width: 60 * preview.level, height: 4) }
            .accessibilityHidden(true)
    }
}

// MARK: While a page uses them

extension ShellModel {
    /// Which ones the page in view uses. Asked again while the panel of the site is open, because one can be plugged in.
    func lookAtDevices() async {
        while !Task.isCancelled, sitePanel.isOpen {
            let page = store.activePage
            guard page?.use != nil, let changer = page?.engine as? any PageDeviceChanger, let all = await space.engine.devices()
            else {
                if sitePanel.devices != nil { sitePanel.devices = nil }
                try? await Task.sleep(for: .seconds(1))
                continue
            }
            let used = await changer.devicesInUse()
            let next = SitePanelModel.UsedDevices(all: all, used: used)
            if sitePanel.devices != next, page === store.activePage { sitePanel.devices = next }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// At once in the page, and from now on for its site.
    func use(_ id: String, _ kind: SiteDevice.Kind) {
        guard let origin = sitePanel.site?.origin, let known = sitePanel.devices,
            let device = known.all[kind].first(where: { $0.id == id })
        else { return }
        (store.activePage?.engine as? any PageDeviceChanger)?.use(id, kind.known)
        sitePanel.devices?.set(id, kind)
        space.sites.choose(SiteDevice(id: id, name: device.name), kind, for: origin)
    }

    /// The arrow keys.
    func stepDevice(_ kind: SiteDevice.Kind, _ step: Int) {
        guard let known = sitePanel.devices else { return }
        let all = known.all[kind].map(\.id)
        guard let now = known.id(kind).flatMap(all.firstIndex), all.indices.contains(now + step) else { return }
        use(all[now + step], kind)
    }

    /// Headphones were unplugged in the middle of a call.
    func deviceLost(_ tab: TabID, _ gone: String, now: String) {
        Task {
            let all = await space.engine.devices()
            let name = now.isEmpty ? all?.speakers.first?.name : all?.name(of: now)
            let site = store.models[tab]?.page?.url?.siteName ?? say("The page")
            // The one that is gone has no name any more, unless it was chosen by hand.
            let chosen = space.sites.rules.devices.values.flatMap(\.values).first { $0.id == gone }?.name
            let device = chosen ?? say("A device")
            let words =
                name.map { say("\(device) is gone. \(site) goes on with \($0)") }
                ?? say("\(device) is gone. \(site) goes on with another device")
            notify(Notice(text: words, kind: "device"))
        }
    }
}

extension SitePanelModel {
    struct UsedDevices: Equatable {
        let all: PageDevices
        private(set) var used: PageDevicesInUse

        init(all: PageDevices, used: PageDevicesInUse) { (self.all, self.used) = (all, used) }

        /// Nil when the page uses none of this kind.
        func id(_ kind: SiteDevice.Kind) -> String? {
            switch kind {
            case .camera: used.cameras.first
            case .microphone: used.microphones.first
            case .speaker: all.speakers.isEmpty ? nil : used.speaker.isEmpty ? all.speakers.first?.id : used.speaker
            }
        }
        mutating func set(_ id: String, _ kind: SiteDevice.Kind) {
            switch kind {
            case .camera: used.cameras = [id]
            case .microphone: used.microphones = [id]
            case .speaker: used.speaker = id == all.speakers.first?.id ? "" : id
            }
        }
        var kinds: [SiteDevice.Kind] { SiteDevice.Kind.allCases.filter { id($0) != nil } }
    }
}

/// Part of the panel of a site, while its page sees or hears the person.
struct SiteDeviceRow<Row: View>: View {
    let shell: ShellModel
    let kind: SiteDevice.Kind
    @ViewBuilder let row: (AnyView) -> Row

    var body: some View {
        if let known = shell.sitePanel.devices, let id = known.id(kind) {
            row(AnyView(DeviceChoice(kind: kind, all: known.all[kind], chosen: id) { shell.use($0, kind) }))
        }
    }
}
