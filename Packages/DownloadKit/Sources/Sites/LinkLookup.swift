import Foundation

/// What a link leads to.
public enum LinkTarget: Sendable, Equatable {
    case file(RemoteFile)
    /// A whole model or release, or a folder in cloud storage. Someone has to say which of its files.
    case files(FileList)
    case webPage
    /// The site first wants to know who is asking.
    case signIn
}

public enum LinkProblem: LocalizedError, Equatable {
    case refused
    case notFound
    /// Hugging Face has files that it doesn't send to anyone else's programs.
    case tooBig
    case notAFile
    case needsSignIn
    /// Google's sign-in refuses to work inside other apps.
    case onlyInBrowser
    /// Google Drive says no to everyone, and gives the reason only in someone's own language.
    case heldBackByDrive
    /// Cloud storage can give out its files, but keep to itself which ones there are.
    case notListed
    case siteError(Int)

    public var errorDescription: String? {
        switch self {
        case .refused: "The site refused access. The file may be gone, or the link may have expired."
        case .notFound: "The site doesn't have this file, or shows it only to people who are signed in."
        case .tooBig: "Hugging Face gives out files over 50 GB only through its own command, hf."
        case .notAFile: "This link doesn't lead straight to a file."
        case .needsSignIn: "The site first wants you to sign in."
        case .onlyInBrowser: "Only some people can get this file, and Google doesn't let them sign in here. Use your browser for it."
        case .heldBackByDrive:
            "Google Drive doesn't give out this file right now. Too many people may have downloaded it, or its owner doesn't allow it."
        case .notListed: "This cloud storage doesn't show everyone what is in it. The link to a single file may still work."
        case .siteError(let status): "The site isn't working right now (error \(status)). Try again later."
        }
    }
}

extension SiteList {
    /// Follows a link to see what it leads to, without downloading it.
    ///
    /// aria2 would save whatever comes back, even a sign-in page. It would also send its cookies along
    /// to every other host on the way.
    ///
    /// - Parameter size: How big the file should be, if that is known from a list.
    public func lookUp(_ link: URL, referer: String? = nil, as site: Site? = nil, size: Int64? = nil) async throws -> LinkTarget {
        if let site, let list = await fileList(behind: link, on: site) { return .files(list) }
        if let place = bucketLink(link) { return try await lookUp(place, behind: link, referer: referer, as: site, size: size) }
        // Google Drive and Dropbox put a page around each file. If the file isn't there, it may be locked or gone, or
        // the link is for a folder. That page says more about it.
        if let file = sharedFile(link), file != link {
            do {
                let target = try await follow(file, from: link, referer: referer, as: site, size: size)
                if case .file = target { return target }
            } catch LinkProblem.refused, LinkProblem.notFound {}
        }
        return try await follow(site.map { fileLink(for: link, on: $0) } ?? link, from: link, referer: referer, as: site, size: size)
    }

    /// Links to a file and to a folder in cloud storage often look the same. So this first asks for a file.
    private func lookUp(
        _ place: BucketLink, behind link: URL, referer: String?, as site: Site?, size: Int64?
    ) async throws -> LinkTarget {
        var place = place, address = place.address(for: link), problem: LinkProblem?
        while !place.isFolder, problem == nil {
            do {
                return try await follow(address, from: link, referer: referer, as: site, size: size)
            } catch let error as LinkProblem {
                // Some regions have to be asked at an address of their own.
                if case .siteError(300..<500) = error, await place.findRegion() {
                    address = place.link(to: place.key)
                } else if [.refused, .notFound].contains(error) {
                    problem = error
                } else {
                    throw error
                }
            }
        }
        let canBePage = problem == nil && link.lastPathComponent == "index.html"
        do {
            let list = try await place.fileList()
            if !list.files.isEmpty || !list.folders.isEmpty { return .files(list) }
        } catch LinkProblem.notListed where canBePage {
        } catch where problem != nil {}
        // Then it is a web page like any other. What comes after "#" can also be a place on it, and not a folder.
        if canBePage { return try await follow(link, from: link, referer: referer, as: site, size: size) }
        if problem == .refused, link.isGoogleCloudPage { throw LinkProblem.onlyInBrowser }
        throw problem ?? .notFound
    }

