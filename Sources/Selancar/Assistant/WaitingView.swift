import SelancarCore
import SwiftUI

/// The messages that go out when AI is done, in a small list right above the input.
struct ChatStatus: View {
    let shell: ShellModel
    let chats: ChatController

    private static let header: CGFloat = 32
    fileprivate static let row: CGFloat = 32
    private static let bottom: CGFloat = 5
    /// To the input.
    private static let gap: CGFloat = 6

    static func height(_ chat: ChatModel?) -> CGFloat {
        guard let chat, !chat.waiting.messages.isEmpty else { return 0 }
        let rows = chat.waiting.rows(isOpen: chat.isWaitingOpen)
        return header + CGFloat(rows) * row + (rows > 0 ? bottom : 0) + gap
    }

    var body: some View {
        let _ = WorkCount.built("ChatStatus")
        if let chat = shell.shownChat {
            VStack(spacing: 0) {
                if !chat.waiting.messages.isEmpty {
                    let rows = chat.waiting.rows(isOpen: chat.isWaitingOpen)
                    VStack(spacing: 0) {
                        WaitingHeader(shell: shell, chat: chat).frame(height: Self.header)
                        if rows > 0 {
                            WaitingRows(shell: shell, chat: chat).frame(height: CGFloat(rows) * Self.row)
                                .padding(.bottom, Self.bottom)
                        }
                    }
                    .background {
                        let shape = RoundedRectangle(cornerRadius: Theme.inputRadius, style: .continuous)
                        shape.fill(Theme.input)
                        shape.strokeBorder(Theme.hairline)
                    }
                    .padding(.bottom, Self.gap)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Messages that wait")
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            // The line in the chat is hidden while AI writes. Who listens still hears what happens, and hears it once.
            .overlay(alignment: .topLeading) {
                if chat.isRunning, let status = chat.status {
                    Color.clear.frame(width: 1, height: 1).accessibilityElement().accessibilityLabel(status)
                        .accessibilityAddTraits(.updatesFrequently)
                }
            }
        }
    }
}

/// When they go out, and what can be done with all of them.
private struct WaitingHeader: View {
    let shell: ShellModel
    let chat: ChatModel

    var body: some View {
        let list = chat.waiting
        HStack(spacing: 8) {
            if list.messages.count > WaitingList.mostRows {
                Button {
                    chat.isWaitingOpen.toggle()
                } label: {
                    HStack(spacing: 6) {
                        words(list)
                        Image(systemName: "chevron.up").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.quiet)
                            .rotationEffect(.degrees(chat.isWaitingOpen ? 180 : 0))
                    }
                    .frame(maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.98))
                .accessibilityValue(chat.isWaitingOpen ? "Open" : "Folded")
            } else {
                words(list)
            }
            Spacer(minLength: 0)
            if list.isPaused {
                button("Delete all", isMain: false) { shell.deleteWaiting(list.messages.map(\.id)) }
                button("Send", isMain: true) { shell.sendWaiting() }
            }
        }
        .padding(.leading, 14).padding(.trailing, 6)
    }

    private func words(_ list: WaitingList) -> some View {
        Text(list.title).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1).truncationMode(.tail)
    }

    private func button(_ title: String, isMain: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(isMain ? Theme.accent : Theme.quiet)
                .padding(.horizontal, 8).frame(height: 24).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .fixedSize()
    }
}

/// They are moved by dragging, or with Option and the arrow keys.
private struct WaitingRows: View {
    let shell: ShellModel
    let chat: ChatModel
    @Environment(MotionSettings.self) private var motion
    @State private var held: (id: String, by: CGFloat)?
    @FocusState private var focused: String?

