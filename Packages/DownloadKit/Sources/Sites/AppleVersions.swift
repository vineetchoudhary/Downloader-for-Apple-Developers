import Foundation

/// A version of Xcode, of the system for a device, or of an installer for macOS.
public struct AppleVersion: Sendable, Equatable, Identifiable, Codable {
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
    public let file: FileList.File

    public var id: URL { file.link }

    public enum Stage: String, Sendable, Codable {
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

/// A device that ipsw.me lists system files for.
public struct AppleDevice: Sendable, Hashable, Identifiable, Codable {
    public enum Kind: String, Sendable, CaseIterable, Codable {
        case iPhone, iPad, mac, appleTV, other
    }

    /// Such as "iPhone 18 Pro Max".
    public let name: String
    /// Such as "iPhone19,7".
    public let identifier: String
    public let kind: Kind

    public var id: String { identifier }

    /// Nil for devices without system files. Apple updates its watches only over the air.
    init?(name: String, identifier: String) {
        self.identifier = identifier
        switch identifier.prefix(while: \.isLetter) {
        case "Watch": return nil
        case "iPhone": kind = .iPhone
        case "iPad": kind = .iPad
        case "Mac", "MacBookPro", "MacBookAir", "Macmini", "iMac", "ADP", "VirtualMac": kind = .mac
        case "AppleTV": kind = .appleTV
        // All Macs with this chip share their files, so one of them stands for all.
        case "iBridge" where identifier != "iBridge2,1": return nil
        default: kind = .other
        }
        self.name = switch identifier {
        case Self.virtualMac: "Virtual Machines"
        case "iBridge2,1": "Macs with a T2 Chip"
        default: name
        }
    }

    /// Stands for all virtual machines on Macs with Apple silicon.
    private static let virtualMac = "VirtualMac2,1"

    public var isVirtual: Bool { identifier == Self.virtualMac }

    /// The first iPhones and iPods install old versions without asking Apple.
    fileprivate var alwaysNeedsSignature: Bool {
        !["iPhone1,1", "iPhone1,2", "iPod1,1", "iPod2,1"].contains(identifier)
    }

