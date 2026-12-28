import Foundation

/// A WebSocket to aria2's JSON-RPC interface.
actor Connection {
    private let socket: URLSessionWebSocketTask
    private let secret: String
    private var calls: [Int: CheckedContinuation<Data, any Error>] = [:]
    private var lastCall = 0
    private(set) var isClosed = false

    init(port: UInt16, secret: String) {
        let configuration = URLSessionConfiguration.ephemeral
        // Cookies travel over this connection, so never through a proxy from System Settings.
        configuration.connectionProxyDictionary = [:]
        let session = URLSession(configuration: configuration)
        socket = session.webSocketTask(with: URL(string: "ws://127.0.0.1:\(port)/jsonrpc")!)
        session.finishTasksAndInvalidate()
        self.secret = secret
    }

    func open() {
        socket.resume()
        Task { await receive() }
    }

    func close() {
        isClosed = true
        socket.cancel()
        for call in calls.values { call.resume(throwing: EngineError.stopped) }
        calls = [:]
    }

    func call<Reply: Decodable & Sendable>(
        _ method: String, _ parameters: [Parameter] = []
    ) async throws -> Reply {
        guard !isClosed else { throw EngineError.stopped }
        lastCall += 1
        let id = lastCall
        let request = Request(id: id, method: "aria2." + method, params: [.text("token:" + secret)] + parameters)
        let message = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
        let answer = try await withCheckedThrowingContinuation { continuation in
            calls[id] = continuation
            socket.send(.string(message)) { error in
                if error != nil { Task { await self.close() } }
            }
        }
        return try JSONDecoder().decode(Answer<Reply>.self, from: answer).result
    }

    private func receive() async {
        while let message = try? await socket.receive() {
            guard case .string(let text) = message,
                  case let data = Data(text.utf8),
                  let header = try? JSONDecoder().decode(AnswerHeader.self, from: data),
                  let id = header.id, let call = calls.removeValue(forKey: id)
            else { continue }
            if let error = header.error {
                call.resume(throwing: EngineError.refused(error.message))
            } else {
                call.resume(returning: data)
            }
        }
        close()
    }
}

/// A value in a call to aria2.
enum Parameter: Encodable, Sendable {
    case text(String)
    case list([String])
    case options([String: Parameter])

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .text(let value): try container.encode(value)
        case .list(let values): try container.encode(values)
        case .options(let values): try container.encode(values)
        }
    }
}

private struct Request: Encodable {
    var jsonrpc = "2.0"
    let id: Int
    let method: String
    let params: [Parameter]
}

private struct Answer<Reply: Decodable>: Decodable {
    let result: Reply
}

/// The part of an answer that says whose it is. aria2's notifications have no id.
private struct AnswerHeader: Decodable {
    struct Failure: Decodable { let message: String }
    let id: Int?
    let error: Failure?
}
