import Foundation

/// All versions of Android Studio for Macs with Apple silicon, the newest first. JetBrains keeps this list, for those who
/// make plugins: https://plugins.jetbrains.com/docs/intellij/android-studio-releases-list.html
public func androidStudioVersions() async throws -> [SoftwareVersion] {
    let address = URL(string: "https://jb.gg/android-studio-releases-list.json")!
    // It is a megabyte, and their server often takes more than five seconds for that.
    return try full(androidStudioVersions(in: await answer(from: address, within: 30)))
}

func androidStudioVersions(in answer: Data) throws -> [SoftwareVersion] {
    struct List: Decodable {
        struct Content: Decodable { let item: [Readable<Entry>] }
        struct Entry: Decodable {
            struct File: Decodable { let link, size, checksum: String? }
            let name, version, channel: String, date: String?
            let download: [File]
        }
        let content: Content
    }
    let day = Date.ParseStrategy(
        format: "\(month: .wide) \(day: .defaultDigits), \(year: .defaultDigits)", locale: Locale(identifier: "en_US"),
        timeZone: .current
    )
    var seen: Set<URL> = []
    return try readable(JSONDecoder().decode(List.self, from: answer).content.item).compactMap { entry in
        // Some of the first ones have only the ZIP file.
        let files = ["-mac_arm.dmg", "-mac_arm.zip"].lazy.compactMap { ending in
            entry.download.first { $0.link?.hasSuffix(ending) == true }
        }
        // Two versions can have the same file.
        guard let file = files.first, let link = file.link.flatMap(googlesFile), seen.insert(link).inserted else { return nil }
        let stage: SoftwareVersion.Stage = switch entry.channel {
        case "Release", "Patch": .final
        case "RC": .candidate
        case "Beta": .beta
        default: .canary
        }
        return SoftwareVersion(
            name: entry.name, build: entry.version, date: entry.date.flatMap { try? Date($0, strategy: day) }, stage: stage, neededMacOS: nil,
            isSigned: nil, roughSize: file.size,
            file: FileList.File(path: link.lastPathComponent, link: link, sha256: file.checksum.flatMap(sha256(from:)))
        )
    }
}

/// Where Google has the file. Nil if the address isn't Google's, or not secure.
private func googlesFile(_ address: String) -> URL? {
    guard let link = URL(string: address), link.scheme == "https",
          link.shortHost == "dl.google.com" || link.shortHost.hasSuffix(".gvt1.com")
    else { return nil }
    return link
}
