import Darwin
import SelancarCore
import SelancarEngine
import SwiftUI

/// What the processes of the pages take. Only looked at while somebody looks at the list.
final class TabMeter {
    struct Reading {
        var memory: Int
        /// Of the processor, in seconds since the process began.
        var seconds: Double
    }
    private var last: [Int32: (reading: Reading, time: ContinuousClock.Instant)] = [:]

    nonisolated static func read(_ process: Int32) -> Reading? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(process, RUSAGE_INFO_V4, $0) }
        }
        guard result == 0 else { return nil }
        // Both times are in ticks of the processor's clock.
        var base = mach_timebase_info()
        mach_timebase_info(&base)
        let ticks = Double(usage.ri_user_time + usage.ri_system_time)
        return Reading(memory: Int(usage.ri_phys_footprint), seconds: ticks * Double(base.numer) / Double(base.denom) / 1e9)
    }

    func measure(_ tabs: [(id: TabID, process: Int32)]) -> [TabUse] {
        let now = ContinuousClock.now, count = Dictionary(grouping: tabs, by: \.process).mapValues(\.count)
        var readings: [Int32: (reading: Reading, time: ContinuousClock.Instant)] = [:]
        for process in count.keys { readings[process] = Self.read(process).map { ($0, now) } }
        defer { last = readings }
        return tabs.compactMap { tab in
            guard let new = readings[tab.process]?.reading else { return nil }
            var work = 0.0
            if let old = last[tab.process] {
                let passed = (now - old.time) / .seconds(1)
                if passed > 0 { work = max(0, new.seconds - old.reading.seconds) / passed }
            }
            return TabUse(tab: tab.id, memory: new.memory, work: work, sharedBy: count[tab.process] ?? 1)
        }
    }
}

/// The tabs of all windows, the greediest first. Part of Tabs in Settings.
struct TabUseSettings: View {
    let shell: ShellModel
    let center: WindowCenter
    @State private var meter = TabMeter()
    @State private var uses: [TabUse] = []
    @State private var order = TabUse.Order.memory
    private static let most = 12

    private struct Place {
        let shell: ShellModel
        let title: String
    }

    var body: some View {
        Section(say("Awake now")) {
            SettingPicker(say("Order"), selection: $order, isSideBySide: true) {
                Text(say("Memory", meaning: "of the Mac")).tag(TabUse.Order.memory)
                Text(say("Power")).tag(TabUse.Order.power)
            }
            ForEach(TabUse.sorted(uses, by: order).prefix(Self.most), id: \.tab) { use in
                if let place = place(of: use.tab) { row(use, place) }
            }
            if uses.isEmpty { Text(say("No page is loaded.")).words(13).foregroundStyle(Theme.quiet) }
        }
        .settings(.tabUse)
        .task {
            while !Task.isCancelled {
                uses = meter.measure(pages())
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func row(_ use: TabUse, _ place: Place) -> some View {
        SettingRow(place.title, Self.words(use)) {
            HStack(spacing: 6) {
                if place.shell.store.mayRest(use.tab) {
                    Button(say("Let Sleep")) {
                        Task {
                            if await place.shell.store.sleep([use.tab]).count == 0 {
                                shell.notify(Notice(text: say("This page plays, records or holds something you typed")))
                            }
                        }
                    }
                    .accessibilityLabel(say("Let \(place.title) sleep"))
                }
                Button(say("Show")) { show(use.tab, in: place.shell) }.accessibilityLabel(say("Show \(place.title)"))
                Button(say("Close")) { place.shell.store.close(use.tab, from: .pointer) }.accessibilityLabel(
                    say("Close \(place.title)"))
            }
        }
    }

    private func show(_ tab: TabID, in other: ShellModel) {
        guard let window = center.windows.first(where: { $0.shell === other })?.window else { return }
        other.store.select(tab, from: .pointer)
        window.makeKeyAndOrderFront(nil)
    }

    static func words(_ use: TabUse) -> String {
        var words = [Int64(use.memory).formatted(.byteCount(style: .memory))]
        switch use.power {
        case .none: words.append(say("no power"))
        case .low: words.append(say("little power"))
        case .middle: words.append(say("some power"))
        case .high: words.append(say("much power"))
        }
        if use.sharedBy > 1 { words.append(say("together with \(use.sharedBy - 1) more of its site")) }
        return words.joined(separator: ", ")
    }

    private func pages() -> [(id: TabID, process: Int32)] {
        center.windows.flatMap { window in
            window.shell.store.models.compactMap { id, model in model.page?.engine.process.map { (id, $0) } }
        }
    }

    /// A private window is named, and what is open in it is not.
    private func place(of tab: TabID) -> Place? {
        guard let window = center.windows.first(where: { $0.shell.store.models[tab] != nil }) else { return nil }
        let isHidden = window.shell.space.isPrivate && window.shell !== shell
        let title = window.shell.store.models[tab]?.page?.title ?? ""
        return Place(
            shell: window.shell, title: isHidden ? say("A page in a private window") : title.isEmpty ? say("A page") : title)
    }
}
