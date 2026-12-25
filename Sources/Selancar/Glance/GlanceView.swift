import AppKit
import SelancarAI
import SelancarCore
import SwiftUI

/// Lies over the whole window and shows the card beside its tile. Only the card takes clicks.
struct GlanceArea: View {
    let shell: ShellModel
    @Environment(MotionSettings.self) private var motion

    var body: some View {
        let glance = shell.glance, shape = Rounded(Theme.sheetRadius)
        NearPlace(anchor: glance.anchor, isBeside: glance.isBeside) {
            if let card = glance.card {
                GlanceCard(shell: shell, card: card)
                    .id(card)
                    .frame(width: 288)
                    .clipShape(shape.shape(in: shell.space.look.style))
                    .background(FloatingPanel(shape: shape))
                    .contentShape(Rectangle())
                    .onHover { glance.pointer(isInside: $0) }
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .global)
                    } action: {
                        glance.drawn = $0
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(say("At a glance"))
            }
        }
        // Only its strength is animated, never its place or size. From one tile to the next it is there at once.
        .animation(glance.isShown && glance.isNext ? nil : motion.fade) { $0.opacity(glance.isShown ? 1 : 0) }
        .allowsHitTesting(glance.isShown)
        .accessibilityHidden(!glance.isShown)
    }
}

private struct GlanceCard: View {
    let shell: ShellModel
    let card: Glance.Card
    /// It fades away as it was, also when its events are gone meanwhile.
    @State private var last: Glances.State?

    private var glances: Glances { shell.space.glances }

    var body: some View {
        switch card.kind {
        case .player:
            if let item = shell.media.items[card.tab] {
                MediaRow(shell: shell, item: item, isOpen: true, hangs: true, isAlone: true)
            }
        case .calendar:
            Group { if let state = glances.state ?? last { calendar(state) } }
                .padding(Glance.edge)
                .onChange(of: glances.state, initial: true) { if let state = glances.state { last = state } }
        case .gitHub:
            GitHubGlanceView(shell: shell, tab: card.tab, glances: glances).padding(Glance.edge)
        }
    }

    @ViewBuilder private func calendar(_ state: Glances.State) -> some View {
        switch state {
        case .offer:
            GlanceWords(
                title: say("See your next events here"),
                text: say("macOS asks for your calendar. Events stay on this Mac, and AI does not see them.")
            ) {
                Button(say("Not Now")) { answer { glances.offer(false) } }.buttonStyle(.quiet)
                Button(say("Show Events")) {
                    shell.glance.didAnswer()
                    Task { await glances.ask() }
                }.buttonStyle(.main)
            }
        case .refused:
            GlanceWords(
                title: say("macOS does not let Selancar see your calendar"),
                text: say("You can allow it in System Settings. Selancar does not ask again.")
            ) {
                Button(say("Open System Settings")) { answer { SystemPlace.calendars.open() } }.buttonStyle(.quiet)
            }
        case .empty:
            GlanceWords(
                title: say("No calendar on this Mac yet"),
                text: say("Add your account in System Settings and turn on Calendars there. macOS then keeps it up to date.")
            ) {
                Button(say("Open System Settings")) { answer { SystemPlace.accounts.open() } }.buttonStyle(.quiet)
            }
        case .choose(let calendars):
            CalendarChoosing(calendars: calendars) {
                shell.glance.didAnswer()
                glances.choose($0)
            }
        case .day(let day): DayView(shell: shell, tab: card.tab, day: day)
        }
    }

    private func answer(_ body: () -> Void) {
        body()
        shell.glance.close()
    }
}

extension Glance { static let edge: CGFloat = 16 }

/// Pages of System Settings.
enum SystemPlace: String {
    case calendars = "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
    case accounts = "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension"

    func open() { if let url = URL(string: rawValue) { NSWorkspace.shared.open(url) } }
}

private struct GlanceWords<Buttons: View>: View {
    let title: String
    let text: String
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).words(13, .semibold).foregroundStyle(Theme.ink)
            Text(text).words(12).foregroundStyle(Theme.quiet)
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                buttons
            }
            .padding(.top, 4)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - The calendar

