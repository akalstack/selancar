import AppKit
import ServiceManagement

/// Lets macOS open Selancar after the person logs in. macOS keeps the choice and shows it in System Settings, where it can
/// be changed too, so it is asked each time and never remembered here.
struct LoginItem {
    enum State: Equatable {
        case off, on
        /// It is on, and macOS waits until the person allows it in System Settings.
        case needsApproval
    }

    var state: () -> State
    var set: (Bool) throws -> Void

    static let ofTheMac = LoginItem(
        state: {
            switch SMAppService.mainApp.status {
            case .enabled: .on
            case .requiresApproval: .needsApproval
            default: .off
            }
        },
        set: { isOn in
            if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        })

    /// Tests and test data never change anything on the Mac.
    static func pretended() -> LoginItem {
        LoginItem(
            state: { Preferences.store.bool(forKey: "pretendedLogin") ? .on : .off },
            set: { Preferences.store.set($0, forKey: "pretendedLogin") })
    }

    static func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }

    /// macOS says so in the event that starts the app.
    static func isLogin(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event, event.eventClass == kCoreEventClass, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}

/// Who wants Selancar to end. Command-Q and the Dock are the person, who may want the routines to go on. Everything else
/// means it: macOS on its way to log out or shut down, another app, an update.
enum QuitReason: Equatable {
    case person, others
    /// macOS logs out, restarts or shuts down. Nothing may hold that up.
    case system

    /// - Parameters:
    ///   - event: What macOS is handing over right now. Nil when Selancar itself quits.
    ///   - sender: Nil for the program that sent it.
    ///   - name: The bundle identifier of a program.
    init(
        _ event: NSAppleEventDescriptor?, sender: pid_t? = nil,
        name: (pid_t) -> String? = { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
    ) {
        guard let event, event.eventClass == kCoreEventClass, event.eventID == kAEQuitApplication else {
            self = .person
            return
        }
        if event.attributeDescriptor(forKeyword: kAEQuitReason) != nil {
            self = .system
            return
        }
        let sender = sender ?? event.attributeDescriptor(forKeyword: keySenderPIDAttr)?.int32Value ?? 0
        let isDock = name(sender) == "com.apple.dock"
        self = isDock || sender == ProcessInfo.processInfo.processIdentifier ? .person : .others
    }
}
