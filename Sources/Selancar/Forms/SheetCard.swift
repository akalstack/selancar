import CoreImage.CIFilterBuiltins
import SelancarEngine
import SwiftUI

extension ShellModel {
    /// The question with steps of a page in view.
    var sheetInView: (page: PageModel, sheet: PageModel.Sheet)? {
        guard view == .page else { return nil }
        let tabs = store.idsInView
        return tabs.lazy.compactMap { [store] in store.models[$0]?.page }
            .compactMap { page in page.sheet.flatMap { $0.shown.isElsewhere == true ? nil : (page, $0) } }.first
    }

    func answer(_ sheet: PageModel.Sheet, of page: PageModel, _ answer: PageSheet.Answer) {
        guard page.sheet?.id == sheet.id else { return }
        (page.engine as? any SheetPage)?.reply(answer, to: sheet.id)
    }

    func take(_ shown: PageSheet, id: UInt64, of page: PageModel) {
        let shown = shown.inOurWords
        let isNew = page.sheet?.id != id || page.sheet?.shown.title != shown.title
        withAnimation(motion.morph(.entry)) { page.sheet = PageModel.Sheet(id: id, shown: shown) }
        if isNew, shown.isElsewhere != true { announce(shown.title) }
    }
}

extension PageSheet {
    /// Our own passkeys say what they are in our words, and in all others Selancar goes by its name.
    var inOurWords: PageSheet {
        var new = self
        for index in new.rows.indices where new.rows[index].kind == .mac { new.rows[index].title = "Selancar" }
        let asks = caller.map { say("Asked by \($0)") }
        switch kind {
        case .passkey, .device: return new
        case .newPasskey:
            new.title = say("Keep a passkey for \(title)?")
            new.staysHere = true
            new.accept = say("Continue")
        case .ownPasskey:
            new.title = say("Sign in to \(title) with a passkey")
            if rows.count == 1 { new.accept = say("Continue") }
        }
        new.canAccept = true
        new.detail = [detail, asks].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: "\n")
        return new
    }
}

/// Signing in with a passkey, or choosing one device. The words come from the engine, in the language of the person.
struct SheetCard: View {
    let shell: ShellModel
    let page: PageModel
    let sheet: PageModel.Sheet
    @State private var text = ""
    @State private var again = ""
    @State private var over: Int?

    private static let row: CGFloat = 40, code: CGFloat = 168, field: CGFloat = 40
    private static let mostRows = 5

    private var shown: PageSheet { sheet.shown }

    static func height(_ shown: PageSheet) -> CGFloat {
        var content: CGFloat = 0
        if !shown.rows.isEmpty { content += 12 + CGFloat(min(shown.rows.count, mostRows)) * row }
        if shown.code != nil { content += 12 + code }
        if let field = shown.field { content += 4 + (field == .newPin ? 2 : 1) * Self.field }
        return PageCardSize.height(detail: detail(shown), content: content)
    }

    static func detail(_ shown: PageSheet) -> String {
        var lines = [problem(shown), shown.detail].compactMap(\.self).filter { !$0.isEmpty }
        if shown.staysHere == true { lines.append(keptHere) }
        return lines.joined(separator: "\n")
    }

    /// Before the first one is made, and not after a Mac was lost.
    private static var keptHere: String {
        say(
            "Kept on this Mac. You can move it to another app. If you lose this Mac before that, you need another way to sign in."
        )
    }

    private static func problem(_ shown: PageSheet) -> String? {
        switch shown.problem {
        case "bluetoothOff": say("Bluetooth is off. Turn it on in Control Center or System Settings.")
        case "bluetoothForbidden": say("macOS does not let Selancar use Bluetooth. You can change that in System Settings.")
        case let words: words
        }
    }

    private var symbol: String {
        if shown.problem?.isEmpty == false { return "exclamationmark.triangle" }
        return shown.kind == .device ? "cable.connector" : "person.badge.key.fill"
    }

