import AppKit
import SelancarCore
import SwiftUI
import UserNotifications

/// Notifications of macOS. Never with words of a page, because they also show on a locked screen.
enum News {
    private static var isUsable: Bool { !LaunchOptions.usesScratch && Bundle.main.bundleIdentifier != nil }
    private static let clicks = Clicks()

    /// - Parameters:
    ///   - chat: Opens with a click.
    ///   - aloud: What VoiceOver says instead. It never gets into a notification.
    static func tell(_ title: String, _ text: String, chat: String? = nil, aloud: String? = nil) {
        AccessibilityNotification.Announcement(aloud ?? text).post()
        guard !NSApp.isActive, isUsable else { return }
        Task {
            guard await ask() else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = text
            if let chat { content.userInfo = ["chat": chat] }
            // News about the same run takes the place of the last one.
            let request = UNNotificationRequest(identifier: chat ?? UUID().uuidString, content: content, trigger: nil)
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    /// macOS asks the person once. After that this only says what they answered.
    @discardableResult
    static func ask() async -> Bool {
        guard isUsable else { return false }
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) == true
    }

    static func listen(_ center: WindowCenter) {
        guard isUsable else { return }
        clicks.center = center
        UNUserNotificationCenter.current().delegate = clicks
    }

    private final class Clicks: NSObject, UNUserNotificationCenterDelegate {
        weak var center: WindowCenter?

        nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
            let chat = response.notification.request.content.userInfo["chat"] as? String
            await open(chat)
        }

        private func open(_ chat: String?) {
            NSApp.activate(ignoringOtherApps: true)
            guard let chat, let shell = center?.windows.first(where: { $0.shell.center != nil })?.shell else { return }
            shell.openRun(chat)
        }
    }
}
