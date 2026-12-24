import SelancarCore
import SwiftUI

/// The window in small, drawn from the same geometry as the real one, so one can turn into the other.
struct WindowPicture: View {
    @Environment(\.palette) private var palette
    let model: SetupModel
    let window: CGSize

    var body: some View {
        GeometryReader { area in
            // The AI step shows a page with everything AI adds to it. The others show the new tab.
            let showsPage = model.step == .ai || model.step == .apps
            let ai = model.shell.ai
            let layout = ShellLayout(
                window: window, tabs: model.shell.look.tabs, isSidebarOpen: true, side: model.shell.look.side,
                isAssistantOpen: true,
                hasAssistant: ai.isOn(.chat), view: showsPage ? .page : .start, hasPage: showsPage)
            ZStack(alignment: .topLeading) {
                Theme.chrome
                RoundedRectangle(cornerRadius: Theme.sidebarRadius, style: .continuous).fill(Theme.panel).strokeBorder(
                    Theme.hairline
                )
                .place(layout.sidebar)
                HStack(spacing: 8) {
                    ForEach(Array(Theme.windowButtons.enumerated()), id: \.offset) {
                        Circle().fill($0.element).frame(width: 12, height: 12)
                    }
                }
                .offset(x: 20, y: 20)
                RoundedRectangle(cornerRadius: Theme.pageRadius, style: .continuous).fill(Theme.surface).strokeBorder(
                    Theme.hairline
                )
                .place(layout.page)
                RoundedRectangle(cornerRadius: Theme.pageRadius, style: .continuous).fill(Theme.surface).place(layout.addressBar)
                    .opacity(showsPage ? 1 : 0)
                tabs(layout)
                if showsPage { page(layout, ai).transition(.opacity) } else { newTab(layout, ai).transition(.opacity) }
                panel(layout, ai)
            }
            .frame(width: window.width, height: window.height, alignment: .topLeading)
            .scaleEffect(area.size.width / max(window.width, 1), anchor: .topLeading)
            .frame(width: area.size.width, height: area.size.height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline))
            .shadow(color: Theme.shadow.opacity(0.16), radius: 24, y: 10)
        }
    }

    // MARK: Parts

    private func tabs(_ layout: ShellLayout) -> some View {
        let isVertical = layout.tabs == .vertical
        let area = layout.tabArea(contentWidth: .infinity)
        let pins = model.arrived.count
        let pinWidth: CGFloat = isVertical ? 50 : 36
        let pinRoom = pins == 0 ? 0 : isVertical ? 0 : CGFloat(pins) * (pinWidth + 4) + 6
        let tabWidth = isVertical ? area.width : max(0, (area.width - 6 - pinRoom) / 4)
        let corner: CGFloat = isVertical ? Theme.tabRadius : 14, inset: CGFloat = isVertical ? 0 : 3
        let below: CGFloat = pins > 0 && isVertical ? 52 : 0
        return ZStack(alignment: .topLeading) {
            if !isVertical { Capsule().fill(Theme.field).frame(width: area.width, height: area.height) }
            ForEach(0..<4, id: \.self) { index in
                // They come from the side of the choices, one after the other.
                SiteTile(name: model.arrived.indices.contains(index) ? model.arrived[index] : "", size: 22)
                    .frame(width: pinWidth, height: isVertical ? 40 : 28)
                    .background(RoundedRectangle(cornerRadius: isVertical ? 9 : 14, style: .continuous).fill(Theme.field))
                    .offset(x: inset + CGFloat(index) * (pinWidth + 4), y: inset)
                    .offset(x: index >= pins ? -260 : 0, y: index >= pins ? 120 : 0)
                    .opacity(index >= pins ? 0 : 1)
                    .animation(model.shell.motion.move(.setupStep)?.delay(Double(index) * 0.05), value: pins)
            }
            ForEach(0..<4, id: \.self) { index in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 5).fill(index == 0 ? Theme.accent : Theme.quiet.opacity(0.45))
                        .frame(width: 16, height: 16)
                    RoundedRectangle(cornerRadius: 4).fill(Theme.quiet.opacity(index == 0 ? 0.6 : 0.35))
                        .frame(width: [84, 104, 70, 92][index], height: 8)
                }
                .padding(.leading, 10)
                .frame(width: tabWidth, height: isVertical ? 36 : 28, alignment: isVertical ? .leading : .center)
                .clipped()
                .background(
                    RoundedRectangle(cornerRadius: corner, style: .continuous).fill(
                        index == 0 ? Theme.highlight : .clear)
                )
                .offset(
                    x: isVertical ? 0 : inset + pinRoom + CGFloat(index) * tabWidth,
                    y: isVertical ? below + CGFloat(index) * 40 : inset)
            }
            if model.shell.ai.isOn(.tidy), isVertical {
                Label("Tidy", systemImage: "square.3.layers.3d").font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .offset(x: 12, y: area.height - 40)
                    .transition(.opacity)
            }
        }
        .offset(x: area.minX, y: area.minY)
    }

    private func newTab(_ layout: ShellLayout, _ ai: AISettings) -> some View {
        let input = layout.input()
        return ZStack(alignment: .topLeading) {
            let light = min(660, layout.card.width)
            RadialGradient(colors: [Theme.glow.color(palette), .clear], center: .center, startRadius: 0, endRadius: light / 2)
                .scaleEffect(y: 0.3).frame(width: light, height: light)
                .offset(x: input.midX - light / 2, y: input.midY + 40 - light / 2)
            LogoView().frame(width: ShellLayout.startLogo, height: ShellLayout.startLogo)
                .offset(
                    x: input.midX - ShellLayout.startLogo / 2, y: input.minY - ShellLayout.startGap - ShellLayout.startLogo)
            HStack(alignment: .bottom) {
                line(180).frame(maxHeight: .infinity, alignment: .top)
                Spacer()
                Text(ai.isOn(.chat) ? "Ask AI" : "Search").font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 12).frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent))
            }
            .padding(.leading, 20).padding(.trailing, 10).padding(.top, 22).padding(.bottom, 10)
            .frame(width: input.width, height: input.height)
            .background(
                RoundedRectangle(cornerRadius: Theme.inputRadius, style: .continuous).fill(Theme.input).strokeBorder(
                    Theme.hairline)
            )
            .offset(x: input.minX, y: input.minY)
        }
    }

    private func page(_ layout: ShellLayout, _ ai: AISettings) -> some View {
        let page = layout.page
        let width = max(0, min(page.width - 96, 460))
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6).fill(Theme.ink.opacity(0.7)).frame(width: min(240, width * 0.55), height: 20)
            ForEach(0..<9, id: \.self) { index in
                line(width * [1, 0.94, 0.98, 0.6, 1, 0.92, 0.97, 0.88, 0.45][index]).offset(y: 56 + CGFloat(index) * 30)
            }
            if ai.isOn(.writing) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 5).fill(Theme.accent.opacity(0.2)).frame(width: width * 0.7, height: 22)
                    chip("Explain").offset(x: 10, y: 28)
                }
                .offset(y: 109)
                .transition(.opacity)
            }
            if ai.isOn(.browsing) {
                Image(systemName: "cursorarrow").font(.system(size: 34, weight: .semibold)).foregroundStyle(Theme.accent)
                    .offset(x: width * 0.62, y: 250)
                    .transition(.opacity)
            }
        }
        .offset(x: page.minX + 48, y: page.minY + 48)
    }

    private func panel(_ layout: ShellLayout, _ ai: AISettings) -> some View {
        let frame = layout.chat()
        let input = layout.input()
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Theme.sidebarRadius, style: .continuous).fill(Theme.panel).strokeBorder(
                    Theme.hairline)
                VStack(alignment: .leading, spacing: 14) {
                    RoundedRectangle(cornerRadius: 14).fill(Theme.field).frame(width: 190, height: 38)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    ForEach([1, 0.92, 0.97, 0.5], id: \.self) { line((frame.width - 40) * $0) }
                }
                .padding(20).padding(.top, 46)
            }
            .place(frame)
            .opacity(layout.view == .page ? 1 : 0)
            RoundedRectangle(cornerRadius: Theme.inputRadius, style: .continuous).fill(Theme.input).strokeBorder(Theme.hairline)
                .place(input)
                .opacity(layout.view == .page ? 1 : 0)
            if ai.isOn(.suggestions), layout.view == .page {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach([0.62, 0.48], id: \.self) { part in
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.turn.down.right").font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.accent)
                            line(input.width * part)
                        }
                    }
                }
                .offset(x: input.minX + 10, y: input.minY - 70)
                .transition(.opacity)
            }
            if ai.isOn(.chat) {
                Image(systemName: layout.view == .page ? "xmark" : "bubble.left").font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .place(layout.assistantButton)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
    }

    private func chip(_ text: String) -> some View {
        Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.accent)
            .padding(.horizontal, 12).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.input).strokeBorder(Theme.hairline))
    }

    private func line(_ width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4).fill(Theme.quiet.opacity(0.32)).frame(width: max(0, width), height: 9)
    }
}

extension View {
    fileprivate func place(_ frame: CGRect) -> some View {
        self.frame(width: max(0, frame.width), height: max(0, frame.height)).offset(x: frame.minX, y: frame.minY)
    }
}