    var body: some View {
        let messages = chat.waiting.messages
        let from = held.flatMap { held in messages.firstIndex { $0.id == held.id } }
        let to = from.map { place($0, by: held?.by ?? 0, count: messages.count) }
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                    let isHeld = held?.id == message.id
                    WaitingRow(
                        shell: shell, chat: chat, message: message, index: index, isHeld: isHeld,
                        flight: index == messages.count - 1 ? FlightKey(chat: chat.id, entry: nil) : nil
                    )
                    .frame(height: ChatStatus.row)
                    .overlay {
                        if focused == message.id, KeyboardRing.shared.isShown {
                            RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2)
                                .padding(.horizontal, 5)
                        }
                    }
                    .focusable(interactions: .activate).focusEffectDisabled().focused($focused, equals: message.id)
                    .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
                        let step = press.key == .upArrow ? -1 : 1
                        guard press.modifiers.contains(.option) else {
                            guard messages.indices.contains(index + step) else { return .ignored }
                            focused = messages[index + step].id
                            return .handled
                        }
                        move(message.id, to: index + step)
                        return .handled
                    }
                    .onKeyPress(.return) {
                        shell.editWaiting(message.id)
                        return .handled
                    }
                    .onKeyPress(keys: [.delete, .deleteForward]) { _ in
                        shell.deleteWaiting([message.id])
                        return .handled
                    }
                    .offset(y: offset(index, from: from, to: to))
                    .zIndex(isHeld ? 1 : 0)
                    // The held one follows the hand, the others make room.
                    .animation(isHeld ? nil : motion.morph(.neighbors), value: to)
                    .gesture(
                        DragGesture(minimumDistance: 5, coordinateSpace: .named("waiting"))
                            .onChanged { held = (message.id, $0.translation.height) }
                            .onEnded { value in
                                let place = place(index, by: value.translation.height, count: messages.count)
                                held = nil
                                move(message.id, to: place)
                            })
                }
            }
            .coordinateSpace(.named("waiting"))
        }
        .scrollDisabled(messages.count <= WaitingList.mostOpenRows)
        .scrollIndicators(.automatic)
    }

    private func place(_ index: Int, by distance: CGFloat, count: Int) -> Int {
        min(max(index + Int((distance / ChatStatus.row).rounded()), 0), count - 1)
    }

    private func offset(_ index: Int, from: Int?, to: Int?) -> CGFloat {
        guard let from, let to else { return 0 }
        if index == from { return held?.by ?? 0 }
        if from < index, index <= to { return -ChatStatus.row }
        if to <= index, index < from { return ChatStatus.row }
        return 0
    }

    private func move(_ id: String, to place: Int) {
        guard chat.waiting.messages.indices.contains(place), chat.waiting.messages[place].id != id else { return }
        shell.moveWaiting(id, to: place)
    }
}

private struct WaitingRow: View {
    let shell: ShellModel
    let chat: ChatModel
    let message: WaitingList.Message
    let index: Int
    let isHeld: Bool
    let flight: FlightKey?
    @State private var isHovering = false

    var body: some View {
        let isChanging = shell.input?.editing?.id == message.id
        HStack(spacing: 8) {
            Text(message.title).font(.system(size: 13)).foregroundStyle(isChanging ? Theme.accent : Theme.ink).lineLimit(1)
                .background { if let flight { Color.clear.landing(flight, message.text, shell.flights) } }
            if !message.with.isEmpty, !message.text.isEmpty {
                Image(systemName: "paperclip").font(.system(size: 11)).foregroundStyle(Theme.quiet)
                    .help("With \(message.with.joined(separator: ", "))").accessibilityHidden(true)
            }
            Spacer(minLength: 0)
            if let why {
                Text(why).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1).layoutPriority(-1)
            }
            HStack(spacing: 4) {
                if chat.isRunning, message.reason == nil {
                    RowButton(symbol: "arrow.up", label: "Send now") { shell.sendWaitingNow(message.id) }
                }
                RowButton(symbol: "pencil", label: "Change") { shell.editWaiting(message.id) }.disabled(isChanging)
                RowButton(symbol: "xmark", label: "Delete") { shell.deleteWaiting([message.id]) }
            }
        }
        .padding(.leading, 14).padding(.trailing, 10)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(isHeld ? Theme.input : isHovering ? Theme.hover : .clear)
                .shadow(color: isHeld ? Theme.shadow.opacity(0.18) : .clear, radius: 6, y: 2)
                .padding(.horizontal, 5)
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .contextMenu { choices }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            [
                "Waits, \(index + 1) of \(chat.waiting.messages.count)", message.title,
                message.with.isEmpty || message.text.isEmpty ? nil : "with \(message.with.joined(separator: ", "))", why,
            ]
            .compactMap { $0 }.joined(separator: ", ")
        )
        .accessibilityActions { choices }
    }

    private var why: String? {
        if shell.input?.editing?.id == message.id { return "Being changed" }
        return switch message.reason {
        case .files: "This AI takes files when it is done"
        case .skill: "A skill starts when AI is done"
        case nil: nil
        }
    }

    @ViewBuilder private var choices: some View {
        let messages = chat.waiting.messages
        if message.reason == nil || !chat.isRunning { Button("Send Now") { shell.sendWaitingNow(message.id) } }
        Button("Change") { shell.editWaiting(message.id) }
        if index > 0 { Button("Move Up") { shell.moveWaiting(message.id, to: index - 1) } }
        if index < messages.count - 1 { Button("Move Down") { shell.moveWaiting(message.id, to: index + 1) } }
        Button("Delete", role: .destructive) { shell.deleteWaiting([message.id]) }
    }
}
