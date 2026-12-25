import SelancarCore
import SwiftUI

extension ShellModel {
    /// The profiles that can be shown here. A private window knows none.
    private var choices: [Profile] {
        guard !space.isPrivate, let all = windows?.profiles.all, all.count > 1 else { return [] }
        return all
    }

    /// The sidebar has a row with a letter for each profile.
    var hasProfileRow: Bool { look.tabs == .vertical && !choices.isEmpty }

    /// Before the first tab on top: one letter with a list of the others, or the sign of a private window with its word.
    var tabBadgeWidth: CGFloat {
        guard look.tabs == .horizontal, !isLinkWindow, space.isPrivate || !choices.isEmpty else { return 0 }
        let places = CGFloat(space.isPrivate ? SpaceBadge.privatePlaces : 1)
        return ShellLayout.button * places + Corner.gap * (places - 1)
    }

    /// The letters at the left of the toolbar, where no sidebar shows them. With more than three only the one in view.
    var toolbarProfiles: [Profile] {
        // Asked first: with one profile, nothing has to be built when the sidebar comes or goes.
        guard !choices.isEmpty, look.tabs == .vertical, !isSidebarOpen else { return [] }
        return choices.count > 3 ? [space.profile] : choices
    }
}

/// The letter of a profile. The one in view has its color filled in, the others are quiet. Only colors change.
struct ProfileFace: View {
    static let size: CGFloat = 24
    let profile: Profile
    let isHere: Bool
    let isHovering: Bool
    let waits: Bool

    var body: some View {
        let color = Theme.group(profile.color), shape = Rounded(7)
        Text(profile.letter).words(13, .semibold)
            .foregroundStyle(isHere ? Theme.onAccent : isHovering ? color : Theme.quiet)
            .frame(width: Self.size, height: Self.size)
            .background(shape.fill(isHere ? color : isHovering ? color.opacity(0.18) : Theme.field))
            .overlay(alignment: .topTrailing) {
                Circle().fill(Theme.accent).strokeBorder(Theme.panel, lineWidth: 1.5).frame(width: 10, height: 10)
                    .offset(x: 4, y: -4).opacity(waits && !isHere ? 1 : 0)
            }
    }
}

/// One click, and the profile is there.
struct ProfileButton: View {
    let shell: ShellModel
    let profile: Profile
    let number: Int
    let count: Int
    @State private var isHovering = false

    var body: some View {
        let isHere = profile.id == shell.space.profile.id, waits = shell.windows?.needsAnswer(profile.id) == true
        Button {
            if !isHere { shell.showProfile(profile.id) }
        } label: {
            ProfileFace(profile: profile, isHere: isHere, isHovering: isHovering, waits: waits)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.94))
        .onHover { isHovering = $0 }
        .hoverLabel(
            profile.displayName, keys: number <= 9 ? shell.keys(BrowserCommand.profiles[number - 1]) : nil,
            detail: waits && !isHere ? say("A task there needs you") : nil
        )
        .contextMenu {
            Button(say("Open in New Window")) { shell.windows?.openApart(profile.id) }.disabled(isHere)
            Button(say("Edit…")) { shell.openSettings(.profiles) }
            Divider()
            Button(say("New Profile…")) { shell.openSettings(.profiles) }
        }
        .accessibilityLabel(say("\(profile.displayName), profile, \(number) of \(count)"))
        .accessibilityValue(waits && !isHere ? say("A task there needs you") : "")
        .accessibilityAddTraits(isHere ? .isSelected : [])
    }
}

extension ShellModel {
    func showProfile(_ id: Profile.ID) {
        labels.hide()
        guard let windows, let window = windows.windows.first(where: { $0.shell === self })?.window else { return }
        windows.show(id, in: window, from: .pointer)
    }
}

/// At the bottom of the sidebar, in the middle. A letter can be dragged to another place.
struct ProfileRowView: View {
    static let space = "profiles"
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion
    @State private var held: Profile.ID?
    @State private var pointer: CGFloat = 0
    /// For the arrow keys.
    @State private var cursor: Profile.ID?
    @FocusState private var hasKeys: Bool

