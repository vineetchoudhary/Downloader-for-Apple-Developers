import Foundation

/// A file on a server, with what is needed to fetch it outside the browser.
public struct RemoteFile: Sendable, Equatable {
    /// The link that was pasted or clicked. It often leads to a signed link that soon expires,
    /// so this is the one to follow again later.
    public let source: URL
    /// Where the file is right now.
    public let link: URL
    public let name: String
    /// Nil if the server didn't say.
    public let size: Int64?
    /// Whether the server says it can send the rest of a file. Some can without saying so.
    public let isResumable: Bool
    /// What the server marks this version of the file with. If none of the marks are the same
    /// later on, it has become another file.
    public let marks: Set<String>
    public let headers: [String: String]

    public init(
        source: URL, link: URL, name: String, size: Int64? = nil, isResumable: Bool = false,
        marks: Set<String> = [], headers: [String: String] = [:]
    ) {
        self.source = source
        self.link = link
        self.name = name
        self.size = size
        self.isResumable = isResumable
        self.marks = marks
        self.headers = headers
    }

    /// - Parameter name: What the page calls it, if it does.
    init(_ response: URLResponse, at link: URL, from source: URL, named name: String? = nil, headers: [String: String]) {
        let http = response as? HTTPURLResponse
        // A compressed response has a different length from the file.
        let isCompressed = http?.value(forHTTPHeaderField: "Content-Encoding").map { $0 != "identity" } ?? false
        let size = response.expectedContentLength
        // Without a name on the page, the browser asks the system for one, too.
        let name = name == response.suggestedFilename ? nil : name
        self.init(
            source: source,
            link: link,
            name: name ?? response.fileName ?? link.lastPathComponent,
            size: size > 0 && !isCompressed ? size : nil,
            isResumable: http?.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased() == "bytes",
            marks: Set(["ETag", "Last-Modified"].compactMap { http?.value(forHTTPHeaderField: $0) }),
            headers: headers
        )
    }

    /// Whether both can be the same version of the same file, by size and marks.
    func isSame(as other: RemoteFile) -> Bool {
        if let size, let otherSize = other.size, size != otherSize { return false }
        return marks.isEmpty || other.marks.isEmpty || !marks.isDisjoint(with: other.marks)
    }
}

extension RemoteFile {
    /// Gets some small parts of the file. Nil if the site only sends whole files, and so can't continue one.
    public func parts(_ ranges: [Range<Int64>]) async -> [Data]? {
        let session = URLSession(cookies: nil, timeout: 20)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: link)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        var parts: [Data] = []
        // One after another, because some sites don't put up with many connections.
        for range in ranges {
            request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range")
            guard let (bytes, response) = try? await session.bytes(for: request),
                  (response as? HTTPURLResponse)?.statusCode == 206
            else { return nil }
            var part = Data(capacity: range.count)
            do { for try await byte in bytes.prefix(range.count) { part.append(byte) } } catch { return nil }
            parts.append(part)
        }
        return parts
    }
}

/// Some servers, such as Google Drive, send names in UTF-8 without saying so. The system then reads each byte as a letter.
private func repaired(_ name: String) -> String {
    name.data(using: .isoLatin1).flatMap { String(data: $0, encoding: .utf8) } ?? name
}

extension URLResponse {
    /// What the file is called. Without a name from the server, that is the last part of its link.
    fileprivate var fileName: String? {
        guard let name = suggestedFilename.map(repaired), let last = url?.lastPathComponent else { return nil }
        // Many servers say "plain text" about every kind of file that they don't know, and then the system adds ".txt". Names
        // such as LICENSE and Makefile have no ending on purpose.
        let isAdded = name.hasSuffix(".txt") && !last.lowercased().hasSuffix(".txt") && !disposition.contains("filename")
        return isAdded && (last.contains(".") || last.first?.isUppercase == true) ? String(name.dropLast(4)) : name
    }

    var isWebPage: Bool { ["text/html", "application/xhtml+xml"].contains(mimeType) && !isAttachment }

    /// Whether the server asks for this to be saved, whatever it is.
    var isAttachment: Bool { disposition.hasPrefix("attachment") }

    /// What the server says about saving this, in lower case.
    private var disposition: String {
        (self as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
    }
}
