import Foundation

/// A setting that is off at first. The app suggests it at a moment when it could help.
public enum Suggestion: String, CaseIterable, Sendable {
    /// Unpacks archives when they arrive.
    case unpacking
    /// Gives the files from a site a folder of their own.
    case siteFolder
    /// Sorts all other files into folders by their type.
    case sorting
    /// Opens the app at login.
    case openingAtLogin
    /// Lets the Mac sleep when everything is done.
    case sleeping

    /// What could help with a download that has just started. The most helpful one comes first.
    ///
    /// - Parameters:
    ///   - all: The whole list, with this download in it.
    ///   - canHaveFolder: Whether the site of this download is one that someone can choose a folder for, and hasn't yet.
    public static func fitting(
        _ download: Download, among all: [Download], unpacksArchives: Bool, sortsByKind: Bool, canHaveFolder: Bool
    ) -> [Suggestion] {
        var found: [Suggestion] = []
        if download.isLooseArchive, !unpacksArchives { found.append(.unpacking) }
        // Then the files have found their order already.
        if sortsByKind { return found }
        if let site = download.siteID, canHaveFolder {
            // Files that were chosen together count once.
            let visits = Set(all.filter { $0.siteID == site }.map { $0.batch?.id ?? $0.id })
            if visits.count >= 3 { found.append(.siteFolder) }
        }
        if download.isSorted == true, FileKind(ofFileNamed: download.name) != nil {
            let kinds = Set(all.filter { $0.isSorted == true }.compactMap { FileKind(ofFileNamed: $0.name) })
            if kinds.count >= 3 { found.append(.sorting) }
        }
        return found
    }

    /// Whether downloads will go on for a while after someone has gone to bed.
    ///
    /// - Parameter timeLeft: How long everything will take, in seconds. Nil if nobody knows.
    public static func isForTheNight(timeLeft: TimeInterval?, at now: Date = .now, in calendar: Calendar = .current) -> Bool {
        isNight(at: now, in: calendar) && (timeLeft ?? 0) >= 3600
    }

    /// Whether most people are in bed, or soon will be.
    public static func isNight(at now: Date = .now, in calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: now)
        return hour >= 20 || hour < 5
    }

    /// Whether unfinished downloads had to wait until someone opened the app, because the Mac has restarted.
    ///
    /// - Parameters:
    ///   - saved: When the app was last there to save its list.
    ///   - login: When someone logged in.
    public static func hasWaited(since saved: Date?, login: Date?, now: Date = .now) -> Bool {
        guard let saved, let login, saved < login else { return false }
        // Right after the login, macOS opens the apps again that were open before.
        return now > login + 180
    }

    /// What someone has said to earlier suggestions, so that the app doesn't ask too often.
    public struct Answers: Equatable, Sendable {
        public enum Answer: Sendable { case yes, notNow, never }

        /// When each suggestion may come up again. For the preferences.
        public private(set) var dates: [String: Date]
        /// The name for all of them together.
        private static let any = "any"
        private static let day: TimeInterval = 24 * 60 * 60

        public init(dates: [String: Date] = [:]) { self.dates = dates }

        public func allow(_ suggestion: Suggestion, at now: Date = .now) -> Bool {
            [Self.any, suggestion.rawValue].allSatisfy { dates[$0].map { $0 <= now } ?? true }
        }

        /// Remembers that the app has suggested something. One a day is enough, even if nobody answers.
        public mutating func noteSuggestion(at now: Date = .now) { dates[Self.any] = now + Self.day }

        public mutating func note(_ answer: Answer, to suggestion: Suggestion, at now: Date = .now) {
            // The question can have waited for days.
            noteSuggestion(at: now)
            dates[suggestion.rawValue] = switch answer {
            // This is only for the moment, so it can be right another time.
            case .yes where suggestion == .sleeping: now + Self.day
            // Whoever turns it off again after that has made up their mind.
            case .yes, .never: .distantFuture
            case .notNow: now + 7 * Self.day
            }
        }
    }
}
