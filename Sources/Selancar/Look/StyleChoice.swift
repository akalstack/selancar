import AppKit
import SelancarCore
import SwiftUI

/// The letters, symbols and corners of the browser. Each choice shows itself.
struct StyleChoice: View {
    let look: ProfileLook

    /// They ship with Selancar.
    static let open: [ThemeFont] = ["Space Grotesk", "Quicksand", "Pixelify Sans"].map { .family($0) }

    var body: some View {
        let style = look.look.style
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(ThemeFont.ofSystem + Self.open, id: \.self) { font in
                    LetterTile(font: font, name: font.name, isChosen: style.font == font) { choose(font) }
                }
                OtherFont(chosen: isOther(style.font) ? style.font : nil, choose: choose)
            }
            ChoiceRow(name: say("Icons"), all: IconSet.allCases, chosen: style.icons, title: \.name) { icons in
                look.change { $0.style.icons = icons }
            }
            HStack(spacing: 10) {
                Rectangle().strokeBorder(Theme.quiet, lineWidth: 1.5).frame(width: 14, height: 14)
                Slider(
                    value: Binding(
                        get: { look.look.style.corners }, set: { value in look.change("corners") { $0.style.setCorners(value) } }),
                    in: LookStyle.cornerRange
                )
                .controlSize(.small).accessibilityLabel(say("Roundness of corners"))
                Circle().strokeBorder(Theme.quiet, lineWidth: 1.5).frame(width: 14, height: 14)
            }
        }
    }

    private func choose(_ font: ThemeFont) { look.change { $0.style.font = font } }
    private func isOther(_ font: ThemeFont) -> Bool { !ThemeFont.ofSystem.contains(font) && !Self.open.contains(font) }
}

private struct LetterTile: View {
    let font: ThemeFont
    let name: String
    let isChosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) { LetterLabel(font: font, name: name, isChosen: isChosen) }
            .buttonStyle(PressStyle(scale: 0.96)).accessibilityLabel(name).accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct LetterLabel: View {
    let font: ThemeFont?
    let name: String
    let isChosen: Bool

    var body: some View {
        VStack(spacing: 3) {
            if let font {
                Text("Ag").words(19, .medium).environment(\.style, LookStyle(font: font))
            } else {
                Sign("ellipsis").font(.system(size: 15, weight: .medium)).frame(height: 23)
            }
            Text(name).words(10).foregroundStyle(Theme.quiet).lineLimit(1)
        }
        .foregroundStyle(Theme.ink).padding(.horizontal, 4)
        .frame(maxWidth: .infinity).frame(height: 54)
        .background { QuietField() }
        .overlay { if isChosen { Rounded(Theme.buttonRadius).strokeBorder(Theme.accent, lineWidth: 2) } }
        .contentShape(Rectangle())
    }
}

/// All others of this Mac.
private struct OtherFont: View {
    let chosen: ThemeFont?
    let choose: (ThemeFont) -> Void

    var body: some View {
        Menu {
            // Only read when the menu opens: a Mac has hundreds.
            ForEach(NSFontManager.shared.availableFontFamilies.compactMap(ThemeFont.init(name:)), id: \.self) { font in
                Button(font.name) { choose(font) }
            }
        } label: {
            LetterLabel(font: chosen, name: chosen?.name ?? say("Other"), isChosen: chosen != nil)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel(say("Other font"))
    }
}
