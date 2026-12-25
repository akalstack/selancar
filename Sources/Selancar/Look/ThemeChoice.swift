import AppKit
import SelancarCore
import SwiftUI

/// The Selancar window in small, in the real colors of a theme: a new tab with its light, and the sidebar.
struct SmallWindow: View {
    /// What lies behind its sidebar and its page.
    var pictures = SmallPictures()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { window in content(isNarrow: window.size.width < 110) }
    }

    private func content(isNarrow: Bool) -> some View {
        HStack(spacing: isNarrow ? 4 : 5) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(0..<3) { row in
                    if row == 1 {
                        Rounded(2.5).fill(Theme.highlight).frame(height: 9)
                            .overlay(alignment: .leading) {
                                Capsule().fill(Theme.accent).frame(width: isNarrow ? 9 : 16, height: 4).padding(.leading, 3)
                            }
                    } else {
                        Capsule().fill(Theme.quiet.opacity(0.35)).frame(height: 5)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(isNarrow ? 4 : 5).frame(width: isNarrow ? 24 : 40)
            .background {
                Rounded(5).fill(Theme.panelLayer).overlay {
                    SmallPicture(image: pictures.sidebar[scheme == .dark], opacity: pictures.opacity[.sidebar])
                }.clipShape(
                    Rounded(5))
            }
            Rounded(5).fill(Theme.pageLayer).overlay {
                SmallPicture(image: pictures.page[scheme == .dark], opacity: pictures.opacity[.newTab])
            }
            .overlay {
                VStack(spacing: 5) {
                    Circle().fill(Theme.logoLowerFlat).frame(width: 7, height: 7)
                    Rounded(3).fill(Theme.input).strokeBorder(Theme.hairline).frame(height: 13)
                        .overlay(alignment: .trailing) { Circle().fill(Theme.accent).frame(width: 7, height: 7).padding(3) }
                        .background { Ellipse().fill(Theme.glow).frame(height: 24).blur(radius: 8).offset(y: 6) }
                }
                .padding(.horizontal, isNarrow ? 5 : 9)
            }
            .clipShape(Rounded(5))
        }
        .padding(isNarrow ? 4 : 6).background { FrameGround() }
    }
}

/// The pictures of a theme in small, by whether they are for the dark side.
struct SmallPictures {
    var sidebar: [Bool: CGImage] = [:], page: [Bool: CGImage] = [:]
    var opacity: [PicturePlace: Double] = [:]
}

private struct SmallPicture: View {
    let image: CGImage?
    let opacity: Double?

    var body: some View {
        if let image {
            Color.clear.overlay { Image(decorative: image, scale: 1).resizable().scaledToFill() }.clipped().opacity(opacity ?? 1)
        }
    }
}

/// Both sides of a theme in one picture, cut at a slant, or one of them.
struct SlantedWindow: View {
    var sides = Appearance.automatic
    var pictures = SmallPictures()
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            if sides != .dark { SmallWindow(pictures: pictures).environment(\.colorScheme, .light) }
            if sides != .light {
                SmallWindow(pictures: pictures).environment(\.colorScheme, .dark).clipShape(Slanted(isWhole: sides == .dark))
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
        let shape = Rounded(Theme.buttonRadius)
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 5) {
                picture.frame(maxWidth: .infinity).frame(height: height).clipShape(shape)
                    .overlay(shape.strokeBorder(Theme.hairline)).padding(3)
                    .overlay {
                        if isChosen {
                            Rounded(Theme.buttonRadius + 3).strokeBorder(Theme.accent, lineWidth: 2)
                        }
                    }
                Text(name).words(12, isChosen ? .medium : .regular).lineLimit(1).minimumScaleFactor(0.9)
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
        Columns(width: width) {
            ForEach(ReadyTheme.allCases) { theme in
                PictureChoice(name: theme.name, isChosen: look.look.colors == .ready(theme), height: height) {
                    look.change { $0.colors = .ready(theme) }
                } picture: {
                    SlantedWindow().environment(\.palette, theme.palette)
                }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(say("Theme"))
    }

    /// As many beside each other as there is room for.
    struct Columns<Pictures: View>: View {
        let width: CGFloat
        @ViewBuilder let pictures: Pictures

        var body: some View {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: width, maximum: width * 1.5), spacing: 12)], alignment: .leading,
                spacing: 12
            ) { pictures }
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