    private var accept: String? {
        shown.kind == .device ? shown.problem == "bluetoothForbidden" ? say("Open System Settings") : nil : shown.accept
    }
    private var canAccept: Bool {
        guard shown.kind == .passkey else { return true }
        // A security key wants at least four signs.
        let isTyped = shown.field == nil || (text.count >= 4 && (shown.field == .pin || text == again))
        return shown.canAccept == true && isTyped
    }

    var body: some View {
        PageCard(title: shown.title, detail: Self.detail(shown), help: shown.title, cutsTitle: .middle) {
            PageCardSign(symbol: symbol)
        } content: {
            if let code = shown.code { QRCode(text: code).frame(maxWidth: .infinity).frame(height: Self.code).padding(.top, 12) }
            if !shown.rows.isEmpty { rows.padding(.top, 12) }
            if let field = shown.field { fields(field).padding(.top, 4) }
        } buttons: {
            if let other = shown.other {
                Button(other == "again" ? say("Look Again") : other) { answer(.other) }.buttonStyle(.quiet)
            }
            Spacer(minLength: 0)
            if shown.isBusy == true { ProgressView().controlSize(.small).accessibilityLabel(say("Working")) }
            Button(shown.cancel ?? say("Cancel")) { answer(.cancel) }.buttonStyle(.quiet)
            if let accept {
                Button(accept) { answer(.accept(Secret(text))) }.buttonStyle(.main).disabled(!canAccept)
            }
        }
        .onExitCommand { answer(.cancel) }
        .onChange(of: shown.title) { (text, again) = ("", "") }
        .accessibilityLabel(shown.title)
    }

    private var rows: some View {
        FadingScroll {
            VStack(spacing: 0) {
                ForEach(Array(shown.rows.enumerated()), id: \.offset) { index, row in
                    Button {
                        answer(.row(index))
                    } label: {
                        HStack(spacing: 10) {
                            Sign(Self.symbol(of: row.kind)).foregroundStyle(Theme.symbol).frame(width: 20).accessibilityHidden(
                                true)
                            Text(row.title).words(13).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 0)
                            Text(row.isConnected == true ? say("Connected") : row.detail).words(12).foregroundStyle(Theme.quiet)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10).frame(height: Self.row)
                        .background(Rounded(8).fill(over == index ? Theme.hover : .clear)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { over = $0 ? index : nil }
                }
            }
        }
        .frame(height: CGFloat(min(shown.rows.count, Self.mostRows)) * Self.row)
    }

    @ViewBuilder
    private func fields(_ field: PageSheet.Field) -> some View {
        SecureField(field == .pin ? say("PIN") : say("New PIN"), text: $text).textFieldStyle(.plain).quietField(height: 32)
            .frame(height: Self.field).onSubmit { if canAccept { answer(.accept(Secret(text))) } }
        if field == .newPin {
            SecureField(say("New PIN again"), text: $again).textFieldStyle(.plain).quietField(height: 32)
                .frame(height: Self.field).onSubmit { if canAccept { answer(.accept(Secret(text))) } }
        }
    }

    private static func symbol(of kind: PageSheet.Row.Kind) -> String {
        switch kind {
        case .phone: "iphone"
        case .key: "key.horizontal"
        case .mac: "touchid"
        case .passkey: "person.badge.key"
        case .password: "key"
        case .device: "cable.connector"
        }
    }

    private func answer(_ answer: PageSheet.Answer) { shell.answer(sheet, of: page, answer) }
}

/// Dark on light in every theme, because a camera reads it.
private struct QRCode: View {
    let text: String

    var body: some View {
        if let image = Self.image(text) {
            Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
                .accessibilityLabel(say("Code for the camera of your phone"))
        }
    }

    private static func image(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage, let image = CIContext().createCGImage(output, from: output.extent) else {
            return nil
        }
        return NSImage(cgImage: image, size: output.extent.size)
    }
}
