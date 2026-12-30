import Foundation

/// A website that downloads can start from.
public struct Site: Sendable, Identifiable, Equatable, Codable {
    /// Also names the site's own cookie store, so it must never change.
    public let id: UUID
    public internal(set) var name: String
    public internal(set) var homePage: URL
    /// Links to these hosts, and to hosts below them, belong to this site.
    var hosts: [String]
    /// The cookies a download needs. Nil passes on whatever the browser would send.
    let downloadCookies: Set<String>?
    /// With one of these cookies, someone is signed in. Nil if nobody knows, and empty if the site has no accounts.
    let signInCookies: Set<String>?
    let checksums: Checksums?
    let collections: Collections?
    /// What the app has a list of versions for, so that nobody has to look for them on the site.
    public let versions: Versions?

    /// Where a site publishes the SHA-256 of its files.
    enum Checksums: Codable, Equatable {
        /// In GitHub's list of the files in a release.
        case inRelease
        /// In the answer to a download link, before it leads on to the file. Hugging Face does this.
        case inRedirect
        /// In a description of the system file, as on ipsw.me.
        case byDevice(api: URL)
        /// Nowhere. Apple signs its files, which proves more.
        case signedInstead
        /// In a list of its pieces next to the file. Apple has one for each installer of macOS.
        case inPieces
    }

    /// Links that stand for several files, for someone to choose from.
    enum Collections: Codable, Equatable {
        /// Repositories with releases, as on GitHub.
        case releases(api: URL)
        /// Models, data sets and spaces, as on Hugging Face.
        case models
    }

    public enum Versions: Codable, Sendable {
        case xcode
        /// The systems of all devices.
        case devices
        /// The installers for macOS.
        case macOS
        /// The installers for several Linux systems.
        case linux
        case androidStudio
    }

    /// - Parameter name: Just the host stands for a site without a name of its own. It appears the way people write it.
    public init(id: UUID = UUID(), name: String, homePage: URL) {
        let host = homePage.shortHost
        self.init(id: id, name: name == host ? homePage.readableHost : name, homePage: homePage, hosts: [host])
    }

    init(
        id: UUID, name: String, homePage: URL, hosts: [String], downloadCookies: Set<String>? = nil,
        signInCookies: Set<String>? = nil, checksums: Checksums? = nil, collections: Collections? = nil,
        versions: Versions? = nil
    ) {
        self.id = id
        self.name = name
        self.homePage = homePage
        self.hosts = hosts
        self.downloadCookies = downloadCookies
        self.signInCookies = signInCookies
        self.checksums = checksums
        self.collections = collections
        self.versions = versions
    }

    /// The host that a link belongs to. Nil if the link is from elsewhere.
    func host(of link: URL) -> String? {
        let host = link.shortHost
        return hosts.filter { host == $0 || host.hasSuffix("." + $0) }.max { $0.count < $1.count }
    }

    /// Whether everything on it is signed by Apple.
    public var isApples: Bool {
        if case .signedInstead = checksums { true } else { false }
    }

    /// Whether signing in could help when a file is refused. Some sites only list files that are there for everyone.
    var hasAccounts: Bool { signInCookies != [] }

    /// Whether both start on the same page.
    func isSame(as other: Site) -> Bool {
        func path(of site: Site) -> [String] { site.homePage.pathComponents.filter { $0 != "/" } }
        return homePage.shortHost == other.homePage.shortHost && path(of: self) == path(of: other)
    }

    public static let builtIn = [appleDeveloper, gitHub, huggingFace, ipsw, macOS, linux, androidStudio]

    public static let appleDeveloper = Site(
        id: UUID(uuidString: "6B1C0A52-6D0C-4B0E-9B8D-0D6B3C7F2A11")!,
        name: "Apple Developer",
        homePage: URL(string: "https://developer.apple.com/download/all/")!,
        hosts: ["developer.apple.com", "devstreaming-cdn.apple.com"],
        // Downloads need only this one. The others would hand aria2 the whole Apple Account session.
        downloadCookies: ["ADCDownloadAuth"],
        // The one for downloads isn't among them. It stays for a while after Apple asks for a new sign-in.
        signInCookies: ["myacinfo"],
        checksums: .signedInstead,
        versions: .xcode
    )