    var body: some View {
        let _ = WorkCount.built("ProfileRowView")
        if shell.hasProfileRow, let all = shell.windows?.profiles.all {
            GeometryReader { area in
                let row = ProfileRow(all.map(\.id), current: shell.space.profile.id, width: area.size.width)
                let places = row.shown.count + (row.rest.isEmpty ? 0 : 1)
                let left = ((area.size.width - CGFloat(places) * row.slot) / 2).rounded()
                HStack(spacing: 0) {
                    ForEach(row.shown, id: \.value) { id in
                        if let index = all.firstIndex(where: { $0.id == id }), let place = row.shown.firstIndex(of: id) {
                            ProfileButton(shell: shell, profile: all[index], number: index + 1, count: all.count)
                                .frame(width: row.slot, height: area.size.height)
                                .overlay { if hasKeys, KeyboardRing.shared.isShown, cursor == id { ring } }
                                .offset(x: held == id ? pointer - left - (CGFloat(place) + 0.5) * row.slot : 0)
                                .zIndex(held == id ? 1 : 0)
                                // The hand holds it, and only the others make room.
                                .transaction { if held == id { $0.animation = nil } }
                                .simultaneousGesture(drag(id, in: row, left))
                        }
                    }
                    if !row.rest.isEmpty { more(row.rest, all).frame(width: row.slot, height: area.size.height) }
                }
                .frame(width: area.size.width, height: area.size.height)
                .coordinateSpace(.named(Self.space))
                .focusable(interactions: .activate).focusEffectDisabled().focused($hasKeys)
                .onChange(of: hasKeys) { cursor = shell.space.profile.id }
                .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
                    let index = row.shown.firstIndex { $0 == cursor } ?? 0
                    cursor = row.shown[min(max(index + (press.key == .leftArrow ? -1 : 1), 0), row.shown.count - 1)]
                    return .handled
                }
                .onKeyPress(keys: [.space, .return]) { _ in
                    if let cursor, cursor != shell.space.profile.id { shell.showProfile(cursor) }
                    return .handled
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(say("Profiles"))
        }
    }

    private var ring: some View {
        Rounded(10).strokeBorder(Theme.accent, lineWidth: 2)
            .frame(width: ProfileFace.size + 6, height: ProfileFace.size + 6)
    }

    private func more(_ rest: [Profile.ID], _ all: [Profile]) -> some View {
        Menu {
            ForEach(all.filter { rest.contains($0.id) }) { profile in
                Button(
                    shell.windows?.needsAnswer(profile.id) == true
                        ? say("\(profile.displayName), a task needs you") : profile.displayName
                ) {
                    shell.showProfile(profile.id)
                }
            }
        } label: {
            Sign("ellipsis").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.symbol)
                .overlay(alignment: .topTrailing) {
                    Circle().fill(Theme.accent).frame(width: 7, height: 7).offset(x: 6, y: -6)
                        .opacity(rest.contains { shell.windows?.needsAnswer($0) == true } ? 1 : 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .hoverLabel(say("More profiles"))
        .accessibilityLabel(say("More profiles"))
    }

    private func drag(_ id: Profile.ID, in row: ProfileRow, _ left: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named(Self.space))
            .onChanged { value in
                shell.labels.hide()
                held = id
                pointer = min(max(value.location.x, left + row.slot / 2), left + (CGFloat(row.shown.count) - 0.5) * row.slot)
                let place = min(max(Int((pointer - left) / row.slot), 0), row.shown.count - 1)
                guard row.shown[place] != id else { return }
                withAnimation(motion.move(.neighbors)) { shell.windows?.moveProfile(id, to: row.shown[place]) }
            }
            .onEnded { _ in withAnimation(motion.move(.drop)) { held = nil } }
    }
}

/// The same letters at the left of the toolbar, without a sidebar.
struct ToolbarProfiles: View {
    let shell: ShellModel

    var body: some View {
        let profiles = shell.toolbarProfiles
        if profiles.count > 1 {
            ForEach(Array(profiles.enumerated()), id: \.element.id.value) { index, profile in
                ProfileButton(shell: shell, profile: profile, number: index + 1, count: profiles.count)
                    .frame(width: ShellLayout.button + Corner.gap, height: ShellLayout.button + Corner.gap)
            }
            // A sidebar that slid out over the toolbar has them too.
            .opacity(shell.isPeeking ? 0 : 1).allowsHitTesting(!shell.isPeeking).accessibilityHidden(shell.isPeeking)
        } else if shell.space.isPrivate || !profiles.isEmpty {
            SpaceBadge(shell: shell)
        }
    }
}
