import Foundation
import SelancarCore

/// The two local servers of Tools/demo: a pretend AI and the pages it works on. They end with the test run.
final class PretendAI {
    /// One answer of the AI. Pretend tools find an element by its words.
    enum Step {
        case say(String)
        case call(String, [String: Any])
        case endless, silent
        case breaks(String)
        case status(Int)

        var json: [String: Any] {
            switch self {
            case .say(let text): ["text": text]
            case .call(let name, let args): ["call": name, "args": args]
            case .endless: ["endless": true, "slow": 0.01]
            case .silent: ["silent": true]
            case .breaks(let text): ["breaks": text]
            case .status(let code): ["status": code]
            }
        }
    }

    static let shared = PretendAI()
    let api: String
    let pages: URL

    /// One of its own is for a test that leaves questions behind. They would use up what the next test prepared.
    init() {
        let folder = sourceFile().deletingLastPathComponent().appending(path: "../../Tools/demo").standardized
        api = Self.start(folder.appending(path: "pretend_ai.py"))
        pages = URL(string: Self.start(folder.appending(path: "server.py")))!
    }

    /// - Returns: The address it prints.
    private static func start(_ script: URL) -> String {
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/env")
        // It ends by itself when this process is gone, however that ends.
        process.arguments = ["python3", script.path, "0", "--with-parent"]
        process.standardOutput = output
        try! process.run()
        var line = Data()
        while !line.contains(10) { line += output.fileHandleForReading.availableData }
        return String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func post(_ path: String, _ body: Any) async throws {
        var request = URLRequest(url: URL(string: path, relativeTo: URL(string: api))!)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        _ = try await URLSession.shared.data(for: request)
    }

    func will(_ steps: Step...) async throws { try await will(steps) }
    func will(_ steps: [Step]) async throws {
        try await post("/reset", [])
        try await post("/say", steps.map(\.json))
    }

    /// Everything the AI was sent since `will`, as text.
    func seen() async throws -> String {
        let (data, _) = try await URLSession.shared.data(from: URL(string: "/seen", relativeTo: URL(string: api))!)
        return String(decoding: data, as: UTF8.self)
    }
}
