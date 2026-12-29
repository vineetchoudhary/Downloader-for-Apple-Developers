import Foundation
import UniformTypeIdentifiers

/// What kind of file something is, going by its name. Each kind can have a folder of its own.
public enum FileKind: String, CaseIterable, Sendable {
    /// Also disk images, and the systems of devices.
    case installer
    case archive, video, audio, picture, document

    /// Nil for files that belong to none of them, such as a program's source code.
    public init?(ofFileNamed name: String) {
        let ending = (name as NSString).pathExtension.lowercased()
        // What other kinds of files are called depends on the apps on this Mac.
        if let kind = Self.endings.first(where: { $0.value.contains(ending) })?.key {
            self = kind
        } else if !Self.unclear.contains(ending), let type = UTType(filenameExtension: ending),
                  let kind = Self.types.first(where: { type.conforms(to: $0.type) })?.kind {
            self = kind
        } else {
            return nil
        }
    }

    private static let endings: [FileKind: Set<String>] = [
        .installer: ["dmg", "pkg", "mpkg", "iso", "img", "ipsw", "xip", "aea", "exe", "msi", "deb", "rpm", "apk"],
        .archive: ["zip", "gz", "tgz", "bz2", "tbz", "xz", "txz", "zst", "7z", "rar", "tar"],
        .document: [
            "pdf", "epub", "mobi", "txt", "md", "rtf", "csv", "doc", "docx", "xls", "xlsx", "ppt", "pptx",
            "pages", "numbers", "key", "odt", "ods", "odp",
        ],
    ]

    /// macOS takes these for archives, videos, music and photos from long ago. Today, they are mostly programs and
    /// models, source code, and images of disks.
    private static let unclear: Set = ["bin", "ts", "mod", "raw"]

    private static let types: [(type: UTType, kind: FileKind)] = [
        (.audio, .audio), (.audiovisualContent, .video), (.image, .picture), (.diskImage, .installer), (.archive, .archive),
    ]

    /// What its folder is called if nobody chooses another one.
    public var folderName: String {
        switch self {
        case .installer: "Installers"
        case .archive: "Archives"
        case .video: "Videos"
        case .audio: "Music"
        case .picture: "Pictures"
        case .document: "Documents"
        }
    }
}
