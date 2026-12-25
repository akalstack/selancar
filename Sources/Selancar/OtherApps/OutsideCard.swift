import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// The one card of a first connection: who comes, where it works and what it may do. Nothing of the other app stands on
/// it but the name that the person gave it. The rest is what macOS says.
struct OutsideCard: View {
    let ask: OutsideAsk
    let profiles: [Profile]
    let answer: (_ profile: String?, _ mode: AIMode) -> Void
    @State private var profile: String
    @State private var permission = Permission.askBeforeActing

    init(ask: OutsideAsk, profiles: [Profile], answer: @escaping (_ profile: String?, _ mode: AIMode) -> Void) {
        (self.ask, self.profiles, self.answer) = (ask, profiles, answer)
        _profile = State(initialValue: profiles.first?.outsideID ?? "")
    }

    var body: some View {
        SheetForm(title: say("Let \(ask.name) work in Selancar?"), width: 440) {
            Section {
                LabeledContent {
                } label: {
                    Text(ask.program.name)
                    Text(ask.program.origin).words(12)
                        .foregroundStyle(ask.program.isKnown ? Theme.quiet : Theme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .help(ask.program.path)
                OutsideChoices(profiles: profiles, profile: $profile, permission: $permission)
            } footer: {
                Text(
                    say(
                        "It works in tabs of its own and sees yours only when you share them. It never sees your passwords, notes or other chats. You can stop it at any time."
                    )
                )
                .modifier(SettingsFooter()).fixedSize(horizontal: false, vertical: true)
            }
        } buttons: {
            Spacer()
            Button(say("Don’t Allow"), role: .cancel) { answer(nil, .readOnly) }.keyboardShortcut(.cancelAction)
            Button(say("Allow")) { answer(profile, permission.mode ?? .askBeforeActing) }.buttonStyle(.main)
        }
    }
}

/// Where an app works, and what it may do there.
struct OutsideChoices: View {
    let profiles: [Profile]
    @Binding var profile: String
    @Binding var permission: Permission

    var body: some View {
        if profiles.count > 1 {
            SettingPicker(say("Profile"), selection: $profile) {
                ForEach(profiles) { Text($0.name).tag($0.outsideID) }
            }
        }
        SettingPicker(say("What it may do"), selection: $permission) {
            // Full access is only ever given to one task.
            ForEach(Permission.allCases.filter { $0 != .fullAccess }, id: \.self) { Text($0.title).tag($0) }
        }
    }
}

extension Profile {
    /// As the core calls it.
    var outsideID: String { id.value.uuidString }
}

extension OutsideProgram {
    var isKnown: Bool { maker != nil && !runsOthers }

    /// Whose program it is, in words.
    var origin: String {
        if runsOthers {
            return say("It runs the programs of many makers. Allow it only if you just connected an app that uses it.")
        }
        if let maker { return say("Signed by \(maker)") }
        return say("Nobody signed this program. Allow it only if you just started it: \(path)")
    }
}

/// Holds the card. It comes up beside the app that the person is using, and never takes the keyboard from it: a Return
/// that was meant for a terminal must not say yes.
final class OutsideWindow: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var closes: (() -> Void)?

    func show(_ view: some View, closes: @escaping () -> Void) {
        hide()
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.titled, .closable, .nonactivatingPanel, .fullSizeContentView], backing: .buffered,
            defer: true)
        panel.contentViewController = NSHostingController(rootView: view)
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.title = say("Selancar asks")
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.level = .floating
        panel.delegate = self
        panel.center()
        (self.panel, self.closes) = (panel, closes)
        panel.orderFrontRegardless()
        AccessibilityNotification.Announcement(say("An app asks to work in Selancar")).post()
    }

    func hide() {
        closes = nil
        panel?.delegate = nil
        panel?.close()
        panel = nil
    }

    var isShown: Bool { panel?.isVisible == true }

    /// Closing it is a no.
    func windowWillClose(_ notification: Notification) {
        let closes = closes
        (self.closes, panel) = (nil, nil)
        closes?()
    }
}

extension WindowCenter {
    /// The first card of an app, also when Selancar has no window. The next one comes when it is answered.
    func showAsk() {
        guard let apps = otherApps else { return }
        guard let ask = apps.ask else { return outsideWindow.hide() }
        let card = OutsideCard(ask: ask, profiles: profiles.all) { [weak self, weak apps] profile, mode in
            apps?.answer(ask, profile: profile, mode: mode)
            self?.showAsk()
        }
        outsideWindow.show(card.id(ask.app).ruledRing().themed(nil).environment(motion)) { [weak self, weak apps] in
            apps?.answer(ask, profile: nil, mode: .readOnly)
            self?.showAsk()
        }
    }

    /// The chats of an app, newest first, in the profile it works in.
    func chats(ofOutside app: OutsideApp) -> (ai: ProfileAI, chats: [ChatModel])? {
        guard let ai = allAIs.first(where: { $0.id == app.profile }), let chats = ai.chats else { return nil }
        return (ai, chats.recentChats.filter { chats.outside[$0.id]?.app == app.id })
    }
}
