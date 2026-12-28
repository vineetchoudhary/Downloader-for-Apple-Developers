/// What the engine reports about one download.
public struct Transfer: Sendable, Equatable {
    public typealias ID = String

    public enum State: Sendable, Equatable {
        /// Others go first.
        case waiting
        case downloading
        /// Everything has arrived, and is being compared with its checksum.
        case checking
        case finished, removed
        case failed(Failure)

        var isRunning: Bool { self == .waiting || self == .downloading || self == .checking }
    }

    public enum Failure: Sendable, Equatable {
        /// The server answered, but not with the file.
        case refused
        /// The server has too much to do, or doesn't want this many connections from one place.
        case busy
        /// The server can only send the file from the start.
        case cannotContinue
        case noConnection
        case diskFull
        case cannotSave
        /// The file doesn't match its checksum.
        case damaged
        case other(String)
    }

    public let state: State
    public let bytesDone: Int64
    /// Nil until the server has said how big the file is.
    public let bytesTotal: Int64?
    public let bytesPerSecond: Int64
}

extension Transfer: Decodable {
    /// Only what is used, because aria2 otherwise lists every piece of the file.
    static let keys = CodingKeys.allCases.map(\.rawValue)

    enum CodingKeys: String, CodingKey, CaseIterable {
        case status, completedLength, totalLength, downloadSpeed, errorCode, errorMessage
        case verifiedLength, verifyIntegrityPending
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // aria2 sends numbers as text.
        func number(_ key: CodingKeys) throws -> Int64 { Int64(try values.decode(String.self, forKey: key)) ?? 0 }
        bytesDone = try number(.completedLength)
        let total = try number(.totalLength)
        bytesTotal = total > 0 ? total : nil
        bytesPerSecond = try number(.downloadSpeed)
        // These two only exist around a checksum.
        let isChecking = values.contains(.verifiedLength) || values.contains(.verifyIntegrityPending)
        state = switch try values.decode(String.self, forKey: .status) {
        case "active": isChecking ? .checking : .downloading
        case "waiting", "paused": .waiting
        case "complete": .finished
        case "removed": .removed
        default:
            .failed(Failure(
                code: try values.decodeIfPresent(String.self, forKey: .errorCode) ?? "",
                message: try values.decodeIfPresent(String.self, forKey: .errorMessage) ?? ""
            ))
        }
    }
}

extension Transfer.Failure {
    /// The codes are listed under "Exit Status" in aria2's manual.
    init(code: String, message: String) {
        self = switch code {
        case "29": .busy
        case "22" where message.contains("status=429"): .busy
        case "3", "4", "22", "23", "24": .refused
        case "8": .cannotContinue
        case "2", "6", "19": .noConnection
        case "9": .diskFull
        case "15", "16", "17", "18": .cannotSave
        case "32": .damaged
        default: .other(message.isEmpty ? "aria2 error \(code)" : message)
        }
    }
}
