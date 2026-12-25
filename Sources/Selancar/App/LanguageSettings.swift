import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// The language of the app. macOS keeps the choice, in the same place as System Settings › Language & Region › Applications,
/// so its own questions, and the menus of Chromium, are in the same language.
enum AppLanguage {
    private static let key = "AppleLanguages"

    /// The code of a language, or nil for the one of macOS.
    static var chosen: String? {
        get {
            let own = Preferences.store.persistentDomain(forName: Preferences.name)?[key] as? [String]
            return own.map { Languages.best(for: $0) }
        }
        set {
            if let newValue { Preferences.store.set([newValue], forKey: key) } else { Preferences.remove(key) }
        }
    }

    /// Before the first window and before the engine: whatever was written once stays as it is.
    static func start() {
        // Said for one run, as `-AppleLanguages "(id)"`. That is how everything is tried without changing the Mac.
        let forNow = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[key] as? [String]
        if let folder = LaunchOptions.languages { Languages.folder = folder }
        Languages.choose(for: forNow ?? Preferences.store.stringArray(forKey: key) ?? [])
        guard let file = Languages.file(Language.current.code) else { return }
        _ = useLanguage(file: String(decoding: file, as: UTF8.self))
    }

    /// What is used after the next start.
    static var next: String { Languages.best(for: Preferences.store.stringArray(forKey: key) ?? []) }

    /// Waits until this Selancar is gone and opens it again, with what it was told at its start.
    static func openAgain() {
        let wait = Process()
        wait.executableURL = URL(filePath: "/bin/sh")
        let script =
            #"while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.1; done; app="$2"; shift 2; exec /usr/bin/open -n "$app" --args "$@""#
        let words = LaunchOptions.usesScratch ? ["--scratch"] : Array(CommandLine.arguments.dropFirst())
        wait.arguments = ["-c", script, "sh", String(getpid()), Bundle.main.bundlePath] + words
        try? wait.run()
    }
}

struct LanguageSettings: View {
    let center: WindowCenter
    @State private var chosen = AppLanguage.chosen

    var body: some View {
        Section {
            LanguagePicker(chosen: $chosen)
            if AppLanguage.next != Language.current.code {
                SettingRow(say("Selancar changes its language when it starts again")) {
                    Button(say("Restart Selancar")) { center.startAgain() }
                }
            }
        } footer: {
            Text(say("Pages keep their own language. Your tabs come back after a restart.")).modifier(SettingsFooter())
        }
        .settings(.language)
        .onChange(of: chosen) { AppLanguage.chosen = chosen }
    }
}

private struct LanguagePicker: View {
    @Binding var chosen: String?

    var body: some View {
        SettingPicker(say("Language"), selection: $chosen) {
            Text(say("Same as macOS")).tag(String?.none)
            // Each in its own words, so that everybody finds theirs.
            ForEach(Languages.all, id: \.code) { Text(verbatim: $0.name).tag(String?.some($0.code)) }
        }
    }
}

/// On the first page of setup, for somebody who wants another one than macOS has. Nothing is open yet, so it starts again
/// at once.
struct LanguageLink: View {
    let startAgain: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "globe").font(.system(size: 12)).accessibilityHidden(true)
            menu
        }
        .foregroundStyle(Theme.quiet)
    }

    private var menu: some View {
        Menu {
            ForEach(Languages.all, id: \.code) { language in
                Button(language.name) {
                    guard language.code != Language.current.code else { return }
                    AppLanguage.chosen = language.code
                    startAgain()
                }
            }
        } label: {
            Text(verbatim: Language.current.name).words(12)
        }
        .menuStyle(.borderlessButton).fixedSize()
        .accessibilityLabel(say("Language"))
    }
}
