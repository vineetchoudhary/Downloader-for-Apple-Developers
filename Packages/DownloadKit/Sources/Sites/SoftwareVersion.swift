import Foundation

/// A version of something that the app has a list for: Xcode, Android Studio, the system for a device, or an installer for
/// macOS or Linux.
public struct SoftwareVersion: Sendable, Equatable, Identifiable, Codable {
    /// Such as "Xcode 27.3 beta 2".
    public let name: String
    /// Such as "27C5035i".
    public let build: String
    public let date: Date?
    public let stage: Stage
    /// The oldest macOS it runs on, such as "26.6". Nil if that isn't known, or doesn't apply.
    public let neededMacOS: String?
    /// Whether Apple still lets devices install it. Nil if it doesn't need that.
    public let isSigned: Bool?
    /// Nil if it isn't an installer for macOS.
    public var macs: Macs?
    /// Such as "1.5 GB", if the list doesn't say exactly how big the file is.
    public var roughSize: String?
    /// What it belongs to in a list with several systems, such as "Ubuntu".
    public var family: String?
    /// What sets it apart from the others.
    public var remark: String?
    public let file: FileList.File

    public var id: URL { file.link }

    /// From the least to the most finished one.
    public enum Stage: String, Sendable, Codable, CaseIterable {
        /// What was made that week, for those who want to try it early.
        case canary
        case beta
        /// Meant to be the final version, but not yet for everyone.
        case candidate
        case final
    }

    /// Which Macs an installer is for.
    public enum Macs: String, Sendable, Codable {
        case appleSilicon, alsoIntel
        /// Those that had just come out. Until the next version, Apple has a build of its own for them.
        case fewNew
    }
}

extension [SoftwareVersion] {
    /// How finished the versions in a list are, so that someone can choose between them. The most finished ones come first.
    public var stages: [SoftwareVersion.Stage] {
        let stages = Set(map(\.stage))
        return SoftwareVersion.Stage.allCases.reversed().filter(stages.contains)
    }

    /// The systems in a list with several of them, in the order of the list.
    public var families: [String] { compactMap(\.family).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }
}
