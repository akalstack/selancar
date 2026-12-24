import SelancarCore
import SwiftUI

/// Words on the left, a switch at the right edge. The whole row can be clicked.
///
/// Setup and Settings both use it, so a choice looks the same in both.
struct SwitchRow: View {
    let title: String
    let detail: String
    /// A few quiet words beside the title.
    var tag: String?
    let isOn: Bool
    /// False when it cannot be turned on now. `detail` then says why.
    var isAvailable = true
    /// Setup draws its own card around the rows, Settings has the one of macOS.
    var inset: CGFloat = 0
    private var height: CGFloat { inset > 0 ? 48 : 34 }
    let set: (Bool) -> Void

    @Environment(MotionSettings.self) private var motion
    @FocusState private var isFocused: Bool
    /// The ring belongs to the keyboard. A click does not need it.
    @State private var showsRing = false
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    if let tag {
                        Text(tag).font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.quiet)
                            .padding(.horizontal, 6).frame(height: 16)
                            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.field))
                    }
                }
                if !detail.isEmpty { Text(detail).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1) }
            }
            .opacity(isAvailable ? 1 : 0.55)
            Spacer(minLength: 0)
            SwitchMark(isOn: isOn).opacity(isAvailable ? 1 : 0.5)
        }
        .padding(.horizontal, inset)
        .frame(height: height)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovering && isAvailable ? Theme.hover.opacity(0.6) : .clear)
                .strokeBorder(isFocused && showsRing ? Theme.accent : .clear, lineWidth: 2)
                .padding(.horizontal, inset > 0 ? 5 : -7).padding(.vertical, inset > 0 ? 3 : -5)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .onHover { isHovering = $0 }
        .focusable(isAvailable)
        .focusEffectDisabled()
        .focused($isFocused)
        .onChange(of: isFocused) { showsRing = NSApp.currentEvent?.type != .leftMouseDown }
        .onKeyPress(.space) {
            toggle()
            return .handled
        }
        .accessibilityRepresentation {
            Toggle(isOn: Binding(get: { isOn }, set: { _ in toggle() })) {
                Text([title, detail, tag ?? ""].filter { !$0.isEmpty }.joined(separator: ". "))
            }
            .disabled(!isAvailable)
        }
        .setting("\(title) \(detail)")
    }

    private func toggle() {
        guard isAvailable else { return }
        withAnimation(motion.move(.toggle)) { set(!isOn) }
    }
}

/// Only the switch, for a row that does something else when it is clicked.
struct SwitchButton: View {
    let title: String
    let isOn: Bool
    let set: (Bool) -> Void
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        SwitchMark(isOn: isOn).pressable(radius: 12, reach: 3, action: toggle)
            .accessibilityRepresentation { Toggle(title, isOn: Binding(get: { isOn }, set: { _ in toggle() })) }
    }

    private func toggle() { withAnimation(motion.move(.toggle)) { set(!isOn) } }
}

/// A click, Space or Return does it. The ring belongs to the keyboard.
private struct Pressable: ViewModifier {
    let radius: CGFloat
    let reach: CGFloat
    let action: () -> Void
    @FocusState private var isFocused: Bool
    @State private var showsRing = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(isFocused && showsRing ? Theme.accent : .clear, lineWidth: 2).padding(-reach)
            }
            .onTapGesture(perform: action)
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
            .onChange(of: isFocused) { showsRing = NSApp.currentEvent?.type != .leftMouseDown }
            .onKeyPress(keys: [.space, .return], phases: .down) { _ in
                action()
                return .handled
            }
    }
}

extension View {
    func pressable(radius: CGFloat = 8, reach: CGFloat = 4, action: @escaping () -> Void) -> some View {
        modifier(Pressable(radius: radius, reach: reach, action: action))
    }
}

/// Clear blue with a white knob, also while the window is not in front: macOS turns its own switches grey then.
private struct SwitchMark: View {
    let isOn: Bool

    var body: some View {
        Capsule().fill(isOn ? Theme.switchOn : Theme.switchOff)
            .frame(width: 34, height: 20)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(isOn ? .white : Theme.switchKnobOff)
                    .shadow(color: .black.opacity(0.22), radius: 1, y: 0.5)
                    .padding(2)
            }
    }
}

/// The AI switches, in Settings and in setup.
struct AISwitches: View {
    let ai: AISettings
    var inset: CGFloat = 0
    /// Settings has the lines of macOS between its rows.
    var hasDividers = false

    var body: some View {
        ForEach(AIFeature.allCases) { feature in
            // It keeps its choice while what it needs is off, and comes back with it.
            let missing = feature.needs.flatMap { ai.isOn($0) ? nil : $0 }
            SwitchRow(
                title: feature.title, detail: missing.map { "Needs \($0.title)" } ?? feature.summary,
                isOn: ai.isOn(feature), isAvailable: missing == nil, inset: inset
            ) { ai.set(feature, $0) }
            .overlay(alignment: .top) {
                if hasDividers { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, inset) }
            }
        }
    }
}
