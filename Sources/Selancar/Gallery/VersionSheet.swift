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
            Text("Bring this version back?").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            SkillCompare(old: now, new: version.skill.words, maxHeight: 380)
            Text("The text of now is kept as an earlier version.").font(.system(size: 12)).foregroundStyle(Theme.quiet)
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Bring Back", action: bringBack).buttonStyle(.main).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 640).background(Theme.surface).buttonStyle(.quiet)
    }
}