    public static let gitHub = Site(
        id: UUID(uuidString: "0E5C8E0B-0B7B-4A53-8C43-5B8A1B6F6D21")!,
        name: "GitHub",
        homePage: URL(string: "https://github.com/search")!,
        hosts: ["github.com", "githubusercontent.com"],
        signInCookies: ["user_session"],
        checksums: .inRelease,
        collections: .releases(api: URL(string: "https://api.github.com")!)
    )

    public static let huggingFace = Site(
        id: UUID(uuidString: "B6A0D0C4-3F1E-4C0B-9A53-2E7D5A9C4F32")!,
        name: "Hugging Face",
        homePage: URL(string: "https://huggingface.co/models")!,
        hosts: ["huggingface.co", "hf.co"],
        signInCookies: ["token"],
        checksums: .inRedirect,
        collections: .models
    )

    /// Lists the system files of all Apple devices. The files themselves come from Apple.
    public static let ipsw = Site(
        id: UUID(uuidString: "4A1B7D3C-92E4-4F65-8D0B-7C25E1F6A9B8")!,
        name: "ipsw.me",
        homePage: URL(string: "https://ipsw.me/")!,
        hosts: ["ipsw.me"],
        signInCookies: [],
        checksums: .byDevice(api: URL(string: "https://api.ipsw.me/v4")!),
        versions: .devices
    )

    /// The installers that Software Update gets from Apple. Its page explains how to use them.
    public static let macOS = Site(
        id: UUID(uuidString: "8C2E6F10-5B7A-4D39-A1E4-3F90D7B25C6E")!,
        name: "macOS Installers",
        homePage: URL(string: "https://support.apple.com/102662")!,
        hosts: ["swcdn.apple.com"],
        signInCookies: [],
        checksums: .inPieces,
        versions: .macOS
    )

    /// The installers come from those who make each system. This page explains how to use them on a Mac.
    public static let linux = Site(
        id: UUID(uuidString: "6294E618-827B-453D-BD07-EDB477C81817")!,
        name: "Linux",
        homePage: URL(string: "https://docs.getutm.app/guides/guides/")!,
        hosts: ["docs.getutm.app"],
        signInCookies: [],
        versions: .linux
    )

    /// Its page has the same versions, behind Google's terms.
    public static let androidStudio = Site(
        id: UUID(uuidString: "CBFC5E62-B455-44DA-8070-FB3C6BC3428D")!,
        name: "Android Studio",
        homePage: URL(string: "https://developer.android.com/studio/archive")!,
        hosts: ["developer.android.com"],
        signInCookies: [],
        versions: .androidStudio
    )

    #if DEBUG
    /// Offers models the way Hugging Face does, wherever it is.
    public static func forTesting(at homePage: URL) -> Site {
        Site(
            id: UUID(uuidString: "2D3B1F7E-8C55-4F0A-A1C4-7E9D5B60C3F2")!, name: "Test Site", homePage: homePage,
            hosts: [homePage.shortHost], signInCookies: ["session"], collections: .models
        )
    }
    #endif
}

/// How many connections a host allows from one place, if it says so publicly.
public func publishedConnectionLimit(of host: String) -> Int? {
    // "Capped at 3 connections per-IP": https://dumps.wikimedia.org
    host == "dumps.wikimedia.org" ? 3 : nil
}

extension URL {
    /// The host in lower case and without "www.", or nothing if there is none. One with letters such as "ü" always has the
    /// form that begins with "xn--", whether someone has typed the link or copied it from a browser.
    public var shortHost: String {
        var host = host(percentEncoded: false) ?? ""
        if !host.allSatisfy(\.isASCII) { host = URL(string: "https://" + host)?.host(percentEncoded: false) ?? host }
        host = host.lowercased()
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// The same host the way people write it, such as "müller.de". With letters that look like Latin ones, it could pass for
    /// another site. So such a host stays as it is, unless it has no Latin letters at all.
    public var readableHost: String {
        let host = shortHost
        guard let readable = URLComponents(string: "https://" + host)?.host, !readable.isEmpty else { return host }
        let clear = #/
            (?: \p{Script=Latin} | \p{Script=Han} | \p{Script=Hiragana} | \p{Script=Katakana} | \p{Script=Hangul}
            | \p{Script=Arabic} | \p{Script=Hebrew} | \p{Script=Thai} | \p{Script=Devanagari} | [0-9.:ー-] )+
        /#
        return readable.wholeMatch(of: clear) != nil || !readable.contains(/[a-z]/) ? readable : host
    }
}
