import Foundation

/// Options in aria2's own words that it has agreed to. Only the engine can make them.
public struct EngineOptions: Sendable, Equatable {
    let values: [String: String]

    public init() { self.init(values: [:]) }

    init(values: [String: String]) { self.values = values }

    /// Reads one option per line, as name=value, the way aria2's own settings file has them.
    init(parsing text: String) throws(EngineOptionProblem) {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            // Text fields like to turn "--" into a longer dash.
            let name = String(parts[0].drop { "-–—".contains($0) })
            guard parts.count == 2, !parts[1].isEmpty else { throw .noValue(name) }
            if Self.reserved.contains(name) { throw .reserved(name) }
            values[name] = parts[1]
        }
        self.values = values
    }

    /// The app depends on these. Some would only confuse it, others would damage files or crash aria2.
    private static let reserved: Set = [
        "allow-overwrite", "always-resume", "auto-file-renaming", "checksum", "conditional-get", "continue", "dir",
        "dry-run", "force-save", "gid", "hash-check-only", "header", "out", "parameterized-uri", "pause", "referer",
        "remove-control-file", "user-agent",
    ]
}

public enum EngineOptionProblem: LocalizedError, Equatable {
    case noValue(String)
    case reserved(String)
    case unknown(String)
    case refused(String)

    public var errorDescription: String? {
        switch self {
        case .noValue(let name): "“\(name)” needs a value, as in \(name)=value."
        case .reserved(let name): "The app sets “\(name)” itself, so it can't be changed here."
        case .unknown(let name): "aria2 doesn't know “\(name)”, or can't set it for a single download."
        case .refused(let name): "aria2 doesn't accept this value for “\(name)”."
        }
    }
}
