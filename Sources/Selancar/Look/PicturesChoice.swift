import AppKit
import SelancarCore
import SwiftUI
import UniformTypeIdentifiers

/// The pictures of the browser, one place at a time.
struct PicturesChoice: View {
    let look: ProfileLook
    let customizer: Customizer
    @State private var place = PicturePlace.sidebar
    @Environment(\.colorScheme) private var scheme

    private var side: Side { Side(isDark: scheme == .dark) }

    var body: some View {
        ChoiceRow(name: say("Place"), all: PicturePlace.allCases, chosen: place, title: \.name) { place = $0 }
        let picture = look.look.picture(at: place)
        if let picture {
            if let image = look.picture(at: place, side)?.image {
                PicturePlacer(look: look, place: place, side: side, image: image, placed: picture[side])
                if max(image.width, image.height) < OwnPictures.small {
                    note(say("This picture is small, so it looks soft in a large window."))
                }
            }
            SliderLine(
                name: say("Opacity"), value: picture.opacity(at: place), range: ThemePicture.opacities, isInPercent: true
            ) { value in
                look.change("opacity") {
                    var picture = picture
                    picture.setOpacity(value)
                    $0.setPicture(picture, at: place)
                }
            }
            if !look.isPictured(place) { note(say("Your Mac asks for calm surfaces, so this picture isn't shown.")) }
            if place == .newTab, !look.pictureColors.isEmpty { colors }
        } else if place == .chat {
            note(say("Seen until the first message. Long text always has plain ground."))
        } else if place == .bar {
            note(say("Seen with tabs on top."))
        }
        PictureButton(
            title: customizer.isReading
                ? say("Reading the picture…") : picture == nil ? say("Your picture…") : say("Another picture…"),
            isBusy: customizer.isReading
        ) {
            customizer.use($0, in: look, at: place, isForDark: false)
        }
        if let picture {
            HStack {
                if picture.dark == nil {
                    Button(say("Another for Dark…")) {
                        if let file = PictureButton.choose() { customizer.use(file, in: look, at: place, isForDark: true) }
                    }
                } else {
                    Button(say("Same in Dark")) {
                        look.change {
                            var picture = picture
                            picture.dark = nil
                            $0.setPicture(picture, at: place)
                        }
                    }
                }
                Spacer()
                Button(say("Remove")) { look.change { $0.setPicture(nil, at: place) } }
            }
            .disabled(customizer.isReading)
        }
        if let problem = customizer.problem {
            Text(problem).words(12).foregroundStyle(Theme.warning).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func note(_ words: String) -> some View {
        Text(words).words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
    }

    private var colors: some View {
        HStack(spacing: 8) {
            Text(say("Theme from it")).words(13).foregroundStyle(Theme.ink)
            Spacer(minLength: 4)
            ForEach(Array(look.pictureColors.enumerated()), id: \.offset) { index, color in
                let isChosen = look.look.colors == .own(Blend(color))
                Button {
                    look.change { $0.colors = .own(Blend(color)) }
                } label: {
                    Circle().fill(ThemeColor(.any(color))).frame(width: 22, height: 22)
                        .overlay { Circle().strokeBorder(Theme.hairline) }
                        .padding(3).overlay { if isChosen { Circle().strokeBorder(Theme.accent, lineWidth: 2) } }
                }
                .buttonStyle(PressStyle(scale: 0.94))
                .accessibilityLabel(say("Color \(index + 1) of the picture"))
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
    }
}

/// A small picture with a clear ground, in the sidebar and on a new tab.
struct FigureChoice: View {
    let look: ProfileLook
    let customizer: Customizer

    var body: some View {
        if let figure = look.look.figure {
            if let image = look.figureImage {
                Image(decorative: image, scale: 1).resizable().scaledToFit().frame(maxWidth: .infinity).frame(height: 90)
                    .background { QuietField() }
            }
            SliderLine(name: say("Size"), value: figure.size, range: ThemeFigure.sizes) { value in
                look.change("figure") { $0.figure?.setSize(value) }
            }
            line(say("In the sidebar"), figure.isInSidebar) { isOn in look.change { $0.figure?.isInSidebar = isOn } }
            line(say("On a new tab"), figure.isOnNewTab) { isOn in look.change { $0.figure?.isOnNewTab = isOn } }
        } else {
            Text(say("A small picture with a clear ground, where there is room for it.")).words(12)
                .foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
        PictureButton(title: look.look.figure == nil ? say("Your figure…") : say("Another figure…"), isBusy: customizer.isReading)
        {
            customizer.useFigure($0, in: look)
        }
        if look.look.figure != nil {
            Button(say("Remove")) { look.change { $0.figure = nil } }
        }
    }

    private func line(_ title: String, _ isOn: Bool, set: @escaping (Bool) -> Void) -> some View {
        HStack {
            Text(title).words(13).foregroundStyle(Theme.ink).accessibilityHidden(true)
            Spacer(minLength: 8)
            SwitchButton(title: title, isOn: isOn, set: set)
        }
    }
}

/// Opens a file or takes one that is dropped.
private struct PictureButton: View {
    let title: String
    let isBusy: Bool
    let use: (URL) -> Void
    @State private var isAimedAt = false

    var body: some View {
        Button {
            if let file = Self.choose() { use(file) }
        } label: {
            HStack(spacing: 8) {
                Sign("photo.badge.plus").font(.system(size: 13)).foregroundStyle(Theme.accent)
                Text(title).words(13).foregroundStyle(Theme.ink)
                Spacer(minLength: 4)
                Text(say("or drop one")).words(12).foregroundStyle(Theme.quiet)
            }
            .padding(.horizontal, 10).frame(height: 34)
            .background { if isAimedAt { Rounded(Theme.buttonRadius).fill(Theme.selected) } else { QuietField() } }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.99)).disabled(isBusy)
        .dropDestination(for: URL.self) { files, _ in
            guard let file = files.first, file.isFileURL else { return false }
            use(file)
            return true
        } isTargeted: {
            isAimedAt = $0
        }
    }

    static func choose() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = say("A copy stays in this profile, on this Mac.")
        panel.prompt = say("Use")
        return panel.runModal() == .OK ? panel.url : nil
    }
}

private struct SliderLine: View {
    let name: String
    let value: Double
    let range: ClosedRange<Double>
    var isInPercent = false
    let set: (Double) -> Void

    private var number: String {
        value.formatted(.percent.precision(.fractionLength(0)).locale(Language.current.locale))
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(name).words(12).foregroundStyle(Theme.quiet).frame(width: 56, alignment: .leading).accessibilityHidden(true)
            Slider(value: Binding(get: { value }, set: set), in: range) { Text(name) }
                .labelsHidden().controlSize(.small).accessibilityValue(isInPercent ? number : "")
            if isInPercent {
                Text(number).words(12).monospacedDigit().foregroundStyle(Theme.quiet).frame(width: 38, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// The picture in the shape of its place: drag it, and make it larger.
private struct PicturePlacer: View {
    let look: ProfileLook
    let place: PicturePlace
    let side: Side
    let image: CGImage
    let placed: PlacedPicture
    @State private var last = CGSize.zero

    private var shape: CGSize {
        switch place {
        case .sidebar: CGSize(width: 110, height: 250)
        case .chat: CGSize(width: 140, height: 250)
        case .bar: CGSize(width: 284, height: 40)
        case .newTab: CGSize(width: 284, height: 183)
        }
    }

    var body: some View {
        let size = CGSize(width: image.width, height: image.height), frame = placed.rect(of: size, in: shape)
        Color.clear.frame(width: shape.width, height: shape.height)
            .overlay(alignment: .topLeading) {
                Image(decorative: image, scale: 1).resizable().frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
            }
            // As it lies in its place.
            .overlay { Color(cgColor: look.palette[place.ground][side].opacity(look.veil(at: place, side)).cgColor) }
            .clipShape(Rounded(10)).contentShape(Rectangle())
            .overlay { Rounded(10).strokeBorder(Theme.hairline) }
            .gesture(
                DragGesture(minimumDistance: 1).onChanged { drag in
                    let step = CGSize(width: drag.translation.width - last.width, height: drag.translation.height - last.height)
                    last = drag.translation
                    look.change("picture") { $0.placePicture(at: place, side) { $0.drag(by: step, of: size, in: shape) } }
                }
                .onEnded { _ in last = .zero }
            )
            .frame(maxWidth: .infinity)
            .accessibilityElement().accessibilityLabel(say("Place of the picture"))
            .accessibilityHint(say("The arrow keys move it"))
            .focusable()
            .onMoveCommand { way in
                let step = 0.05
                let (x, y) = (way == .left ? -step : way == .right ? step : 0, way == .up ? -step : way == .down ? step : 0)
                look.change("picture") {
                    $0.placePicture(at: place, side) { $0.place(scale: $0.scale, x: $0.x + x, y: $0.y + y) }
                }
            }
        SliderLine(name: say("Size"), value: placed.scale, range: PlacedPicture.scales) { scale in
            look.change("size") { $0.placePicture(at: place, side) { $0.place(scale: scale, x: $0.x, y: $0.y) } }
        }
    }
}
