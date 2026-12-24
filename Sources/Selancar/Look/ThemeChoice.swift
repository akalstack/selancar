import AppKit
import SelancarCore
import SwiftUI

/// The Selancar window in small, in the real colors of a theme: a new tab with its light, and the sidebar.
struct SmallWindow: View {
    var body: some View {
        HStack(spacing: 5) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(0..<3) { row in
                    if row == 1 {
                        RoundedRectangle(cornerRadius: 2.5).fill(Theme.highlight).frame(height: 9)
                            .overlay(alignment: .leading) {
                                Capsule().fill(Theme.accent).frame(width: 16, height: 4).padding(.leading, 3)
                            }
                    } else {
                        Capsule().fill(Theme.quiet.opacity(0.35)).frame(height: 5)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(5).frame(width: 40).background(RoundedRectangle(cornerRadius: 5).fill(Theme.panel))
            RoundedRectangle(cornerRadius: 5).fill(Theme.surface)
                .overlay {
                    VStack(spacing: 5) {
                        Circle().fill(Theme.logoLowerFlat).frame(width: 7, height: 7)
                        RoundedRectangle(cornerRadius: 3).fill(Theme.input).strokeBorder(Theme.hairline).frame(height: 13)
                            .overlay(alignment: .trailing) { Circle().fill(Theme.accent).frame(width: 7, height: 7).padding(3) }
                            .background { Ellipse().fill(Theme.glow).frame(height: 24).blur(radius: 8).offset(y: 6) }
                    }
                    .padding(.horizontal, 9)
                }
                .clipShape(RoundedRectangle(cornerRadius: 5))
        }
        .padding(6).background(Theme.chrome)
    }
}

/// Both sides of a theme in one picture, cut at a slant, or one of them.
struct SlantedWindow: View {
    var sides = Appearance.automatic

    var body: some View {
        ZStack {
            if sides != .dark { SmallWindow().environment(\.colorScheme, .light) }
            if sides != .light {
                SmallWindow().environment(\.colorScheme, .dark).clipShape(Slanted(isWhole: sides == .dark))
            }
        }
    }

    nonisolated private struct Slanted: Shape {
        let isWhole: Bool
        func path(in area: CGRect) -> Path {
            guard !isWhole else { return Path(area) }
            return Path { path in
                path.move(to: CGPoint(x: area.width * 0.58, y: 0))
                path.addLine(to: CGPoint(x: area.maxX, y: 0))
                path.addLine(to: CGPoint(x: area.maxX, y: area.maxY))
                path.addLine(to: CGPoint(x: area.width * 0.42, y: area.maxY))
                path.closeSubpath()
            }
        }
    }
}

/// A picture with its name below. The chosen one has a ring and stronger words, so it is not told by a color alone.
struct PictureChoice<Picture: View>: View {
    let name: String
    let isChosen: Bool
    var height: CGFloat = 84
    let choose: () -> Void
    @ViewBuilder let picture: Picture

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 5) {
                picture.frame(maxWidth: .infinity).frame(height: height).clipShape(shape)
                    .overlay(shape.strokeBorder(Theme.hairline)).padding(3)
                    .overlay {
                        if isChosen {
                            RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2)
                        }
                    }
                Text(name).font(.system(size: 13, weight: isChosen ? .semibold : .regular)).lineLimit(1)
                    .foregroundStyle(isChosen ? Theme.ink : Theme.quiet).padding(.leading, 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(OneOfSeveral(name: name, isChosen: isChosen, choose: choose))
    }
}

/// A picture that is a radio button for VoiceOver.
struct OneOfSeveral: ViewModifier {
    let name: String
    let isChosen: Bool
    let choose: () -> Void

    func body(content: Content) -> some View {
        content.accessibilityRepresentation {
            Picker(name, selection: Binding(get: { isChosen }, set: { if $0 { choose() } })) { Text(name).tag(true) }
                .pickerStyle(.radioGroup).labelsHidden()
        }
    }
}

/// The ready themes, each as a small window.
struct ThemeGrid: View {
    let look: ProfileLook
    /// The narrowest a picture gets.
    var width: CGFloat = 120
    var height: CGFloat = 78

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: width, maximum: width * 1.5), spacing: 12)], alignment: .leading, spacing: 12
        ) {
            ForEach(ReadyTheme.allCases) { theme in
                PictureChoice(name: theme.name, isChosen: look.look.colors == .ready(theme), height: height) {
                    look.change { $0.colors = .ready(theme) }
                } picture: {
                    SlantedWindow().environment(\.palette, theme.palette)
                }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Theme")
    }
}

/// A theme made from one color, with how much of it is seen.
struct OwnColorRow: View {
    let look: ProfileLook

    private var color: Shade? { if case .own(let color) = look.look.colors { color } else { nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Your color").font(.system(size: 13)).foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                ColorPicker(
                    "Your color",
                    selection: Binding(
                        get: { (color ?? look.palette[.accent].light).cgColor },
                        set: { if let shade = Shade($0) { look.change("color") { $0.colors = .own(shade) } } }),
                    supportsOpacity: false
                )
                .labelsHidden()
            }
            if color != nil {
                HStack(spacing: 10) {
                    Text("Color").font(.system(size: 12)).foregroundStyle(Theme.quiet).accessibilityHidden(true)
                    Slider(
                        value: Binding(get: { look.look.amount }, set: { value in look.change("amount") { $0.amount = value } })
                    ) {
                        Text("How much color")
                    }
                    .labelsHidden().controlSize(.small)
                }
                if let words {
                    Text(words).font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Every color has to move on at least one side: none can be read on near white and on near black.
    private var words: String? {
        switch (look.made.isMovedInLight, look.made.isMovedInDark) {
        case (true, true): "Moved to the nearest color that can be read, in light and in dark."
        case (true, false): "A little darker in light, so that it can be read."
        case (false, true): "A little lighter in dark, so that it can be read."
        case (false, false): nil
        }
    }
}

extension Shade {
    /// Nil for a color that is not one of a screen.
    init?(_ color: CGColor) {
        guard let color = NSColor(cgColor: color)?.usingColorSpace(.sRGB) else { return nil }
        func kept(_ value: CGFloat) -> Double { min(max(value, 0), 1) }
        self.init(red: kept(color.redComponent), green: kept(color.greenComponent), blue: kept(color.blueComponent))
    }
}
