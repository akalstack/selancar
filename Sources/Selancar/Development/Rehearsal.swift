import AppKit
import SelancarCore

/// Plays a list of steps in the real window and takes pictures of it.
///
///     Selancar --steps "type:how do waves form; enter; wait:2; shot:/tmp/chat.png; quit"
enum Rehearsal {
    static func startIfRequested(shell: ShellModel, window: BrowserWindow) {
        guard let steps = LaunchOptions.value(after: "--steps") else { return }
        MotionBench.pretendToBeActive(window)
        Task {
            await pause(0.8)
            for step in steps.split(separator: ";") {
                let parts = step.trimmingCharacters(in: .whitespaces).split(separator: ":", maxSplits: 1).map(String.init)
                await play(parts[0], parts.count > 1 ? parts[1] : "", shell, window)
            }
        }
    }

    private static func play(_ name: String, _ value: String, _ shell: ShellModel, _ window: BrowserWindow) async {
        let numbers = value.split(separator: ",").compactMap { Double($0) }
        switch name {
        case "wait": await pause(Double(value) ?? 1)
        case "type":
            for character in value {
                MotionBench.key(String(character), code: 200, modifiers: [], in: window)
                await pause(0.02)
            }
        case "enter": MotionBench.key("\r", code: 36, modifiers: [], in: window)
        case "tab": MotionBench.key("\t", code: 48, modifiers: [], in: window)
        case "escape": MotionBench.key("\u{1B}", code: 53, modifiers: [], in: window)
        case "down": MotionBench.key("\u{F701}", code: 125, modifiers: [], in: window)
        case "command": MotionBench.key(value, modifiers: .command, in: window)
        case "run": if let command = BrowserCommand(rawValue: value) { shell.perform(command, from: .pointer) }
        case "click" where numbers.count == 2: MotionBench.click(CGPoint(x: numbers[0], y: numbers[1]), in: window)
        case "hover" where numbers.count == 2:
            for step in [6.0, 3, 0] {
                MotionBench.hover(CGPoint(x: numbers[0] + step, y: numbers[1]), in: window)
                await pause(0.03)
            }
        case "fullscreen": window.toggleFullScreen(nil)
        case "scroll":
            MotionBench.scroll(Int32(value) ?? 0, at: CGPoint(x: numbers.count > 2 ? numbers[1] : 700, y: 400), in: window)
        case "size" where numbers.count == 2:
            window.setContentSize(CGSize(width: numbers[0], height: numbers[1]))
            window.center()
        case "open": if let url = URL(string: value) { shell.store.open(url, from: .keyboard) }
        case "ask": shell.ask(value)
        case "list": shell.togglePicker(value == "providers" ? .providers : .tabs)
        case "space": MotionBench.key(" ", code: 49, modifiers: [], in: window)
        // Everything, nothing, or a list: "chat browsing".
        case "ai":
            shell.ai.set(
                value == "all"
                    ? .all : AIFeatures(Set(value.split(separator: " ").compactMap { AIFeature(rawValue: String($0)) })))
        case "tabs": if let tabs = TabLayout(rawValue: value) { shell.look.set(tabs) }
        case "look": if let look = Appearance(rawValue: value) { shell.look.set(look) }
        case "effects": shell.motion.choice = MotionSettings.Choice(rawValue: value) ?? .automatic
        // The page as it will be below a sidebar that slides over it.
        case "under":
            window.stage.addSubview(window.stage.page, positioned: .below, relativeTo: window.stage.sidebar)
            window.stage.page.frame = window.stage.bounds
        // Many tabs that sleep, with long and short names. "300"
        case "many":
            for index in 0..<(Int(value) ?? 30) {
                let site = ["reef", "tides", "boards", "forecast", "travel"][index % 5]
                shell.store.addSleeping(
                    URL(string: "https://\(site).example/page/\(index)")!,
                    title: index % 7 == 3
                        ? "Everything about \(site), number \(index), with a title that is much longer than any list has room for"
                        : "\(site.capitalized) \(index)")
            }
        case "slow": shell.motion.isSlow = value != "off"
        case "setup": shell.openSetup()
        case "settings": shell.openSettings()
        case "shot", "shotSettings":
            let window = name == "shot" ? window : NSApp.windows.first { $0 !== window && $0.isVisible } ?? window
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l\(window.windowNumber)", value]
            try? shot.run()
            while shot.isRunning { await pause(0.02) }
        case "print":
            print(
                "view \(shell.view), tabs \(shell.store.tabs.tabs.count), panel \(shell.isAssistantOpen), focus",
                window.firstResponder.map { String(describing: type(of: $0)) } ?? "none", "text", shell.tab?.input.text ?? "")
        // What still moves. An idle window should print nothing.
        case "animations":
            func walk(_ layer: CALayer, _ path: String) {
                let path =
                    path + "/" + (layer.delegate.map { String(describing: type(of: $0)) } ?? String(describing: type(of: layer)))
                if let keys = layer.animationKeys(), !keys.isEmpty { print(keys, layer.frame, path.suffix(150)) }
                for child in layer.sublayers ?? [] { walk(child, path) }
            }
            if let layer = window.contentView?.superview?.layer { walk(layer, "") }
        case "quit": NSApp.terminate(nil)
        default: print("Unknown step: \(name)")
        }
    }

    private static func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds), tolerance: .zero) }
}
