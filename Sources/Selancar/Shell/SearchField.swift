import SwiftUI

/// A quiet field that searches the list below it.
struct SearchField: View {
    @Binding var text: String
    let prompt: String
    /// What it says to VoiceOver, when that is more than the prompt.
    var label: String?

    var body: some View {
        HStack(spacing: 7) {
            Sign("magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.symbol)
                .accessibilityHidden(true)
            PromptField(prompt, text: $text, prompt: prompt).textFieldStyle(.plain).labelsHidden().words(13)
                .foregroundStyle(Theme.ink).autocorrectionDisabled().accessibilityLabel(label ?? prompt)
                .onExitCommand { text = "" }
        }
        .padding(.horizontal, 10).frame(height: 32)
        .background { QuietField() }
    }
}
