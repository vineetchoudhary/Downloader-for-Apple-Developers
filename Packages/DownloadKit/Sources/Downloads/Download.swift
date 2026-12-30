import Foundation
import Sites

/// One download, as the window shows it.
public struct Download: Identifiable, Sendable, Codable {
    public enum State: Hashable, Sendable, Codable {
        /// Asking the site for the file.
        case connecting
        /// Others go first.
        case queued
        /// It starts by itself when the quiet hours are over.
        case scheduled
        case downloading
        /// Comparing the file with its published checksum.
        case checking
        /// Everything has arrived. Checking Apple's signature, and taking Xcode out of its archive.
        case unpacking
        /// Everything has arrived. Comparing its pieces with Apple's list of them.
        case comparing
        /// The connection was lost. It continues by itself when that is back.
        case offline
        /// It failed, for a reason that may go away. Then it tries again by itself.
        case retrying(reason: String, at: Date)
        case paused
        /// Only someone who signs in can get this file.
        case needsSignIn
        /// The link leads to a web page, where someone has to choose the file.
        case needsChoice
        /// The link stands for several files, and someone has to say which.
        case hasFiles
        /// - Parameter isVerified: Whether the file matches its published checksum. Most files have none.
        case finished(isVerified: Bool)
        case failed(String)
    }

    /// Files that were chosen together, such as those of a model.
    public struct Batch: Identifiable, Hashable, Sendable, Codable {
        public let id: UUID
        public let name: String
        public let folder: URL
        /// Whether the folder was made for these files. Nil for those from before 3.3.0.
        public let isOwnFolder: Bool?

        init(id: UUID, name: String, folder: URL, isOwnFolder: Bool? = nil) {
            self.id = id
            self.name = name
            self.folder = folder
            self.isOwnFolder = isOwnFolder
        }
    }

    public let id: UUID
    /// The link that was pasted or clicked.
    public internal(set) var link: URL
    public internal(set) var siteID: Site.ID?
    public internal(set) var folder: URL
    /// Nil for one that stands alone.
    public internal(set) var batch: Batch?
    public internal(set) var state = State.connecting
    public internal(set) var bytesDone: Int64 = 0
    /// Nil until the size is known.
    public internal(set) var bytesTotal: Int64?
    public internal(set) var bytesPerSecond: Int64 = 0
    /// Whether the site's page has to stay open for this one. It can't be paused.
    public internal(set) var isInBrowser = false
    /// Nil unless it is an archive that has been checked.
    public internal(set) var isSignedByApple: Bool?
    /// Why something that comes after the download didn't work.
    public internal(set) var remark: String?

    /// Nil until the site has said what the file is.
    var fileName: String?
    /// What the site calls it. The file has a number added if that name was taken.
    var originalName: String?
    /// What came out of the archive.
    var unpackedName: String?
    /// The SHA-256 that came with the link.
    var sha256: String?
    var referer: String?
    var marks: Set<String> = []
    /// Whether it goes to the folder for its kind of file, if there is one. Only its name tells what kind it is.
    var isSorted: Bool?
    /// Whether it should start in spite of the quiet hours.
    var ignoresQuietHours: Bool?
    /// When the pause ends that this counts for. Nil if it was version 3.2.0 that started it.
    var pauseEnd: Date?
    /// Whether it goes on by itself as soon as its disk is there.
    var waitsForDisk: Bool?
    /// Whether it goes before all others that wait.
    public internal(set) var isPreferred: Bool?
    /// What someone wants to have the file compared with.
    public internal(set) var wanted: Checksum?
    /// Whether the file has matched a checksum, for when it is being unpacked.
    var isRight: Bool?
    /// Whether everything has arrived, but doesn't match a checksum from a list next to the file.
    var differsFromList: Bool?
    /// Whether the archive is still there after it was unpacked, because its disk has no Trash.
    var keepsArchive: Bool?
    /// How often the last steps have begun again, because the app was closed in the middle of them.
    var restarts: Int?
    /// Whether the file has no link of its own, so someone has to choose it on the page once more.
    var needsPage: Bool?

    init(id: UUID = UUID(), link: URL, siteID: Site.ID?, folder: URL) {
        self.id = id
        self.link = link
        self.siteID = siteID
        self.folder = folder
    }

    /// The file's name, or a guess for as long as only the link is known.
    public var name: String {
        fileName ?? originalName ?? link.likelyName
    }

