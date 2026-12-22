import AppKit

if LaunchOptions.usesScratch { Preferences.useScratch() }
let app = BrowserApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
