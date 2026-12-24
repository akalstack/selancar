import AppKit
import SelancarCore
import SwiftUI
import UniformTypeIdentifiers

/// The part **Themes** of the Gallery: whole ones that come with Selancar, and the person's own.
struct GalleryThemes: View {
    let shell: ShellModel
    let model: GalleryModel
    let layout: GalleryLayout

    var body: some View {
        let look = shell.space.look
        VStack(alignment: .leading, spacing: 30) {
            if look.isFixed {
                GalleryTitle(title: "Themes")
                Text("A private window always has the same look.").words(13).foregroundStyle(Theme.quiet)
            } else {
                VStack(alignment: .leading, spacing: 18) {
                    GalleryTitle(
                        title: "Themes",
                        note: "A theme changes colors, pictures, letters, icons and corners. Each has a light and a dark side.")
                    ThemeCards(
                        shell: shell, model: model, themes: ThemeScene.allCases.map { $0.theme() }, layout: layout, canMake: true)
                }
                if !look.saved.isEmpty {
                    GallerySection(title: "Yours") { ThemeCards(shell: shell, model: model, themes: look.saved, layout: layout) }
                }
                GallerySection(title: "Only colors") { ThemeGrid(look: look, width: 150, height: 96) }
            }
        }
    }
}

struct ThemeCards: View {
    let shell: ShellModel
    let model: GalleryModel
    let themes: [BrowserTheme]
    let layout: GalleryLayout
    var canMake = false

    var body: some View {
        let column = GridItem(.flexible(), spacing: 16, alignment: .top)
        LazyVGrid(columns: Array(repeating: column, count: layout.hasOneColumn ? 2 : 3), spacing: 20) {
            if canMake { MakeCard { shell.customize(from: .pointer) } }
            ForEach(themes) { ThemeCard(shell: shell, model: model, theme: $0) }
        }
    }
}

private struct MakeCard: View {
    let action: () -> Void

    var body: some View {
        PictureCard(title: "Make your own", line: "Colors, pictures, letters and icons", hint: "", open: action) {
            Theme.field.overlay {
                Sign("paintpalette").font(.system(size: 28, weight: .light)).foregroundStyle(Theme.accent)
            }
        } trailing: {
        }
    }
}

private struct ThemeCard: View {
    let shell: ShellModel
    let model: GalleryModel
    let theme: BrowserTheme

    var body: some View {
        PictureCard(
            title: theme.name, line: theme.line.isEmpty ? theme.maker.isEmpty ? "Yours" : "By \(theme.maker)" : theme.line
        ) {
            model.open(.theme(theme.id), from: theme.id)
        } picture: {
            ThemePreview(look: shell.space.look, theme: theme)
        } trailing: {
            UseTheme(shell: shell, theme: theme)
        }
        .id(theme.id)
        .contextMenu { ThemeActions(shell: shell, theme: theme, model: model) }
    }
}

/// Puts it on, and says when it is worn.
struct UseTheme: View {
    let shell: ShellModel
    let theme: BrowserTheme
    @State private var isBusy = false

    var body: some View {
        let isWorn = shell.space.look.isWearing(theme)
        Button(isBusy ? "Drawing…" : isWorn ? "In Use" : "Use") {
            guard !isWorn else { return }
            isBusy = true
            Task {
                await shell.wear(theme)
                isBusy = false
            }
        }
        .disabled(isBusy || isWorn).fixedSize()
        .accessibilityLabel(isWorn ? "\(theme.name) is in use" : "Use \(theme.name)")
    }
}

/// A theme as a small window, both sides in one.
struct ThemePreview: View {
    let look: ProfileLook
    let theme: BrowserTheme
    var sides = Appearance.automatic
    @State private var pictures: SmallPictures?

    var body: some View {
        SlantedWindow(sides: sides, pictures: pictures ?? SmallPictures())
            .environment(\.palette, theme.look.made().palette).environment(\.style, theme.look.style)
            .task(id: theme.id) { pictures = await look.small(theme) }
    }
}

private struct ThemeActions: View {
    let shell: ShellModel
    let theme: BrowserTheme
    let model: GalleryModel

    var body: some View {
        Button("Save as a File…") { shell.saveThemeFile(theme) }
        if shell.space.look.saved.contains(where: { $0.id == theme.id }) {
            Button("Rename…") { shell.renameTheme(theme) }
            Button("Remove…", role: .destructive) {
                guard shell.removeTheme(theme), case .theme = model.address else { return }
                model.open(.part(.themes))
            }
        }
    }
}

