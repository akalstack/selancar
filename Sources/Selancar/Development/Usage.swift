import AppKit

/// What this process has used so far, as Activity Monitor counts it.
struct Usage {
    private let work: Double
    private let wakeups: UInt64
    private let bytes: UInt64

    static func now() -> Usage {
        var info = rusage_info_v4()
        _ = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        let ticks = Double(info.ri_user_time + info.ri_system_time)
        return Usage(
            work: ticks * Double(base.numer) / Double(base.denom) / 1e9,
            wakeups: info.ri_pkg_idle_wkups + info.ri_interrupt_wkups, bytes: info.ri_phys_footprint)
    }

    var memory: String { String(format: "%.1f MB", Double(bytes) / 1e6) }

    func since(_ start: Usage, seconds: Double) -> String {
        String(
            format: "CPU %.3f %%, %.2f wakeups a second, ", (work - start.work) / seconds * 100,
            Double(wakeups - start.wakeups) / seconds) + memory
    }

    /// Prints how long it took from the start of the process until the first window was drawn and could be typed in:
    /// `Selancar --scratch --time-start`
    static func timeStart(_ window: NSWindow) {
        guard LaunchOptions.has("--time-start") else { return }
        let opened = age
        CATransaction.flush()
        let drawn = age, work = WorkCount.take()
        // What the first frame left for later comes before this.
        DispatchQueue.main.async {
            DispatchQueue.main.async {
                print(
                    String(format: "launching %.0f, window made %.0f, drawn %.0f, usable %.0f ms", launched, opened, drawn, age))
                print(
                    "  before the first frame:",
                    work.layouts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
                fflush(stdout)
                if !LaunchOptions.has("--steps") { exit(0) }
            }
        }
    }
    private static var launched = 0.0

    /// The first turn of the app itself, after macOS had loaded it.
    static func launching() {
        guard LaunchOptions.has("--time-start") else { return }
        launched = age
        WorkCount.start()
    }

    /// Milliseconds since macOS made the process.
    static var age: Double {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.size, name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&name, 4, &info, &size, nil, 0)
        let start = info.kp_proc.p_starttime
        return (Date.now.timeIntervalSince1970 - Double(start.tv_sec) - Double(start.tv_usec) / 1e6) * 1000
    }
}
