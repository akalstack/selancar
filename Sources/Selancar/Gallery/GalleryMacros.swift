import SelancarCore
import SwiftUI

/// The part **Macros** of the Gallery: those that come with Selancar. They work without AI.
struct GalleryMacros: View {
    let shell: ShellModel
    let layout: GalleryLayout

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            VStack(alignment: .leading, spacing: 18) {
                GalleryTitle(
                    title: say("Macros"),
                    note:
                        say(
                            "Steps that Selancar repeats on a site, without AI. These press what you could press yourself, and none of them blocks, hides or speeds up ads."
                        )
                )
                let column = GridItem(.flexible(), spacing: 16, alignment: .top)
                LazyVGrid(
                    columns: Array(repeating: column, count: layout.hasOneColumn ? 1 : 2), alignment: .leading, spacing: 2
                ) {
                    ForEach(ReadyMacro.allCases) { ReadyMacroRow(shell: shell, ready: $0) }
                }
                .padding(.horizontal, -10)
            }
            if shell.canMakeMacros {
                GallerySection(title: say("Yours"), note: say("Record what you do, or write the steps yourself.")) {
                    HStack(spacing: 8) {
                        Button(say("New Macro…")) { shell.newMacro() }
                        Button(say("All Macros…")) { shell.openSettings(.macros) }
                    }
                }
            }
        }
    }
}

private struct ReadyMacroRow: View {
    let shell: ShellModel
    let ready: ReadyMacro

    var body: some View {
        let macros = shell.macros, mine = macros.all.first { $0.origin == .ready(ready.rawValue) }
        let isOn = mine.map { macros.choices.isOn($0.id) } == true
        HStack(alignment: .top, spacing: 12) {
            Sign("play.square").font(.system(size: 17, weight: .medium)).foregroundStyle(Theme.accent)
                .frame(width: 40, height: 40).background(Rounded(9.6).fill(Theme.accent.opacity(0.14)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(ready.title).words(13, .medium).foregroundStyle(Theme.ink)
                Text(ready.about).words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let mine {
                Button(isOn ? say("Turn Off") : say("Turn On")) { macros.change { $0.turn(mine.id, on: !isOn) } }
                    .accessibilityLabel(isOn ? say("Turn off \(ready.title)") : say("Turn on \(ready.title)"))
            } else {
                Button(say("Add")) { shell.add(ready) }.accessibilityLabel(say("Add \(ready.title)")).disabled(
                    !shell.canMakeMacros)
            }
        }
        .padding(.vertical, 8).padding(.horizontal, 10)
        .accessibilityElement(children: .contain)
    }
}

extension ShellModel {
    /// One that works everywhere asks first where it should.
    func add(_ ready: ReadyMacro) {
        if ready.sites.isEmpty { editMacro(ready.macro()) } else { macros.save(ready.macro(), isOn: true) }
    }
}