    /// What its system is called.
    func system(_ version: String) -> String {
        let number = Int(version.prefix(while: \.isNumber)) ?? 0
        let name = switch identifier.prefix(while: \.isLetter) {
        case "iPhone", "iPod": "iOS"
        case "iPad": number < 13 ? "iOS" : "iPadOS"
        case "AppleTV": number < 9 ? "Apple TV Software" : "tvOS"
        case "RealityDevice": "visionOS"
        case "AudioAccessory": "HomePod Software"
        case "iBridge": "bridgeOS"
        case _ where kind == .mac: "macOS"
        default: "Version"
        }
        return name + " " + version
    }
}

/// All devices, the newest of each kind first. People who follow what Apple publishes keep this list, and the next two.
public func appleDevices() async throws -> [AppleDevice] {
    try full(appleDevices(in: await answer(from: ipsw.appending(path: "devices"))))
}

/// All versions for a device, the newest first. Empty if Apple only updates it over the air.
public func systemVersions(for device: AppleDevice) async throws -> [AppleVersion] {
    let address = ipsw.appending(components: "device", device.identifier)
        .appending(queryItems: [URLQueryItem(name: "type", value: "ipsw")])
    return try systemVersions(for: device, in: await answer(from: address))
}

/// All versions of Xcode, the newest first.
public func xcodeVersions() async throws -> [AppleVersion] {
    try full(xcodeVersions(in: await answer(from: URL(string: "https://xcodereleases.com/data.json")!)))
}

private let ipsw = URL(string: "https://api.ipsw.me/v4")!

/// How long to wait for a list, in seconds. Then the site's own page can stand in for it.
let patience: TimeInterval = 10

/// A list without anything in it isn't the right one.
func full<Entry>(_ list: [Entry]) throws -> [Entry] {
    if list.isEmpty { throw URLError(.cannotParseResponse) }
    return list
}

private func answer(from address: URL) async throws -> Data {
    let session = URLSession(cookies: nil, timeout: patience)
    defer { session.finishTasksAndInvalidate() }
    return try await answer(from: address, in: session)
}

func answer(from address: URL, in session: URLSession) async throws -> Data {
    let (data, response) = try await session.data(from: address)
    guard response.isGood else { throw LinkProblem.siteError((response as? HTTPURLResponse)?.statusCode ?? 0) }
    return data
}

func appleDevices(in answer: Data) throws -> [AppleDevice] {
    struct Entry: Decodable { let name, identifier: String }
    /// Newer kinds of names come first, such as "Mac18,5" before "MacBookPro17,1".
    let order = ["VirtualMac", "Mac", "RealityDevice", "AudioAccessory", "HomeAccessory", "iPod", "iBridge"]
    func rank(_ device: AppleDevice) -> Int {
        order.firstIndex(of: String(device.identifier.prefix(while: \.isLetter))) ?? order.count
    }
    return try JSONDecoder().decode([Entry].self, from: answer)
        .compactMap { AppleDevice(name: $0.name, identifier: $0.identifier) }
        .sorted {
            if rank($0) != rank($1) { return rank($0) < rank($1) }
            return $0.identifier.compare($1.identifier, options: .numeric) == .orderedDescending
        }
}

func xcodeVersions(in answer: Data) throws -> [AppleVersion] {
    struct Entry: Decodable {
        struct Version: Decodable {
            struct Stage: Decodable { let release, gm: Bool?, beta, rc, gmSeed, dp: Int? }
            let number, build: String?
            let release: Stage
        }
        struct Day: Decodable { let year, month, day: Int }
        struct Links: Decodable {
            struct Download: Decodable { let url: URL, size: Int64? }
            let download: Download?
        }
        let name: String, version: Version, date: Day?, requires: String?, links: Links?
    }
    var seen: Set<String> = []
    return try JSONDecoder().decode([Entry].self, from: answer).compactMap { entry -> AppleVersion? in
        guard let download = entry.links?.download, download.url.shortHost == "download.developer.apple.com",
              // The last release candidate usually becomes the final version, and then they are the same file.
              seen.insert([entry.name, entry.version.number, entry.version.build].compactMap(\.self).joined(separator: " ")).inserted
        else { return nil }
        let stage = entry.version.release
        func numbered(_ name: String, _ number: Int?) -> String? { number.map { $0 > 1 ? "\(name) \($0)" : name } }
        let beta = numbered("beta", stage.beta) ?? numbered("Developer Preview", stage.dp)
        let candidate = numbered("Release Candidate", stage.rc) ?? numbered("GM seed", stage.gmSeed)
        // Some come in two sorts, such as "Xcode (Apple Silicon)".
        let words = entry.name.split(separator: " (", maxSplits: 1)
        let name: [String?] = [String(words[0]), entry.version.number, beta ?? candidate, words.count > 1 ? "(" + words[1] : nil]
        // This link leads there by way of a sign-in, if one is needed.
        var link = URLComponents(string: "https://developer.apple.com/services-account/download")!
        link.queryItems = [URLQueryItem(name: "path", value: download.url.path(percentEncoded: false))]
        return AppleVersion(
            name: name.compactMap(\.self).joined(separator: " "), build: entry.version.build ?? "",
            date: entry.date.flatMap {
                Calendar(identifier: .gregorian).date(from: DateComponents(year: $0.year, month: $0.month, day: $0.day))
            },
            stage: beta != nil ? .beta : candidate != nil ? .candidate : .final, neededMacOS: entry.requires.flatMap { $0.isEmpty ? nil : $0 }, isSigned: nil,
            file: FileList.File(path: download.url.lastPathComponent, link: link.url!, size: download.size)
        )
    }
}

func systemVersions(for device: AppleDevice, in answer: Data) throws -> [AppleVersion] {
    // Without any files, the list is missing.
    struct Device: Decodable { let firmwares: [Firmware]? }
    return try (JSONDecoder().decode(Device.self, from: answer).firmwares ?? [])
        // Some versions came out twice, with different builds.
        .sorted { "\($0.version) \($0.buildid)".compare("\($1.version) \($1.buildid)", options: .numeric) == .orderedDescending }
        .compactMap { file in
            guard let link = file.link else { return nil }
            return AppleVersion(
                name: device.system(file.version), build: file.buildid,
                date: try? Date(file.releasedate ?? "", strategy: .iso8601), stage: .final, neededMacOS: nil,
                isSigned: file.signed == true || device.alwaysNeedsSignature ? file.signed : nil,
                file: FileList.File(
                    path: link.lastPathComponent, link: link, size: file.filesize,
                    sha256: file.sha256sum.flatMap(sha256(from:))
                )
            )
        }
}

/// How ipsw.me describes a system file.
struct Firmware: Decodable {
    let version, buildid: String
    let url: URL
    let filesize: Int64?
    let sha256sum, releasedate: String?
    let signed: Bool?

    /// Where Apple has the file. Nil if the address isn't Apple's, or not secure. That leaves out only a few files
    /// that Apple has taken down anyway.
    var link: URL? {
        // The list still has old addresses for some files. Apple has the same ones on a second server, which is secure.
        let link = url.scheme == "http" && url.host() == "appldnld.apple.com"
            ? URL(string: "https://secure-appldnld.apple.com" + url.path())
            : url
        guard let link, link.scheme == "https",
              [".apple.com", ".cdn-apple.com"].contains(where: { link.shortHost.hasSuffix($0) })
        else { return nil }
        return link
    }

    /// Where to ask about a file with a name such as "iPhone17,1_27.3_24C60_Restore.ipsw". Some names say only
    /// "iPhone", and then nobody knows which one.
    static func address(for link: URL, at api: URL) -> URL? {
        guard let name = link.lastPathComponent
            .wholeMatch(of: /(UniversalMac|[A-Za-z]+[0-9]+,[0-9]+)[^_]*_[^_]+_([0-9A-Za-z]+)_Restore\.ipsw/)
        else { return nil }
        return api.appending(components: "ipsw", name.1 == "UniversalMac" ? "VirtualMac2,1" : String(name.1), String(name.2))
    }
}
