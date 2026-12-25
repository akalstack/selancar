import AppKit
import SwiftUI

/// The icon in the menu bar, there only while Selancar runs without a window. It never moves and never takes a color, so
/// macOS can draw it for light, dark and tinted menu bars.
final class StatusIcon: NSObject, NSMenuDelegate {
    nonisolated enum Sign: CaseIterable {
        case none, works, needsAnswer
    }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private unowned let background: Background
    private var shown: (sign: Sign, isPaused: Bool)?
    let menu = NSMenu()

    init(background: Background) {
        self.background = background
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        item.button?.setAccessibilityTitle("Selancar")
    }

    func remove() { NSStatusBar.system.removeStatusItem(item) }

    func show(_ now: Background.Now) {
        guard shown?.sign != now.sign || shown?.isPaused != now.isPaused else { return }
        shown = (now.sign, now.isPaused)
        item.button?.image = Self.image(now.sign)
        item.button?.appearsDisabled = now.isPaused && now.sign == .none
        item.button?.setAccessibilityValue(Self.words(now))
        item.button?.toolTip = "Selancar"
    }

    private static func words(_ now: Background.Now) -> String {
        switch now.sign {
        case .needsAnswer: say("A routine waits for your answer")
        case .works: say("A routine is running")
        case .none: now.isPaused ? say("Routines are paused") : say("Routines are on")
        }
    }

    // MARK: The menu

    /// Written new each time it opens, so times are right and nothing has to be kept up to date meanwhile.
    func menuNeedsUpdate(_ menu: NSMenu) { Self.fill(menu, background.now, for: self) }

    static func fill(_ menu: NSMenu, _ now: Background.Now, for target: StatusIcon?) {
        menu.removeAllItems()
        for answer in now.answers {
            let item = NSMenuItem(title: say("Answer “\(answer.title)”…"), action: #selector(answer(_:)), keyEquivalent: "")
            item.representedObject = answer.chat
            item.target = target
            menu.addItem(item)
        }
        if !now.answers.isEmpty { menu.addItem(.separator()) }
        let next = NSMenuItem(title: now.words(), action: nil, keyEquivalent: "")
        next.isEnabled = false
        menu.addItem(next)
        menu.addItem(.separator())
        for (title, action) in [
            (say("Open Selancar"), #selector(open)),
            (now.isPaused ? say("Resume Routines") : say("Pause Routines"), #selector(pause)),
        ] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = target
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let quit = NSMenuItem(title: say("Quit Completely"), action: #selector(quit), keyEquivalent: "q")
        quit.target = target
        menu.addItem(quit)
    }

    @objc private func open() { background.open(nil) }
    @objc private func answer(_ item: NSMenuItem) { background.open(item.representedObject as? String) }
    @objc private func pause() { background.setPaused(!background.now.isPaused) }
    @objc private func quit() { background.end() }

    /// The menu holds everything up while it is open, so the camera has to come from outside.
    func shoot(_ path: String) {
        let button = item.button?.window
        print("icon \(button?.windowNumber ?? 0) at \(button?.frame ?? .zero), \(item.button?.accessibilityValue() ?? "")")
        let timer = Timer(timeInterval: 0.6, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                let button = self?.item.button?.window
                for (window, name) in [
                    (NSApp.windows.first { $0.className.contains("Menu") && $0.isVisible }, "menu"), (button, "icon"),
                ] {
                    guard let window else { continue }
                    let shot = Process()
                    shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    shot.arguments = ["-x", "-o", "-l\(window.windowNumber)", "\(path)-\(name).png"]
                    try? shot.run()
                    shot.waitUntilExit()
                    if shot.terminationStatus != 0 {
                        Camera.save(Camera.picture(of: window.windowNumber), to: "\(path)-\(name).png")
                    }
                }
                self?.menu.cancelTracking()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        item.button?.performClick(nil)
    }

    // MARK: The picture

    private static let size = CGSize(width: 18, height: 18)

    /// The two drops of the logo. A sign sits in the lower right corner, with a gap around it, so it reads without a color.
    static func image(_ sign: Sign) -> NSImage {
        let drop = Path(LogoLayerView.smallDrop)
        // macOS draws it when and where it needs it, also on another thread.
        let image = NSImage(size: size, flipped: true) { @Sendable frame in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(.black)
            context.saveGState()
            // As in design/logo/final/small/MenuBarTemplate.svg.
            context.translateBy(x: frame.midX, y: frame.midY)
            context.scaleBy(x: 15 / 90, y: 15 / 90)
            for turn in [0, CGFloat.pi] {
                context.saveGState()
                context.rotate(by: turn)
                context.translateBy(x: -48, y: -48)
                context.addPath(drop.cgPath)
                context.fillPath()
                context.restoreGState()
            }
            context.restoreGState()
            let side: CGFloat
            switch sign {
            case .none: return true
            case .works: side = 5
            case .needsAnswer: side = 9
            }
            let mark = CGRect(x: frame.maxX - side, y: frame.maxY - side, width: side, height: side)
            context.setBlendMode(.clear)
            context.fillEllipse(in: mark.insetBy(dx: -1.5, dy: -1.5))
            context.setBlendMode(.normal)
            context.fillEllipse(in: mark)
            guard sign == .needsAnswer else { return true }
            context.setBlendMode(.clear)
            context.fill(CGRect(x: mark.midX - 0.75, y: mark.minY + 1.75, width: 1.5, height: 3.5))
            context.fillEllipse(in: CGRect(x: mark.midX - 0.85, y: mark.maxY - 3, width: 1.7, height: 1.7))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Selancar"
        return image
    }
}
