import Foundation

/// Keeps lists of versions and devices as they were the last time. So they open at once, and are there even if the site
/// that has them isn't.
public struct SavedLists: Sendable {
    public struct Saved<Entry: Codable & Sendable>: Codable, Sendable {
        public let entries: [Entry]
        public let date: Date
    }

    private let folder: URL

    /// - Parameter folder: Gets a file for each list. It doesn't matter if they get lost.
    public init(in folder: URL) {
        self.folder = folder
    }

    /// - Parameter name: What the list is for, such as "iPhone18,1".
    /// - Returns: Nil if there is none, or if another version of the app has saved it in its own way.
    public func list<Entry>(_ name: String, of type: Entry.Type = Entry.self) -> Saved<Entry>? {
        (try? Data(contentsOf: file(for: name))).flatMap { try? JSONDecoder().decode(Saved<Entry>.self, from: $0) }
    }

    /// - Parameter isComplete: Whether all of it is new. If a part is still from the last time, the date stays the one of
    ///   that time, too.
    public func save<Entry: Codable & Sendable>(_ entries: [Entry], as name: String, isComplete: Bool = true, at date: Date = .now) {
        let date = isComplete ? date : list(name, of: Entry.self)?.date ?? date
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(Saved(entries: entries, date: date)).write(to: file(for: name), options: .atomic)
    }

    private func file(for name: String) -> URL {
        folder.appending(component: name.filter { $0.isLetter || $0.isNumber || $0 == "," || $0 == "-" } + ".json")
    }
}