    /// Whether it is under way, without needing anyone.
    public var isActive: Bool {
        switch state {
        case .connecting, .queued, .scheduled, .downloading, .checking, .unpacking, .comparing, .offline, .retrying: true
        case .paused, .needsSignIn, .needsChoice, .hasFiles, .finished, .failed: false
        }
    }

    public var isFinished: Bool {
        if case .finished = state { true } else { false }
    }

    /// Whether everything is here already, and the app is only looking after the file.
    public var isInFinalStep: Bool { state == .unpacking || state == .comparing }

    /// Whether nothing is left to download.
    var isComplete: Bool { isFinished || isInFinalStep }

    /// Whether a complete file still has to be compared or unpacked.
    var hasStepsLeft: Bool { isInFinalStep || isFinished && waitsForDisk == true }

    /// Whether it waits before it tries again.
    public var isRetrying: Bool {
        if case .retrying = state { true } else { false }
    }

    /// Whether there is a link to the file itself. Some have to be chosen on a page each time.
    public var hasOwnLink: Bool { needsPage != true && state != .needsChoice && state != .hasFiles }

    /// Whether it has stopped, and could go on with another link to the same file.
    public var canRenew: Bool {
        // A browser can't continue a file. And one that only has the wrong checksum is complete.
        (!isActive || isRetrying) && !isFinished && bytesDone > 0 && fileName != nil && needsPage != true && differsFromList != true
    }

    /// Whether it has failed because of its link, for example because that has expired.
    public var hasBadLink: Bool { canRenew && hasFailed(for: [.refused, .notFound]) }
    /// Whether only the browser that someone usually uses can get it.
    public var needsOwnBrowser: Bool { hasFailed(for: [.onlyInBrowser]) }

    private func hasFailed(for problems: [LinkProblem]) -> Bool {
        guard case .failed(let reason) = state else { return false }
        return problems.contains { $0.localizedDescription == reason }
    }

    /// Whether the app could unpack it. Those that Apple has signed don't count.
    public var isArchive: Bool { Archive.isArchive(name) }

    /// Files that were chosen together may be parts of something, and have a folder already.
    var isLooseArchive: Bool { isArchive && batch == nil }

    /// Whether someone can decide that the file is good in spite of its checksum.
    public var canKeepAnyway: Bool {
        if case .failed = state { differsFromList == true } else { false }
    }

    /// The complete file. Someone may have moved it since.
    public var file: URL? {
        isFinished ? fileName.map { folder.appending(path: $0) } : nil
    }

    /// What was in the archive, if the app has unpacked it.
    public var unpackedItem: URL? {
        isFinished ? unpackedName.map { folder.appending(path: $0) } : nil
    }

    /// The disk that the file was saved on, if it isn't connected. Nobody knows then whether the file is still there.
    public var missingDisk: String? {
        var place = folder.standardizedFileURL
        // Links can lead around in circles.
        for _ in 0..<40 {
            if place.exists { return nil }
            let parent = place.deletingLastPathComponent()
            if parent.path(percentEncoded: false) == "/Volumes/" { return place.lastPathComponent }
            // The folder for downloads can be a link to another disk.
            let target = try? FileManager.default.destinationOfSymbolicLink(atPath: place.path)
            place = target.map { URL(filePath: $0, relativeTo: parent).standardizedFileURL } ?? parent
        }
        return nil
    }

    /// Whether the archive went to the Trash after it was unpacked. Those that Apple has signed stay.
    public var hasOnlyContents: Bool { unpackedName != nil && isSignedByApple != true && keepsArchive != true }

    /// The hidden folder that an archive is unpacked in. The name stays the same, so the app finds it again after a crash.
    var workshopName: String { ".\(id.uuidString)" }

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
        case id, link, siteID, folder, batch, state, bytesDone, bytesTotal, isSignedByApple, remark
        case fileName, originalName, unpackedName, sha256, referer, marks, isSorted, ignoresQuietHours, needsPage
        case differsFromList, isPreferred, wanted, isRight, keepsArchive, restarts, pauseEnd, waitsForDisk
    }

    /// Some of what `remark` can say.
    enum Remark {
        static let differs = "Doesn't match the checksum you have for it"
        static let notCompared = "Couldn't be compared with the checksum you have for it"
        static let notComparedByApple = "Couldn't be compared with Apple's checksums"
        static let archiveStays = "The archive couldn't be moved to the Trash"
        static let notComparedYet = "Not checked yet, because its disk isn't connected"
        static let notUnpackedYet = "Not unpacked yet, because its disk isn't connected"
        static func notUnpacked(_ reason: String) -> String { "Not unpacked: \(reason)" }
    }
}
