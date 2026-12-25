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
                isAssistantOpen: showsPage && ai.isOn(.chat),
                hasAssistant: ai.isOn(.chat), view: showsPage ? .page : .start, hasPage: showsPage)
            ZStack(alignment: .topLeading) {
                FrameGround()
                if layout.tabs == .vertical { sheet(Theme.panelLayer).place(layout.sidebar).transition(.opacity) }
                sheet(Theme.pageLayer).place(layout.sheet)
                HStack(spacing: 8) {
                    ForEach(Array(Theme.windowButtons.enumerated()), id: \.offset) {
                        Circle().fill($0.element).frame(width: 14, height: 14)
                    }
                }
                .offset(x: 19, y: layout.tabs == .vertical ? 19 : (ShellLayout.tabRow - 14) / 2)
                toolbar(layout, showsPage: showsPage, ai)
                tabs(layout)
                if showsPage { page(layout, ai).transition(.opacity) } else { newTab(layout, ai).transition(.opacity) }
                if layout.isAssistantOpen { panel(layout, ai).transition(.opacity) }
            }
            .frame(width: window.width, height: window.height, alignment: .topLeading)
            .scaleEffect(area.size.width / max(window.width, 1), anchor: .topLeading)
            .frame(width: area.size.width, height: area.size.height, alignment: .topLeading)
            .clipShape(Rounded(12))
            .overlay(Rounded(12).strokeBorder(Theme.hairline))
            .shadow(color: Theme.shadow.opacity(0.2), radius: 34, y: 16)
        }
    }

    private func sheet(_ color: ThemeColor) -> some View {
        Rounded(Theme.sheetRadius).fill(color).shadow(color: Theme.shadow.opacity(0.08), radius: 6, y: 1)
    }

    // MARK: Parts

    private func toolbar(_ layout: ShellLayout, showsPage: Bool, _ ai: AISettings) -> some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: Corner.gap) {
                ForEach(["chevron.left", "chevron.right", "arrow.clockwise"], id: \.self) { symbol($0) }
            }
            .frame(width: layout.navigation.width, height: layout.navigation.height)
            .offset(x: layout.navigation.minX, y: layout.navigation.minY)
            HStack(spacing: 8) {
                Rounded(5).fill(Theme.group(.orange)).frame(width: 16, height: 16)
                Rounded(4).fill(Theme.ink.opacity(0.7)).frame(width: 84, height: 8)
                line(140)
            }
            .padding(.leading, 10)
            .frame(width: layout.addressBar.width, height: layout.addressBar.height, alignment: .leading).clipped()
            .offset(x: layout.addressBar.minX, y: layout.addressBar.minY)
            .opacity(showsPage ? 1 : 0)
            if ai.isOn(.chat), !layout.hasPanel {
                symbol("bubble.left").place(layout.assistantButton).transition(.scale(scale: 0.4).combined(with: .opacity))
            }
        }
    }

    private func tabs(_ layout: ShellLayout) -> some View {
        let isVertical = layout.tabs == .vertical
        let area = layout.tabArea(contentWidth: .infinity)
        let tiles = model.tiles, pins = tiles.count, gap = Corner.gap
        let pinWidth: CGFloat = isVertical ? (area.width - gap * 3) / 4 : 36, pinHeight: CGFloat = isVertical ? 38 : 28
        let pinRoom =
            isVertical ? 0 : HorizontalTabArrangement.inset + (pins == 0 ? 0 : CGFloat(pins) * (pinWidth + gap) + 4)
        let height: CGFloat = isVertical ? 34 : 28, space: CGFloat = isVertical ? 2 : 4
        let tabWidth =
            isVertical
            ? area.width
            : max(0, min(HorizontalTabArrangement.widest, (area.width - pinRoom - height) / 4 - space))
        // On top they stand in the middle of the row, and the open one reaches down to the toolbar.
        let above = isVertical ? 0 : (ShellLayout.tabRow - height) / 2
        // Four in a row at the side, all of them in one on top.
        let lines = CGFloat((pins + 3) / 4)
        let below: CGFloat = pins > 0 && isVertical ? lines * (pinHeight + gap) + 4 : 0
        return ZStack(alignment: .topLeading) {
            ForEach(0..<KnownSite.all.count, id: \.self) { index in
                let line = isVertical ? index / 4 : 0, column = isVertical ? index % 4 : index
                // They come from the side of the choices, one after the other.
                SiteTile(name: tiles.indices.contains(index) ? tiles[index] : "", size: 20)
                    .frame(width: pinWidth, height: pinHeight)
                    .background(Rounded(Theme.tabRadius).fill(isVertical ? Theme.field : .clear))
                    .offset(
                        x: (isVertical ? 0 : HorizontalTabArrangement.inset) + CGFloat(column) * (pinWidth + gap),
                        y: above + CGFloat(line) * (pinHeight + gap)
                    )
                    .offset(x: index >= pins ? -260 : 0, y: index >= pins ? 120 : 0)
                    .opacity(index >= pins ? 0 : 1)
                    .animation(
                        model.shell.motion.move(.setupStep)?.delay(model.step == .pins ? 0 : Double(index) * 0.05), value: pins)
            }
            ForEach(0..<4, id: \.self) { index in
                HStack(spacing: 9) {
                    Rounded(5).fill(Theme.group([.orange, .green, .purple, .teal][index])).frame(width: 18, height: 18)
                    Rounded(4).fill(index == 0 ? Theme.ink.opacity(0.7) : Theme.quiet.opacity(0.4))
                        .frame(width: [84, 104, 70, 92][index], height: 8)
                }
                .padding(.leading, 9).frame(width: tabWidth, height: height, alignment: .leading).clipped()
                .overlay(alignment: .trailing) {
                    if !isVertical, index == 0 {
                        Sign("xmark").font(.system(size: 9, weight: .medium)).foregroundStyle(Theme.quiet).padding(.trailing, 14)
                    }
                }
                .background {
                    if isVertical {
                        Rounded(Theme.tabRadius).fill(index == 0 ? Theme.highlight : .clear)
                            .shadow(color: Theme.shadow.opacity(index == 0 ? 0.08 : 0), radius: 3, y: 1)
                    } else if index == 0 {
                        JoinedShape(radius: Theme.tabRadius, flare: HorizontalTabArrangement.flare, drop: above)
                            .fill(Theme.pageLayer)
                    }
                }
                .offset(
                    x: isVertical ? 0 : pinRoom + CGFloat(index) * (tabWidth + space),
                    y: isVertical ? below + CGFloat(index) * (height + space) : above)
            }
            if isVertical {
                HStack {
                    Sign("plus").font(.system(size: 14)).frame(width: 18)
                    Text(say("New Tab")).words(13)
                    Spacer()
                    if model.shell.ai.isOn(.tidy) { Sign("rectangle.3.group").font(.system(size: 14)).transition(.opacity) }
                }
                .foregroundStyle(Theme.quiet)
                .padding(.horizontal, 9).frame(width: area.width, height: height)
                .offset(y: below + 4 * (height + space))
            } else {
                Sign("plus").font(.system(size: 14)).foregroundStyle(Theme.quiet).frame(width: height, height: height)
                    .offset(x: pinRoom + 4 * (tabWidth + space), y: above)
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
            VStack(alignment: .leading, spacing: 0) {
                Text(ai.isOn(.chat) ? say("Search, open a site or ask") : say("Search or open a site")).words(15)
                    .foregroundStyle(Theme.quiet)
                Spacer(minLength: 0)
                HStack {
                    if ai.isOn(.chat) { symbol("plus").frame(width: 14).transition(.opacity) }
                    Spacer()
                    sendButton
                }
            }
            .padding(.leading, 16).padding(.top, 16).padding([.trailing, .bottom], Theme.sendButton.gap)
            .frame(width: input.width, height: input.height)
            .background(inputGround).offset(x: input.minX, y: input.minY)
            HStack(spacing: StartFeatureLabel.gap) {
                ForEach(StartFeature.allCases.filter { $0.command.feature.map(ai.isOn) ?? true }) { feature in
                    StartFeatureLabel(feature: feature).fixedSize().transition(.opacity)
                }
            }
            .frame(width: input.width).offset(x: input.minX, y: input.maxY + 28)
        }
    }

    private func page(_ layout: ShellLayout, _ ai: AISettings) -> some View {
        let page = layout.page
        let width = max(0, min(page.width - 96, 520)), picture = width * 0.4
        return ZStack(alignment: .topLeading) {
            Rounded(5).fill(Theme.ink.opacity(0.75)).frame(width: min(260, width * 0.6), height: 20)
            Rounded(Theme.cardRadius)
                .fill(
                    LinearGradient(
                        colors: [Theme.group(.orange), Theme.group(.purple)].map { $0.opacity(0.55).color(palette) },
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .frame(width: width, height: picture).offset(y: 44)
            ZStack(alignment: .topLeading) {
                ForEach(0..<7, id: \.self) { index in
                    line(width * [1, 0.94, 0.98, 0.6, 1, 0.92, 0.45][index]).offset(y: CGFloat(index) * 28)
                }
                if ai.isOn(.writing) {
                    ZStack(alignment: .topLeading) {
                        Rounded(5).fill(Theme.accent.opacity(0.2)).frame(width: width * 0.7, height: 22)
                        chip(say("Explain")).offset(x: 10, y: 28)
                    }
                    .offset(y: 49).transition(.opacity)
                }
                if ai.isOn(.browsing) {
                    Sign("cursorarrow").font(.system(size: 34, weight: .semibold)).foregroundStyle(Theme.accent)
                        .offset(x: width * 0.74, y: 124).transition(.opacity)
                }
            }
            .offset(y: 44 + picture + 30)
        }
        .offset(x: page.minX + max(48, (page.width - width) / 2), y: page.minY + 36)
    }

    private func panel(_ layout: ShellLayout, _ ai: AISettings) -> some View {
        let frame = layout.assistantPanel, input = layout.input()
        return ZStack(alignment: .topLeading) {
            sheet(Theme.pageLayer).place(frame)
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Rounded(4).fill(Theme.ink.opacity(0.7)).frame(width: 92, height: 8)
                    Spacer()
                    symbol("xmark")
                }
                .padding(.bottom, 12)
                Rounded(16).fill(Theme.bubble).frame(width: 190, height: 38).frame(maxWidth: .infinity, alignment: .trailing)
                ForEach([1, 0.92, 0.97, 0.5], id: \.self) { line((frame.width - 40) * $0) }
            }
            .padding(20).frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .offset(x: frame.minX, y: frame.minY)
            VStack(alignment: .leading, spacing: 0) {
                Text(say("Ask about this page")).words(14).foregroundStyle(Theme.quiet)
                Spacer(minLength: 0)
                sendButton.frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.leading, 14).padding(.top, 14).padding([.trailing, .bottom], Theme.sendButton.gap)
            .frame(width: input.width, height: input.height).background(inputGround)
            .offset(x: input.minX, y: input.minY)
            if ai.isOn(.suggestions) {
                HStack(spacing: 6) {
                    ForEach([96.0, 72], id: \.self) { width in
                        HStack(spacing: 7) {
                            Circle().fill(Theme.accent).frame(width: 6, height: 6)
                            line(width - 30)
                        }
                        .frame(width: width, height: 28).background(Rounded(Theme.buttonRadius).fill(Theme.field))
                    }
                }
                .offset(x: input.minX, y: input.minY - 36).transition(.opacity)
            }
        }
    }

    // MARK: Small things

    private var inputGround: some View {
        Rounded(Theme.inputRadius).fill(Theme.input).strokeBorder(Theme.hairline)
            .shadow(color: Theme.shadow.opacity(0.08), radius: 10, y: 3)
    }

    private var sendButton: some View {
        Sign("arrow.up").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.onAccent)
            .frame(width: Theme.sendButton.size, height: Theme.sendButton.size)
            .background(Rounded.circle(Theme.sendButton.size).fill(Theme.accent))
    }

    private func symbol(_ name: String) -> some View {
        Sign(name).font(.system(size: 14)).foregroundStyle(Theme.symbol)
            .frame(width: ShellLayout.button, height: ShellLayout.button)
    }

    private func chip(_ text: String) -> some View {
        Text(text).words(14, .medium).foregroundStyle(Theme.ink)
            .padding(.horizontal, 12).frame(height: 30)
            .background(
                Rounded(Theme.buttonRadius).fill(Theme.input).shadow(color: Theme.shadow.opacity(0.18), radius: 8, y: 3))
    }

    private func line(_ width: CGFloat) -> some View {
        Rounded(4).fill(Theme.quiet.opacity(0.26)).frame(width: max(0, width), height: 9)
    }
}

extension View {
    fileprivate func place(_ frame: CGRect) -> some View {
        self.frame(width: max(0, frame.width), height: max(0, frame.height)).offset(x: frame.minX, y: frame.minY)
    }
}
