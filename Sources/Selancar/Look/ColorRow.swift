import AppKit
import SelancarCore
import SwiftUI

/// The colors of the theme: up to five dots, the way they run over the window, and how much of them is seen.
struct ColorRow: View {
    let look: ProfileLook
    @State private var chosen = 0
    /// The dot that is held, and how far it was moved.
    @State private var held: (index: Int, distance: CGFloat)?
    private static let dot: CGFloat = 26, gap: CGFloat = 8

    /// A ready theme begins with its own. The first change makes them the person's.
    private var blend: Blend? { look.look.colors.blend }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: Self.gap) {
                Text(say("Your colors")).words(13).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                if let blend {
                    dots(blend)
                    if blend.colors.count > 1 {
                        RowButton(symbol: "minus", label: say("Remove this color")) {
                            remove(min(chosen, blend.colors.count - 1))
                        }
                    }
                }
                if blend?.canAdd != false {
                    RowButton(symbol: "plus", label: blend == nil ? say("Choose a color") : say("Add a color")) { add() }
                }
            }
            if let blend {
                if blend.colors.count > 1 {
                    HStack {
                        Text(say("Direction")).words(13).foregroundStyle(Theme.ink).accessibilityHidden(true)
                        Spacer(minLength: 8)
                        ChoiceMenu(say("Direction"), selection: Binding(get: { blend.direction }, set: { turn(to: $0) })) {
                            ForEach(directions(blend), id: \.self) { Text(Self.name($0)).tag($0) }
                        }
                    }
                }
                HStack(spacing: 10) {
                    Text(say("Color")).words(13).foregroundStyle(Theme.ink).accessibilityHidden(true)
                    Slider(
                        value: Binding(get: { look.look.amount }, set: { value in look.change("amount") { $0.amount = value } })
                    ) {
                        Text(say("How much color"))
                    }
                    .labelsHidden().controlSize(.small)
                }
                if let words {
                    Text(words).words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func dots(_ blend: Blend) -> some View {
        HStack(spacing: Self.gap) {
            ForEach(Array(blend.colors.enumerated()), id: \.offset) { index, color in
                let isHeld = held?.index == index
                Circle().fill(ThemeColor(.any(color))).strokeBorder(Theme.hairline)
                    .frame(width: Self.dot, height: Self.dot)
                    .overlay {
                        if chosen == index, blend.colors.count > 1 {
                            Circle().strokeBorder(Theme.accent, lineWidth: 2).padding(-3)
                        }
                    }
                    .contentShape(Circle())
                    .offset(x: isHeld ? held?.distance ?? 0 : 0).zIndex(isHeld ? 1 : 0)
                    .onTapGesture { open(index, color) }
                    .gesture(
                        DragGesture(minimumDistance: 4)
                            .onChanged { held = (index, $0.translation.width) }
                            .onEnded { drag in
                                held = nil
                                move(index, by: Int((drag.translation.width / (Self.dot + Self.gap)).rounded()))
                            }
                    )
                    .contextMenu {
                        Button(say("Change…")) { open(index, color) }
                        Button(say("Move Left")) { move(index, by: -1) }.disabled(index == 0)
                        Button(say("Move Right")) { move(index, by: 1) }.disabled(index == blend.colors.count - 1)
                        Button(say("Remove")) { remove(index) }.disabled(blend.colors.count == 1)
                    }
                    .accessibilityElement().accessibilityLabel(say("Color \(index + 1) of \(blend.colors.count)"))
                    .accessibilityValue("#" + String(format: "%06X", color.hex)).accessibilityAddTraits(.isButton)
                    .accessibilityAction { open(index, color) }
                    .accessibilityAction(named: "Move Left") { move(index, by: -1) }
                    .accessibilityAction(named: "Move Right") { move(index, by: 1) }
                    .accessibilityAction(named: "Remove") { remove(index) }
            }
        }
    }

    // MARK: Changes

    private func change(_ kind: String? = nil, _ body: (inout Blend) -> Void) {
        var blend = blend ?? Blend(look.palette[.accent].light)
        body(&blend)
        look.change(kind) { $0.colors = .own(blend) }
    }

    private func add() {
        let isFirst = blend == nil
        change { if !isFirst { $0.add() } }
        chosen = (blend?.colors.count ?? 1) - 1
        if let color = blend?.colors.last { open(chosen, color) }
    }

    private func remove(_ index: Int) {
        change { $0.remove(at: index) }
        chosen = min(chosen, (blend?.colors.count ?? 1) - 1)
        ColorPanel.shared.close()
    }

    private func move(_ index: Int, by steps: Int) {
        guard steps != 0, let count = blend?.colors.count else { return }
        let new = min(max(index + steps, 0), count - 1)
        change { $0.move(index, to: new) }
        chosen = new
        ColorPanel.shared.close()
    }

    private func turn(to direction: Double) { change { $0.direction = direction } }

    private func open(_ index: Int, _ color: Shade) {
        chosen = index
        ColorPanel.shared.open(color) { shade in change("color") { $0.set(shade, at: index) } }
    }

    // MARK: Words

    /// A theme that was made can also run some other way.
    private func directions(_ blend: Blend) -> [Double] {
        Blend.directions.contains(blend.direction) ? Blend.directions : (Blend.directions + [blend.direction]).sorted()
    }

    private static func name(_ direction: Double) -> String {
        switch direction {
        case 0: say("Up")
        case 45: say("Up and right")
        case 90: say("To the right")
        case 135: say("Down and right")
        case 180: say("Down")
        case 225: say("Down and left")
        case 270: say("To the left")
        case 315: say("Up and left")
        default: "\(Int(direction.rounded()))°"
        }
    }

    /// Every color has to move on at least one side: none can be read on near white and on near black.
    private var words: String? {
        switch (look.made.isMovedInLight, look.made.isMovedInDark) {
        case (true, true): say("Moved to the nearest color that can be read, in light and in dark.")
        case (true, false): say("A little darker in light, so that it can be read.")
        case (false, true): say("A little lighter in dark, so that it can be read.")
        case (false, false): nil
        }
    }
}

/// The color panel of macOS, for one color at a time.
private final class ColorPanel: NSObject {
    static let shared = ColorPanel()
    private var change: (Shade) -> Void = { _ in }

    func open(_ color: Shade, change: @escaping (Shade) -> Void) {
        let panel = NSColorPanel.shared
        // Nothing may be told while the panel gets the new color.
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.color = NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
        self.change = change
        panel.setTarget(self)
        panel.setAction(#selector(changed(_:)))
        panel.orderFront(nil)
    }

    /// The colors have other places now, so the panel would change the wrong one.
    func close() {
        change = { _ in }
        if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.orderOut(nil) }
    }

    @objc private func changed(_ panel: NSColorPanel) {
        if let shade = Shade(panel.color.cgColor) { change(shade) }
    }
}
