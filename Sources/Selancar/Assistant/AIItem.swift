import SelancarCore
import SwiftUI

/// Something that belongs to AI. It exists only while its switch is on.
struct AIItem<Content: View>: View {
    let feature: AIFeature
    let name: String
    let ai: AISettings
    @ViewBuilder let content: () -> Content

    init(_ feature: AIFeature, _ name: String, _ ai: AISettings, @ViewBuilder content: @escaping () -> Content) {
        self.feature = feature
        self.name = name
        self.ai = ai
        self.content = content
    }

    var body: some View {
        if ai.isOn(feature) { content().accessibilityIdentifier(AIMark.prefix + name) }
    }
}

/// Every AI item carries this in its accessibility identifier, so a test can look for leftovers.
enum AIMark { static let prefix = "ai." }