    /// - Parameter link: What was pasted or clicked. The address can be another one that leads to the same file.
    private func follow(_ address: URL, from link: URL, referer: String?, as site: Site?, size: Int64?) async throws -> LinkTarget {
        let jar = await CookieJar(site: site, store: site.map(store(for:)))
        let session = URLSession(cookies: jar.storage, timeout: 20)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: address)
        request.setValue(SiteBrowser.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        // Otherwise the size could be that of a compressed copy.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        // Signed links often refuse HEAD, so this asks for the file and hangs up after the headers.
        let (_, response) = try await session.bytes(for: request)

        let page = response.url ?? address
        if page.isGoogleSignIn { throw LinkProblem.onlyInBrowser }
        let isWebPage = response.isWebPage
        switch (response as? HTTPURLResponse)?.statusCode ?? 200 {
        case 200..<300: break
        case 401: if page.isOnGoogleDrive { throw LinkProblem.onlyInBrowser } else { return .signIn }
        // File servers answer in XML or nothing at all, and there is no signing in to those.
        case 403: if site?.hasAccounts ?? isWebPage { return .signIn } else { throw LinkProblem.refused }
        case 404, 410: throw LinkProblem.notFound
        // That's all it says about a file that is too big for its servers.
        case 400 where site?.collections == .models && (size ?? .max) > 50_000_000_000: throw LinkProblem.tooBig
        case let status: throw LinkProblem.siteError(status)
        }
        if isWebPage, page.isDriveFile { throw LinkProblem.heldBackByDrive }
        if isWebPage { return page != address && page.looksLikeSignIn ? .signIn : .webPage }
        return .file(RemoteFile(response, at: page, from: link, headers: jar.headers(for: page, referer: referer)))
    }

    /// Whether a page is there right now. One that first wants to know who is asking counts, too.
    public func canOpen(_ page: URL) async -> Bool {
        let session = URLSession(cookies: nil, timeout: 5)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: page)
        request.setValue(SiteBrowser.userAgent, forHTTPHeaderField: "User-Agent")
        guard let status = (try? await session.bytes(for: request))?.1 as? HTTPURLResponse else { return false }
        return status.statusCode < 400 || [401, 403].contains(status.statusCode)
    }

    /// Whether a file that the browser found can be fetched a second time. Some links work only once.
    func canFetchAgain(_ file: RemoteFile) async -> Bool {
        let session = URLSession(cookies: nil, timeout: 10)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: file.link)
        for (name, value) in file.headers { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        // A page that asks for a sign-in doesn't always say how big it is, so it could pass for the file.
        guard let (_, response) = try? await session.bytes(for: request), response.isGood, !response.isWebPage else { return false }
        return file.isSame(as: RemoteFile(response, at: response.url ?? file.link, from: file.source, headers: [:]))
    }
}

extension URL {
    /// Whether people sign in at this address, going by the words in it. "Lessons" and "authors" only have a part of one.
    var looksLikeSignIn: Bool {
        if shortHost.hasPrefix("accounts.") { return true }
        let places = shortHost.split(separator: ".") + path(percentEncoded: false).split(separator: "/")
        return places.contains { place in
            // "ServiceLogin" has two words, and so do "sign-in" and "log_in".
            let words = place.matches(of: /[A-Z]+(?![a-z])|[A-Z]?[a-z]+/).map { $0.0.lowercased() }
            return zip(words, words.dropFirst()).contains { ["login", "logon", "signin", "signon"].contains($0 + $1) }
                || words.contains { word in
                    signInWords.contains(word) || ["login", "logon", "sso", "oauth"].contains(where: word.hasPrefix)
                        || ["login", "logon", "signin", "signon", "auth"].contains(where: word.hasSuffix)
                }
        }
    }

