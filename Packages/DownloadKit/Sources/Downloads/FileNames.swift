import Foundation
import Sites

/// Unfinished downloads end in this, so a file with its real name is always complete.
let unfinishedSuffix = ".part"

/// Turns whatever a server sent into a name that is safe to use for a file.
public func safeFileName(_ name: String) -> String {
    let unsafe = CharacterSet(charactersIn: "/:").union(.controlCharacters)
    var name = name.components(separatedBy: unsafe).joined(separator: "-")
        .trimmingCharacters(in: .whitespaces)
    name = String(name.drop { $0 == "." })
    // macOS allows 255 bytes, and aria2 adds an ending of its own.
    let ending = (name as NSString).pathExtension
    var stem = (name as NSString).deletingPathExtension
    while stem.utf8.count + ending.utf8.count > 220, !stem.isEmpty { stem.removeLast() }
    if stem.isEmpty { stem = "Download" }
    return ending.isEmpty ? stem : "\(stem).\(ending)"
}

extension FileList {
    /// What the folder that keeps the files together is called on this Mac. A site can also call it "..", and that would
    /// lead somewhere else.
    public var safeFolder: String? { folder.map(safeFileName) }
}

extension FileList.File {
    /// The folders that it belongs in, and its own name, as they are called on this Mac.
    var safeNames: [String] { path.split(separator: "/").map { safeFileName(String($0)) } }

    /// Where the file is once it's here, if this folder is the one for all of them.
    public func place(in folder: URL) -> URL { safeNames.reduce(folder) { $0.appending(component: $1) } }
}

/// The name itself, or "Name 2.zip" if it is reserved or a finished or unfinished file has it.
func unusedFileName(_ name: String, in folder: URL, reserved: Set<String> = []) -> String {
    // To most Mac disks, "A.zip" and "a.zip" are the same file.
    let reserved = Set(reserved.map { $0.lowercased() })
    func isTaken(_ name: String) -> Bool {
        reserved.contains(name.lowercased()) || [name, name + unfinishedSuffix].contains {
            FileManager.default.fileExists(atPath: folder.appending(path: $0).path(percentEncoded: false))
        }
    }
    let ending = (name as NSString).pathExtension
    let stem = (name as NSString).deletingPathExtension
    var candidate = name
    var number = 2
    while isTaken(candidate) {
        candidate = ending.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ending)"
        number += 1
    }
    return candidate
}
