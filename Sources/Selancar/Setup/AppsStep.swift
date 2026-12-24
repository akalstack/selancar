import SelancarAI
import SelancarCore
import SwiftUI

/// Every AI that works with Selancar, also those that are not on this Mac. Nothing has to be chosen here.
struct AppsStep: View {
    let model: SetupModel
    @State private var local: [LocalApp] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepText(
                title: "Your AIs",
                detail: "Selancar works with the plans you already have. Use one, several or none. Settings has the same list.")
            if let center = model.shell.center {
                FadingScroll {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(model.apps) { app in
                            AIAppRow(center: center, provider: app, isShort: true).font(.system(size: 13))
                                // Room for two lines from the beginning, so an answer moves nothing.
                                .frame(minHeight: 58, alignment: .center)
                            Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 30)
                        }
                        others(center)
                    }
                    .padding(.trailing, 2)
                }
                .task {
                    // A run for trying things out starts nobody's AI.
                    guard !center.shared.home.isTemporary else { return }
                    async let apps: Void = center.look()
                    local = await center.localApps()
                    await apps
                }
                .onChange(of: center.shared.signingIn) { before, now in
                    if now.count < before.count { model.comesBack() }
                }
            }
        }
    }

    private func others(_ center: AICenter) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "cpu").font(.system(size: 14)).foregroundStyle(Theme.quiet).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text("Local models and API keys").foregroundStyle(Theme.ink)
                Text(Self.found(local.map(\.name), added: center.sources.filter { $0.provider == .other }.map(\.name)))
                    .font(.caption).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 13)).frame(minHeight: 58)
        .accessibilityElement(children: .combine)
    }

    /// What is there, and where to add more.
    static func found(_ local: [String], added: [String]) -> String {
        let names = added + local.filter { !added.contains($0) }
        guard !names.isEmpty else { return "Add one in Settings, such as Ollama or your own key" }
        return "Found: \(names.joined(separator: ", ")). Add more in Settings"
    }
}
