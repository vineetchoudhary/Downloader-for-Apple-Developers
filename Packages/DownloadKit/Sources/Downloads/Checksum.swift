import CryptoKit
import Foundation

/// A checksum that someone has for a file, such as one from the web page of whoever made it.
public struct Checksum: Sendable, Hashable, Codable {
    public enum Kind: String, CaseIterable, Sendable, Codable {
        case md5 = "MD5", sha1 = "SHA-1", sha256 = "SHA-256", sha384 = "SHA-384", sha512 = "SHA-512"

        /// How many characters it has. No two kinds have the same number.
        fileprivate var length: Int {
            switch self {
            case .md5: 32
            case .sha1: 40
            case .sha256: 64
            case .sha384: 96
            case .sha512: 128
            }
        }
    }

    public let kind: Kind
    /// In lower case.
    public let value: String

    init(kind: Kind, value: String) {
        self.kind = kind
        self.value = value
    }

    /// Finds the first one in some text, such as "sha256:9f86d0…", "9f86d0…  name.iso" or "SHA256 (name.iso) = 9f86d0…".
    public init?(in text: String) {
        for match in text.matches(of: /[0-9A-Fa-f]+/) {
            // Letters around it mean that it is only a part of something else.
            let before = text[..<match.range.lowerBound].last, after = text[match.range.upperBound...].first
            guard before?.isLetter != true, after?.isLetter != true,
                  let kind = Kind.allCases.first(where: { $0.length == match.0.count })
            else { continue }
            self.init(kind: kind, value: match.0.lowercased())
            return
        }
        return nil
    }

    /// Computes the checksum of a file.
    ///
    /// - Parameter progress: Hears how much of the file has been read, from 0 to 1.
    @concurrent public init(
        _ kind: Kind, of file: URL, progress: @Sendable (Double) -> Void = { _ in }
    ) async throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        try handle.seek(toOffset: 0)
        var hash: any HashFunction = switch kind {
        case .md5: Insecure.MD5()
        case .sha1: Insecure.SHA1()
        case .sha256: SHA256()
        case .sha384: SHA384()
        case .sha512: SHA512()
        }
        var done: UInt64 = 0
        while true {
            try Task.checkCancellation()
            let count = try autoreleasepool {
                let data = try handle.read(upToCount: 8 << 20) ?? Data()
                hash.update(data: data)
                return data.count
            }
            if count == 0 { break }
            done += UInt64(count)
            progress(min(1, Double(done) / Double(max(size, 1))))
        }
        self.init(kind: kind, value: hash.text)
    }
}

extension HashFunction {
    fileprivate var text: String { finalize().map { String(format: "%02x", $0) }.joined() }
}
