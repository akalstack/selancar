import AppKit
import SelancarAI
import SelancarCore

/// What the pinned sites of one profile have to say at a glance. Events and what waits at GitHub are only in memory: they
/// go into no file, no log, no Replay and to no AI.
@Observable
final class Glances {
    /// What the card of a calendar shows.
    enum State: Equatable {
        case offer
        /// The person said no to macOS. It is said once.
        case refused
        /// The Mac has no calendars yet.
        case empty
        case choose([CalendarName])
        case day(DayGlance)
    }

    enum GitHub: Equatable {
        case known(GitHubGlance)
        case failed(String)
    }

    let isPrivate: Bool
    private(set) var choice = GlanceChoice()
    private(set) var state: State?
    /// The names, for Settings. Nothing of them is kept.
    private(set) var calendars: [CalendarName] = []
    private(set) var access: CalendarAccess
    private(set) var gitHub: GitHub?

    @ObservationIgnored private let source: any CalendarSource
    @ObservationIgnored private let file: URL?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var events: [CalendarEvent] = []
    /// Tiles of a calendar that are there now. Without one nothing is read.
    @ObservationIgnored private var followers = 0
    @ObservationIgnored private var cleared = 0
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var watch: NSObjectProtocol?
    @ObservationIgnored private var gitHubAt = Date.distantPast
    @ObservationIgnored private var reading: Task<Void, Never>?

    /// One for the whole Mac. It asks macOS for nothing before somebody presses the button.
    private static let mac: any CalendarSource = AppFolders.isApart ? NoCalendars() : MacCalendars()

    /// - Parameter now: Tests say what time it is.
    init(file: URL?, isPrivate: Bool, source: (any CalendarSource)? = nil, now: @escaping () -> Date = { .now }) {
        let source = isPrivate ? NoCalendars() : source ?? Self.mac
        (self.file, self.isPrivate, self.source, self.now, access) = (file, isPrivate, source, now, source.access)
        if let file, let data = try? Data(contentsOf: file), let kept = try? JSONDecoder().decode(GlanceChoice.self, from: data) {
            choice = kept
        }
        guard !isPrivate else { return }
        source.changed.listen(self) { [weak self] in self?.look() }
        watch = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
    }

    isolated deinit {
        clock?.cancel()
        if let watch { NotificationCenter.default.removeObserver(watch) }
    }

    /// Minutes until an event, only in the last ten.
    var countdown: Int? { if case .day(let day) = state { day.countdown } else { nil } }

    /// The next event, for who hears the tile.
    var next: CalendarEvent? { if case .day(let day) = state { day.next } else { nil } }

    // MARK: Looking

    /// For as long as a tile of a calendar is there.
    func follow() async {
        followers += 1
        await refresh()
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(86_400)) }
        followers -= 1
        guard followers == 0 else { return }
        clock?.cancel()
        (events, state, calendars) = ([], nil, [])
        cleared += 1
    }

    private func look() {
        guard followers > 0 else { return }
        Task { await refresh() }
    }

    func refresh() async {
        guard !isPrivate else { return }
        if access != source.access { access = source.access }
        guard choice.isOffered else { return show(nil) }
        switch access {
        case .notAsked: show(.offer)
        case .refused: show(choice.saidRefusal ? nil : .refused)
        case .allowed:
            // Whoever allowed it later hears it again, should they take it back.
            if choice.saidRefusal { change { $0.saidRefusal = false } }
            let number = cleared, names = await source.calendars()
            // Turned off, or the last tile gone, while macOS answered.
            guard choice.isOffered, number == cleared else { return }
            calendars = names
            guard !calendars.isEmpty else { return show(.empty) }
            guard let chosen = choice.calendars else { return show(.choose(calendars)) }
            let start = Calendar.autoupdatingCurrent.startOfDay(for: now())
            // A little of tomorrow, for what begins right after midnight.
            let end = (Calendar.autoupdatingCurrent.date(byAdding: .day, value: 1, to: start) ?? start).addingTimeInterval(
                DayGlance.soon)
            let found = chosen.isEmpty ? [] : await source.events(from: start, to: end, in: chosen)
            // Something else may have been chosen meanwhile.
            guard chosen == choice.calendars, choice.isOffered, number == cleared else { return }
            events = found
            tick()
        }
    }

    private func show(_ next: State?) {
        clock?.cancel()
        events = []
        if state != next { state = next }
    }

    /// Works out the moment anew, and waits until something of it is different.
    private func tick() {
        clock?.cancel()
        let time = now(), day = DayGlance(events, at: time)
        if state != .day(day) { state = .day(day) }
        guard let changes = day.changes else { return }
        let isNewDay = !Calendar.autoupdatingCurrent.isDate(changes, inSameDayAs: time)
        clock = Task { [weak self] in
            // The clock goes on while the Mac sleeps.
            try? await Task.sleep(for: .seconds(max(0.1, changes.timeIntervalSince(time))), clock: .continuous)
            guard !Task.isCancelled, let self else { return }
            if isNewDay { await refresh() } else { tick() }
        }
    }

    // MARK: What the person says

    /// The question of macOS comes now, and only here.
    func ask() async {
        await source.ask()
        await refresh()
    }

    func choose(_ calendars: Set<String>) {
        change { $0.calendars = calendars }
        Task { await refresh() }
    }

    /// Not Now, or the switch in Settings.
    func offer(_ isOn: Bool) {
        change { $0.isOffered = isOn }
        Task { await refresh() }
    }

    /// The card that says so was there.
    func didSayRefusal() {
        guard state == .refused else { return }
        change { $0.saidRefusal = true }
        show(nil)
    }

    private func change(_ body: (inout GlanceChoice) -> Void) {
        body(&choice)
        guard let file, !isPrivate, let data = try? JSONEncoder().encode(choice) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    // MARK: GitHub

    /// Asks again after a minute, never while nobody points at the tile.
    func readGitHub(_ ask: @escaping () async throws -> GitHubGlance?) async {
        guard !isPrivate else { return }
        if let reading { return await reading.value }
        if gitHub != nil, now().timeIntervalSince(gitHubAt) < 60 { return }
        let work = Task {
            do { gitHub = try await ask().map(GitHub.known) } catch { gitHub = .failed(AICenter.words(error)) }
            gitHubAt = now()
        }
        reading = work
        await work.value
        reading = nil
    }
}
