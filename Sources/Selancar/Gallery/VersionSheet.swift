import SelancarAI
import SelancarCore
import SwiftUI

/// An earlier version of a skill beside the one of now.
struct VersionSheet: View {
    let now: SkillWords
    let version: SkillVersion
    let close: () -> Void
    let bringBack: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(say("Bring this version back?")).words(15, .semibold).foregroundStyle(Theme.ink)
            SkillCompare(old: now, new: version.skill.words, maxHeight: 380)
            Text(say("The text of now is kept as an earlier version.")).words(12).foregroundStyle(Theme.quiet)
            HStack {
                Spacer()
                Button(say("Cancel"), action: close).keyboardShortcut(.cancelAction)
                Button(say("Bring Back"), action: bringBack).buttonStyle(.main).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 640).background(Theme.surface).buttonStyle(.quiet)
    }
}
