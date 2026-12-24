import SwiftUI

/// A quiet field that searches the list below it.
struct SearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.quiet)
                .accessibilityHidden(true)
            PromptField(prompt, text: $text, prompt: prompt).textFieldStyle(.plain).labelsHidden().font(.system(size: 13))
                .foregroundStyle(Theme.ink).autocorrectionDisabled().accessibilityLabel(prompt)
                .onExitCommand { text = "" }
        }
        .padding(.horizontal, 9).frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.field))
    }
}
