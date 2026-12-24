import SwiftUI

/// A quiet field that searches the list below it.
struct SearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 7) {
            Sign("magnifyingglass").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.symbol)
                .accessibilityHidden(true)
            PromptField(prompt, text: $text, prompt: prompt).textFieldStyle(.plain).labelsHidden().words(13)
                .foregroundStyle(Theme.ink).autocorrectionDisabled().accessibilityLabel(prompt)
                .onExitCommand { text = "" }
        }
        .padding(.horizontal, 9).frame(height: 28)
        .background(Rounded(8).fill(Theme.field))
    }
}