    /// The same link with another scheme.
    fileprivate func with(scheme: String) -> URL? {
        if self.scheme == scheme { return self }
        var parts = URLComponents(url: self, resolvingAgainstBaseURL: true)
        parts?.scheme = scheme
        return parts?.url
    }

    /// The same link with its scheme in lower case, because phones like to write "Https". Nil if it isn't for the web.
    fileprivate var webAddress: URL? {
        guard let scheme = scheme?.lowercased(), ["http", "https"].contains(scheme) else { return nil }
        return with(scheme: scheme)
    }
}

/// More words that sites have in the addresses of pages for signing in.
private let signInWords: Set = [
    "saml", "openid", "authn", "authenticate", "authentication", "authorize", "authorise", "unauthorized", "unauthorised",
]

/// The web address behind a link that isn't text, for example one that was dropped. Nil if it isn't one.
public func webLink(from link: URL) -> URL? {
    guard let address = link.webAddress else { return bucketLink(from: link) }
    return address.shortHost.isEmpty ? nil : address
}

/// The web links in some text, such as what was pasted. Links to cloud storage are among them, as web addresses.
public func webLinks(in text: String) -> [URL] {
    let detector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    let found = detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
    let links = found.compactMap { match -> (range: Range<String.Index>, link: URL)? in
        guard var range = Range(match.range, in: text) else { return nil }
        // In "__https://example.com__", the detector doesn't see where the link begins.
        let scheme = text[..<range.lowerBound].suffix(8).firstRange(of: /https?:\/\/\z/.ignoresCase())
        if let scheme { range = scheme.lowerBound..<range.upperBound }
        let part = withoutMarks(text[range], after: text[..<range.lowerBound])
        // If that isn't what the detector has found, it has to look again.
        let place = NSRange(part.startIndex..<part.endIndex, in: text)
        guard let match = place == match.range ? match : detector.firstMatch(in: text, range: place),
              let range = Range(match.range, in: text), let link = match.url?.webAddress
        else { return nil }
        // Without a scheme in the text, the detector picks one by itself.
        let hasScheme = text[range].prefixMatch(of: /https?:/.ignoresCase()) != nil
        return (range, hasScheme ? link : link.with(scheme: "https") ?? link)
    }
    let all = (links + bucketLinks(in: text)).sorted { $0.range.lowerBound < $1.range.lowerBound }
    // One can be inside of another: a bucket can have a name like a website, and a web address can have a cloud link in
    // it. The one that begins first is the whole link.
    let whole = all.reduce(into: [all.first].compactMap(\.self)) { if !$0.last!.range.overlaps($1.range) { $0.append($1) } }
    var seen: Set<URL> = []
    return whole.map(\.link).filter { seen.insert($0).inserted }
}

/// Leaves out signs around a link that pass for a part of it, as in `link`, **link**, |link| or «link».
///
/// - Parameter before: The text in front of the link.
func withoutMarks(_ link: Substring, after before: Substring) -> Substring {
    var link = link
    // What is between two of these is the whole link.
    if let mark = before.last, "`|".contains(mark), let end = link.firstIndex(of: mark) { link = link[..<end] }
    // An address can end with one of the others. So they only count if they are in front of it, too.
    let marks = before.reversed().prefix { "*_~`|".contains($0) }
    while let last = link.last, "`|:".contains(last) || marks.contains(last) || link.endsInText { link.removeLast() }
    return link
}

extension Substring {
    /// Whether the last sign belongs to the text around a link: the end of quotes, or a bracket that was opened before.
    var endsInText: Bool {
        guard let last else { return false }
        let brackets: [Character: Character] = [
            ")": "(", "]": "[", "}": "{", "）": "（", "】": "【", "」": "「", "』": "『", "》": "《", "〉": "〈",
        ]
        if let open = brackets[last] { return count { $0 == open } < count { $0 == last } }
        return !last.isASCII && last.isPunctuation
    }
}
