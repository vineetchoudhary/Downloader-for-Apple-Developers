import Foundation
import Sites

/// One download, as the window shows it.
public struct Download: Identifiable, Sendable, Codable {
    public enum State: Hashable, Sendable, Codable {
        /// Asking the site for the file.
        case connecting
        /// Others go first.
        case queued
        case downloading
        /// Comparing the file with its published checksum.
        case checking
        /// The connection was lost. It continues by itself when that is back.
        case offline
        case paused
        /// Only someone who signs in can get this file.
        case needsSignIn
        /// The link leads to a web page, where someone has to choose the file.
        case needsChoice
        /// - Parameter isVerified: Whether the file matches its published checksum. Most files have none.
        case finished(isVerified: Bool)
        case failed(String)
    }

    public let id: UUID
    /// The link that was pasted or clicked.
    public internal(set) var link: URL
    public internal(set) var siteID: Site.ID?
    public let folder: URL
    public internal(set) var state = State.connecting
    public internal(set) var bytesDone: Int64 = 0
    /// Nil until the size is known.
    public internal(set) var bytesTotal: Int64?
    public internal(set) var bytesPerSecond: Int64 = 0

    /// Nil until the site has said what the file is.
    var fileName: String?
    /// What the site calls it. The file has a number added if that name was taken.
    var originalName: String?
    var referer: String?
    var marks: Set<String> = []

    /// The file's name, or a guess for as long as only the link is known.
    public var name: String {
        fileName ?? (link.pathComponents.last { $0 != "/" } ?? link.shortHost)
    }

    /// Whether it is under way, without needing anyone.
    public var isActive: Bool {
        switch state {
        case .connecting, .queued, .downloading, .checking, .offline: true
        case .paused, .needsSignIn, .needsChoice, .finished, .failed: false
        }
    }

    public var isFinished: Bool {
        if case .finished = state { true } else { false }
    }

    /// The complete file. Someone may have moved it since.
    public var file: URL? {
        isFinished ? fileName.map { folder.appending(path: $0) } : nil
    }

    var unfinishedFile: URL { folder.appending(path: name + unfinishedSuffix) }
    /// Where aria2 keeps track of which parts it has.
    var progressFile: URL { unfinishedFile.appendingPathExtension("aria2") }

    /// Whether this is what the download has been fetching so far. A file can change on the server.
    func isSame(as file: RemoteFile) -> Bool {
        if let bytesTotal, let size = file.size, bytesTotal != size { return false }
        return marks.isEmpty || file.marks.isEmpty || !marks.isDisjoint(with: file.marks)
    }

    // The cookies are left out on purpose, because this ends up in a file on disk.
    private enum CodingKeys: String, CodingKey {
        case id, link, siteID, folder, state, bytesDone, bytesTotal, fileName, originalName, referer, marks
    }
}