/// A page for one theme: both sides, what it changes, and who made it.
struct GalleryThemePage: View {
    let shell: ShellModel
    let model: GalleryModel
    let theme: BrowserTheme
    let layout: GalleryLayout

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                ForEach([Appearance.light, .dark]) { side in
                    ThemePreview(look: shell.space.look, theme: theme, sides: side)
                        .frame(height: layout.isNarrow ? 150 : 260).clipShape(Rounded(14))
                        .overlay(Rounded(14).strokeBorder(Theme.hairline))
                        .accessibilityElement().accessibilityLabel("\(theme.name), \(side.rawValue)")
                }
            }
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(theme.name).words(20, .semibold).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    if !theme.line.isEmpty { Text(theme.line).words(13).foregroundStyle(Theme.quiet) }
                }
                Spacer(minLength: 8)
                Menu {
                    ThemeActions(shell: shell, theme: theme, model: model)
                } label: {
                    Label("More", sign: "ellipsis").labelStyle(.iconOnly).words(13, .semibold)
                        .foregroundStyle(Theme.symbol).frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                UseTheme(shell: shell, theme: theme)
            }
            FactRows(facts: [
                Fact("By", theme.maker.isEmpty ? "You" : theme.maker), Fact("Letters", theme.look.style.font.name),
                Fact("Icons", theme.look.style.icons.name), Fact("Corners", corners), Fact("Pictures", pictures),
            ])
            .padding(.vertical, 6).card()
            if !theme.credits.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Where the pictures are from").words(13, .semibold).foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(theme.credits, id: \.self) { credit in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("“\(credit.title)” by \(credit.maker), \(credit.license)").words(12).foregroundStyle(Theme.ink)
                            if let address = credit.address { Text(address).words(12).foregroundStyle(Theme.quiet).lineLimit(1) }
                        }
                        .textSelection(.enabled)
                    }
                }
            }
            Text("A theme never hides or moves anything, and questions, warnings and the name of the site stay as they are.")
                .words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var corners: String {
        switch theme.look.style.corners {
        case ..<0.25: "Square"
        case ..<0.75: "A little round"
        case ..<1.15: "Round"
        default: "Very round"
        }
    }

    private var pictures: String {
        if ThemeScene.allCases.contains(where: { $0.theme().id == theme.id }) { return "Sidebar and new tab, drawn for Selancar" }
        let names = PicturePlace.allCases.filter { theme.look.picture(at: $0) != nil }.map(\.name)
        return names.isEmpty ? "None" : names.formatted(.list(type: .and))
    }
}

// MARK: Doing it

extension UTType {
    static let selancarTheme = UTType(filenameExtension: ThemeFile.ending, conformingTo: .json) ?? .json
}

extension ShellModel {
    func wear(_ theme: BrowserTheme) async {
        do throws(OwnPictures.Problem) { try await space.look.wear(theme) } catch {
            tellTheme("The theme can't be used.", error.words)
        }
    }

    func saveThemeFile(_ theme: BrowserTheme) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.selancarTheme]
        panel.nameFieldStringValue = theme.name
        panel.message = "The file has the colors, the pictures and the names of the letters. Nothing about you."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do { try await space.look.file(of: theme).write(to: url, options: .atomic) } catch {
                tellTheme("The theme can't be saved.", error.localizedDescription)
            }
        }
    }

    func openThemeFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.selancarTheme, .json]
        panel.prompt = "Use"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await openTheme(at: url) }
    }

    func openTheme(at url: URL) async {
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= ThemeFile.mostBytes else { throw ThemeFile.Problem.tooLarge }
            if let theme = try await space.look.open(Data(contentsOf: url)) { try await space.look.wear(theme) }
        } catch let problem as ThemeFile.Problem { tellTheme("This theme can't be opened.", problem.words) } catch {
            tellTheme("This theme can't be opened.", error.localizedDescription)
        }
    }

    func renameTheme(_ theme: BrowserTheme) {
        if let name = askThemeName("Rename “\(theme.name)”", theme.name, button: "Rename") { space.look.rename(theme.id, name) }
    }

    /// - Returns: The name, or nil when the person thought better of it.
    func askThemeName(_ title: String, _ name: String, button: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: name)
        field.frame = CGRect(x: 0, y: 0, width: 240, height: 24)
        field.setAccessibilityLabel("Name of the theme")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.trimmed.isEmpty else { return nil }
        return field.stringValue.trimmed
    }

    func removeTheme(_ theme: BrowserTheme) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Remove “\(theme.name)”?"
        alert.informativeText = "It can't be brought back. If you wear it now, your browser keeps looking like this."
        alert.addButton(withTitle: "Remove").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        space.look.remove(theme.id)
        return true
    }

    private func tellTheme(_ title: String, _ words: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = words
        alert.runModal()
    }
}
