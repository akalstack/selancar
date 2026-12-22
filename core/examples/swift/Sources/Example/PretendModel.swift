import Foundation
import Network

/// A tiny AI service on this Mac that gives three prepared answers, so the example needs no real AI.
final class PretendModel: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "pretend-model")
    private var answers = [
        #"{"tool_calls":[{"index":0,"id":"a","function":{"name":"read_page","arguments":"{}"}}]}"#,
        #"{"tool_calls":[{"index":0,"id":"b","function":{"name":"click","arguments":"{\"element\":1}"}}]}"#,
        #"{"content":"The red shoes cost 45. You did not want to buy them, so I left it."}"#,
    ]

    init() throws {
        let options = NWParameters.tcp
        options.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: options)
    }

    /// Starts and returns its address.
    func start() async -> String {
        await withCheckedContinuation { ready in
            listener.stateUpdateHandler = { [listener] state in
                if case .ready = state, let port = listener.port {
                    listener.stateUpdateHandler = nil
                    ready.resume(returning: "http://127.0.0.1:\(port.rawValue)/v1")
                }
            }
            listener.newConnectionHandler = { [self] connection in
                connection.start(queue: queue)
                read(connection, Data())
            }
            listener.start(queue: queue)
        }
    }

    private func read(_ connection: NWConnection, _ before: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [self] data, _, ended, _ in
            let all = before + (data ?? Data())
            guard isWhole(all) else { return ended ? connection.cancel() : read(connection, all) }
            let delta = answers.isEmpty ? #"{"content":"Done."}"# : answers.removeFirst()
            let body = """
                data: {"choices":[{"delta":\(delta)}]}

                data: {"choices":[{"delta":{},"finish_reason":"stop"}]}

                data: [DONE]


                """
            let head = "HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\nconnection: close\r\n\r\n"
            connection.send(content: Data((head + body).utf8), completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    private func isWhole(_ data: Data) -> Bool {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return false }
        let head = String(decoding: data[..<end.lowerBound], as: UTF8.self).lowercased()
        let length = head.components(separatedBy: "content-length: ").dropFirst().first?.prefix { $0.isNumber }
        return data.count - end.upperBound >= Int(length ?? "0") ?? 0
    }
}
