import Foundation

/// Says where the process died. macOS writes no crash report for a test process, and the log ended with "Fatal error" and
/// nothing about the place. Read the names with `xcrun swift-demangle < .build/test/app-1.log`.
enum CrashStack {
    static let isPrinted: Bool = {
        for kind in [SIGTRAP, SIGILL, SIGABRT, SIGSEGV, SIGBUS] {
            signal(kind) { kind in
                var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 60)
                let count = backtrace(&frames, 60)
                backtrace_symbols_fd(&frames, count, STDERR_FILENO)
                signal(kind, SIG_DFL)
                raise(kind)
            }
        }
        return true
    }()
}
