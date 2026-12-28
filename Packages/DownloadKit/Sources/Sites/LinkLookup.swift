import Foundation

/// What a link leads to.
public enum LinkTarget: Sendable, Equatable {
    case file(RemoteFile)
    case webPage
    /// The site first wants to know who is asking.
    case signIn
}

public enum LinkProblem: LocalizedError, Equatable {
    case refused
    case notFound
    case siteError(Int)

    public var errorDescription: String? {
        switch self {
        case .refused: "The site refused access. The link may have expired."
        case .notFound: "The site doesn't have this file, or shows it only to people who are signed in."
        case .siteError(let status): "The site isn't working right now (error \(status)). Try again later."
        }
    }
}

extension SiteList {
    /// Follows a link to see what it leads to, without downloading it.
    ///
    /// aria2 would save whatever comes back, even a sign-in page. It would also send its cookies along
    /// to every other host on the way.
    public func lookUp(_ link: URL, referer: String? = nil, as site: Site? = nil) async throws -> LinkTarget {
        let jar = await CookieJar(site: site, store: site.map(store(for:)))
        let session = URLSession(cookies: jar.storage, timeout: 20)
        defer { session.invalidateAndCancel() }

        var request = URLRequest(url: link)
        request.setValue(SiteBrowser.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(referer, forHTTPHeaderField: "Referer")
        // Otherwise the size could be that of a compressed copy.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        // Signed links often refuse HEAD, so this asks for the file and hangs up after the headers.
        let (_, response) = try await session.bytes(for: request)

        let page = response.url ?? link
        let isWebPage = ["text/html", "application/xhtml+xml"].contains(response.mimeType) && !response.isAttachment
        switch (response as? HTTPURLResponse)?.statusCode ?? 200 {
        case 200..<300: break
        case 401: return .signIn
        // File servers answer in XML or nothing at all, and there is no signing in to those.
        case 403: if site != nil || isWebPage { return .signIn } else { throw LinkProblem.refused }
        case 404, 410: throw LinkProblem.notFound
        case let status: throw LinkProblem.siteError(status)
        }
        if isWebPage { return page != link && page.looksLikeSignIn ? .signIn : .webPage }
        return .file(RemoteFile(response, at: page, from: link, headers: jar.headers(for: page, referer: referer)))
    }

    /// The SHA-256 that a site lists for a file. Nil if it doesn't, or doesn't answer soon.
    public func publishedSHA256(of link: URL, on site: Site?) async -> String? {
        guard let site, let checksums = site.checksums else { return nil }
        let jar = await CookieJar(site: site, store: store(for: site))
        let session = URLSession(cookies: jar.storage, timeout: 5)
        defer { session.invalidateAndCancel() }
        switch checksums {
        case .inRelease:
            guard let release = GitHubRelease(link), let (data, _) = try? await session.data(from: release.address)
            else { return nil }
            return release.sha256(in: data)
        case .inRedirect:
            var request = URLRequest(url: link)
            request.httpMethod = "HEAD"
            guard let (_, response) = try? await session.data(for: request, delegate: StaysPut()) else { return nil }
            return (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "X-Linked-Etag").flatMap(sha256(from:))
        }
    }
}

/// The release that a GitHub download link points into.
struct GitHubRelease {
    let address: URL
    private let fileName: String

    /// Links look like /owner/repository/releases/download/tag/file, or with latest/download in place of download/tag.
    init?(_ link: URL) {
        let parts = link.pathComponents
        guard link.shortHost == "github.com", parts.count >= 7, parts[3] == "releases" else { return nil }
        let isLatest = parts[4] == "latest" && parts[5] == "download" && parts.count == 7
        guard isLatest || parts[4] == "download" else { return nil }
        fileName = parts.last!
        address = URL(string: "https://api.github.com/repos")!
            .appending(components: parts[1], parts[2], "releases")
            .appending(path: isLatest ? "latest" : "tags/" + parts[5..<(parts.count - 1)].joined(separator: "/"))
    }

    func sha256(in answer: Data) -> String? {
        struct Release: Decodable {
            struct Asset: Decodable { let name: String, digest: String? }
            let assets: [Asset]
        }
        let assets = (try? JSONDecoder().decode(Release.self, from: answer))?.assets ?? []
        guard let digest = assets.first(where: { $0.name == fileName })?.digest, digest.hasPrefix("sha256:")
        else { return nil }
        return Sites.sha256(from: String(digest.dropFirst("sha256:".count)))
    }
}

/// Takes a hash out of its quotes. Small files on Hugging Face have a shorter one of another kind.
func sha256(from text: String) -> String? {
    let hash = text.trimmingCharacters(in: ["\""]).lowercased()
    return hash.count == 64 && hash.allSatisfy(\.isHexDigit) ? hash : nil
}

/// Doesn't let a session follow redirects.
private final class StaysPut: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}

extension URLSession {
    fileprivate convenience init(cookies: HTTPCookieStorage, timeout: TimeInterval) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = cookies
        configuration.timeoutIntervalForRequest = timeout
        self.init(configuration: configuration)
    }
}

extension URL {
    fileprivate var looksLikeSignIn: Bool {
        let address = (shortHost + path()).lowercased()
        return ["login", "log-in", "signin", "sign-in", "sign_in", "auth", "sso"].contains { address.contains($0) }
    }
}

/// The web links in some text, such as what was pasted.
public func webLinks(in text: String) -> [URL] {
    let detector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    let links = detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match -> URL? in
        guard let link = match.url, ["http", "https"].contains(link.scheme), let range = Range(match.range, in: text)
        else { return nil }
        // Without a scheme in the text, the detector picks http.
        if text[range].lowercased().hasPrefix("http") { return link }
        return URL(string: "https://" + text[range]) ?? link
    }
    return links.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
}
