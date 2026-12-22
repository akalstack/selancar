import AppKit

if LaunchOptions.usesScratch {
    Preferences.useScratch()
} else if let folder = LaunchOptions.dataFolder {
    Preferences.use(folder)
}
let app = BrowserApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
