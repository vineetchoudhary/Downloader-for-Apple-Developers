import Foundation

/// A website that downloads can start from.
public struct Site: Sendable, Identifiable, Equatable, Codable {
    /// Also names the site's own cookie store, so it must never change.
    public let id: UUID
    public let name: String
    public let homePage: URL
    /// Links to these hosts, and to hosts below them, belong to this site.
    let hosts: [String]
    /// The cookies a download needs. Nil passes on whatever the browser would send.
    let downloadCookies: Set<String>?
    let checksums: Checksums?

    /// Where a site publishes the SHA-256 of its files.
    enum Checksums: Codable {
        /// In GitHub's list of the files in a release.
        case inRelease
        /// In the answer to a download link, before it leads on to the file. Hugging Face does this.
        case inRedirect
    }

    public init(id: UUID = UUID(), name: String, homePage: URL) {
        self.init(id: id, name: name, homePage: homePage, hosts: [homePage.shortHost])
    }

    init(
        id: UUID, name: String, homePage: URL, hosts: [String], downloadCookies: Set<String>? = nil,
        checksums: Checksums? = nil
    ) {
        self.id = id
        self.name = name
        self.homePage = homePage
        self.hosts = hosts
        self.downloadCookies = downloadCookies
        self.checksums = checksums
    }

    func owns(_ link: URL) -> Bool {
        hosts.contains { link.shortHost == $0 || link.shortHost.hasSuffix("." + $0) }
    }

    public static let builtIn = [appleDeveloper, gitHub, huggingFace]

    public static let appleDeveloper = Site(
        id: UUID(uuidString: "6B1C0A52-6D0C-4B0E-9B8D-0D6B3C7F2A11")!,
        name: "Apple Developer",
        homePage: URL(string: "https://developer.apple.com/download/all/")!,
        hosts: ["developer.apple.com", "devstreaming-cdn.apple.com"],
        // Downloads need only this one. The others would hand aria2 the whole Apple Account session.
        downloadCookies: ["ADCDownloadAuth"]
    )

    public static let gitHub = Site(
        id: UUID(uuidString: "0E5C8E0B-0B7B-4A53-8C43-5B8A1B6F6D21")!,
        name: "GitHub",
        homePage: URL(string: "https://github.com/search")!,
        hosts: ["github.com", "githubusercontent.com"],
        checksums: .inRelease
    )

    public static let huggingFace = Site(
        id: UUID(uuidString: "B6A0D0C4-3F1E-4C0B-9A53-2E7D5A9C4F32")!,
        name: "Hugging Face",
        homePage: URL(string: "https://huggingface.co/models")!,
        hosts: ["huggingface.co", "hf.co"],
        checksums: .inRedirect
    )
}

extension URL {
    /// The host in lower case and without "www.", or nothing if there is none.
    public var shortHost: String {
        let host = host()?.lowercased() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
