import Foundation

/// How files are downloaded.
///
/// Changes apply at once, except that a running download keeps its connections and options until it is resumed.
public struct DownloadSettings: Sendable, Equatable {
    public var downloadsAtOnce = 5
    /// From 1 to 16.
    public var connectionsPerFile = 16
    /// For all downloads together. Nil for no limit.
    public var bytesPerSecond: Int64?
    /// Nil if downloads never hold back.
    public var quietHours: QuietHours?
    public var keepsMacAwake = true
    /// Whether Xcode is unpacked once it has arrived. That includes a check of Apple's signature.
    public var unpacksXcode = true
    /// Whether a ZIP, 7z or tar file is unpacked once it has arrived, and then moved to the Trash.
    public var unpacksArchives = false
    /// Whether a download that failed tries again by itself, if that could help.
    public var triesAgain = true
    /// Where sorted downloads go, by what kind of file they are. Other kinds stay in the usual folder.
    public var kindFolders: [FileKind: URL] = [:]
    /// More options for aria2, one per line, as name=value.
    public var engineOptions = ""

    public init() {}
}
