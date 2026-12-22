import SwiftUI

/// The site's icon and its loading state, in one place.
///
/// While a page loads the icon steps back and a ring shows progress around it. When the page is
/// ready the ring closes and leaves, and the icon comes forward again. Nothing is swapped.
struct LoadingGlyph: View {
    let icon: NSImage?
    var fallback = "globe"
    let isLoading: Bool
    let progress: Double
    var hasFailed = false

    @Environment(MotionSettings.self) private var motion
    @State private var startedAt = Date.now

    var body: some View {
        ZStack {
            iconView
                .frame(width: 16, height: 16)
                .scaleEffect(isLoading ? 0.6 : 1)
            // The clock stops with the loading, so the ring leaves from the angle it has.
            TimelineView(.animation(paused: !isLoading || motion.effects == .reduced)) { context in
                Circle()
                    .trim(from: 0, to: isLoading ? max(0.14, min(progress, 0.96)) : 1)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 1.75, lineCap: .round))
                    .rotationEffect(.degrees(context.date.timeIntervalSince(startedAt) * 300))
            }
            .frame(width: 17, height: 17)
            .scaleEffect(isLoading ? 1 : 1.3)
            .opacity(isLoading ? 1 : 0)
        }
        .frame(width: 20, height: 20)
        .animation(motion.move(.loading) ?? motion.fade, value: isLoading)
        .animation(motion.move(.loading), value: progress)
        .accessibilityLabel(isLoading ? "Loading" : "")
    }

    @ViewBuilder private var iconView: some View {
        if hasFailed {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12)).foregroundStyle(Theme.warning)
        } else if let icon {
            Image(nsImage: icon).resizable().interpolation(.high).scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
        } else {
            Image(systemName: fallback).font(.system(size: 13)).foregroundStyle(Theme.quiet)
        }
    }
}