/// Which calendars count in this profile. All are offered the first time, and nothing of them is shown before.
private struct CalendarChoosing: View {
    let calendars: [CalendarName]
    let choose: (Set<String>) -> Void
    @State private var leftOut: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(say("Which calendars belong here?")).words(13, .semibold).foregroundStyle(Theme.ink)
            Text(say("Only for this profile.")).words(12).foregroundStyle(Theme.quiet)
            FadingScroll {
                CalendarTicks(calendars: calendars, chosen: Set(calendars.map(\.id)).subtracting(leftOut)) { id, isOn in
                    if isOn { leftOut.remove(id) } else { leftOut.insert(id) }
                }
            }
            .frame(height: min(220, CGFloat(calendars.count) * CalendarTicks.row))
            HStack {
                Spacer(minLength: 0)
                Button(say("Show These")) { choose(Set(calendars.map(\.id)).subtracting(leftOut)) }.buttonStyle(.main)
            }
        }
    }
}

struct CalendarTicks: View {
    let calendars: [CalendarName]
    let chosen: Set<String>
    let set: (String, Bool) -> Void
    static let row: CGFloat = 28

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(calendars) { calendar in
                // Somebody else can name a shared calendar.
                let name = AddressTitle.shown(calendar.title, beside: "") ?? say("Untitled")
                let account = AddressTitle.shown(calendar.account, beside: name)
                Toggle(
                    isOn: Binding {
                        chosen.contains(calendar.id)
                    } set: {
                        set(calendar.id, $0)
                    }
                ) {
                    HStack(spacing: 8) {
                        Text(name).words(12).foregroundStyle(Theme.ink)
                        if let account { Text(account).words(11).foregroundStyle(Theme.quiet) }
                    }
                    .lineLimit(1)
                }
                .toggleStyle(.tick)
                .frame(height: Self.row)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DayView: View {
    let shell: ShellModel
    let tab: TabID
    let day: DayGlance

    var body: some View {
        let hidesNames = shell.glance.hidesNames
        VStack(alignment: .leading, spacing: 12) {
            if let next = day.next {
                VStack(alignment: .leading, spacing: 4) {
                    TimelineView(.everyMinute) { time in
                        Text(EventWords.when(next, at: time.date)).words(12).monospacedDigit().foregroundStyle(Theme.quiet)
                    }
                    Text(EventWords.name(next, isHidden: hidesNames)).words(15, .semibold).foregroundStyle(Theme.ink).lineLimit(1)
                    if let link = next.link {
                        // The service is named by Selancar, and nothing of the invitation stands on the button.
                        Button(say("Join on \(link.service)")) {
                            shell.glance.close()
                            _ = shell.store.open(link.url, from: .pointer)
                        }
                        .buttonStyle(.main)
                        .padding(.top, 4)
                    }
                }
                .accessibilityElement(children: .contain)
            } else {
                Text(say("Nothing more today")).words(13).foregroundStyle(Theme.quiet)
            }
            if !day.rest.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(day.rest) { event in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(EventWords.start(event)).monospacedDigit().foregroundStyle(Theme.quiet).fixedSize()
                            Text(EventWords.name(event, isHidden: hidesNames)).foregroundStyle(Theme.ink).lineLimit(1)
                        }
                        .words(12)
                        .accessibilityElement(children: .combine)
                    }
                    if day.more > 0 {
                        Text(say(day.more, "1 more today", "\(day.more) more today")).words(11).foregroundStyle(Theme.quiet)
                    }
                }
            }
            HStack {
                Spacer(minLength: 0)
                Button(say("Open Calendar")) {
                    shell.glance.close()
                    shell.store.select(tab, from: .pointer)
                }
                .buttonStyle(.quiet)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// What is said about an event. Its name is a line of plain text, never more.
enum EventWords {
    static func name(_ event: CalendarEvent, isHidden: Bool) -> String { isHidden ? say("Event") : event.name ?? say("Untitled") }

    static func start(_ event: CalendarEvent) -> String { event.isAllDay ? say("All day") : time(event.start) }

    static func when(_ event: CalendarEvent, at now: Date) -> String {
        guard !event.isAllDay else { return say("All day") }
        let span = event.end > event.start ? "\(time(event.start)) – \(time(event.end))" : time(event.start)
        let left = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        return left <= 0 ? say("\(span), now") : left < 60 ? say("\(span), in \(left) min") : span
    }

    private static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}

// MARK: - GitHub

private struct GitHubGlanceView: View {
    let shell: ShellModel
    let tab: TabID
    let glances: Glances

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch glances.gitHub {
            case .known(let all):
                Text(
                    all.reviews + all.mentions == 0
                        ? say("Nothing waits for you")
                        : [
                            all.reviews > 0 ? say(Int(all.reviews), "1 review", "\(all.reviews) reviews") : nil,
                            all.mentions > 0 ? say(Int(all.mentions), "1 mention", "\(all.mentions) mentions") : nil,
                        ].compactMap(\.self).joined(separator: ", ")
                )
                .words(13, .semibold).foregroundStyle(Theme.ink)
                ForEach(all.items, id: \.url, content: row)
            case .failed(let why): Text(why).words(12).foregroundStyle(Theme.quiet)
            case nil: Text(say("GitHub did not answer.")).words(12).foregroundStyle(Theme.quiet)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ item: GitHubItem) -> some View {
        let isHidden = shell.glance.hidesNames
        return Button {
            guard let url = URL(string: item.url) else { return }
            shell.glance.close()
            _ = shell.store.open(url, from: .pointer)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(isHidden ? "#\(String(item.number))" : AddressTitle.shown(item.title, beside: "") ?? say("Untitled"))
                    .words(12).foregroundStyle(Theme.ink).lineLimit(1)
                HStack(spacing: 6) {
                    // What it is comes from Selancar, the rest from its address.
                    Text(item.isDraft ? say("Draft") : item.isReview ? say("Review") : say("Mention"))
                    if !isHidden { Text("\(item.repository) #\(String(item.number))").truncationMode(.middle) }
                }
                .words(11).foregroundStyle(Theme.quiet).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Settings

struct GlanceSettings: View {
    let glances: Glances

    var body: some View {
        Section {
            SwitchRow(
                title: say("Show my next events"), detail: say("Beside a pinned calendar, under the pointer"),
                isOn: glances.choice.isOffered
            ) { glances.offer($0) }
            if glances.choice.isOffered {
                switch glances.access {
                case .notAsked:
                    LabeledContent {
                        Button(say("Show Events")) { Task { await glances.ask() } }.buttonStyle(.quiet)
                    } label: {
                        Text(say("macOS asks for your calendar. Events stay on this Mac, and AI does not see them."))
                            .words(12).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                case .refused:
                    LabeledContent {
                        Button(say("Open System Settings")) { SystemPlace.calendars.open() }.buttonStyle(.quiet)
                    } label: {
                        Text(say("macOS does not let Selancar see your calendar")).words(12).foregroundStyle(Theme.quiet)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                case .allowed:
                    if glances.calendars.isEmpty {
                        LabeledContent {
                            Button(say("Open System Settings")) { SystemPlace.accounts.open() }.buttonStyle(.quiet)
                        } label: {
                            Text(say("No calendar on this Mac yet")).words(12).foregroundStyle(Theme.quiet)
                        }
                    } else {
                        CalendarTicks(calendars: glances.calendars, chosen: glances.choice.calendars ?? []) { id, isOn in
                            var chosen = glances.choice.calendars ?? []
                            if isOn { chosen.insert(id) } else { chosen.remove(id) }
                            glances.choose(chosen)
                        }
                    }
                }
            }
        } header: {
            Text(say("At a Glance"))
        }
        .settings(.glance)
        .task { await glances.follow() }
    }
}
