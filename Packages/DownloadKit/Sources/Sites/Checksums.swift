import Foundation

/// The SHA-256 that someone published for a file.
public struct PublishedSHA256: Sendable, Equatable {
    public let value: String
    /// Whether the site keeps it together with the file. A list next to the file can be out of date.
    public let isCertain: Bool

    public init(_ value: String, isCertain: Bool) {
        self.value = value
        self.isCertain = isCertain
    }
}

extension SiteList {
    /// Looks for the checksum of a file. Nil if there is none, or if the site doesn't answer soon.
    public func publishedSHA256(of file: RemoteFile, on site: Site?) async -> PublishedSHA256? {
        if let site, site.checksums != nil {
            if let found = await listedSHA256(of: file, on: site) { return PublishedSHA256(found, isCertain: true) }
            // These sites have it for every file that is worth it.
            if site.checksums != .inRelease { return nil }
        }
        return await neighborSHA256(of: file).map { PublishedSHA256($0, isCertain: false) }
    }

    /// The checksum that the site itself has.
    private func listedSHA256(of file: RemoteFile, on site: Site) async -> String? {
        let jar = await CookieJar(site: site, store: store(for: site))
        let session = URLSession(cookies: jar.storage, timeout: 5)
        defer { session.invalidateAndCancel() }
        switch site.checksums {
        case .signedInstead, .inPieces, nil: return nil
        case .inRelease:
            guard let release = GitHubRelease(file.source), let (data, _) = try? await session.data(from: release.address)
            else { return nil }
            return release.sha256(in: data)
        case .inRedirect:
            // The page about a file doesn't say it.
            var request = URLRequest(url: fileLink(for: file.source, on: site))
            request.httpMethod = "HEAD"
            guard let (_, response) = try? await session.data(for: request, delegate: StopsAtChecksum()) else { return nil }
            return (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "X-Linked-Etag").flatMap(sha256(from:))
        case .byDevice(let api):
            guard let address = Firmware.address(for: file.link, at: api),
                  let (data, _) = try? await session.data(from: address)
            else { return nil }
            return (try? JSONDecoder().decode(Firmware.self, from: data))?.sha256sum.flatMap(sha256(from:))
        }
    }

    /// Many servers have a small file with the checksum right next to the big one.
    private func neighborSHA256(of file: RemoteFile) async -> String? {
        // A small one arrives in one piece, and isn't worth the questions.
        if let size = file.size, size < 1 << 20 { return nil }
        let session = URLSession(cookies: nil, timeout: 5)
        defer { session.invalidateAndCancel() }
        return await withTaskGroup { group in
            for place in checksumPlaces(for: [file.source, file.link]) {
                group.addTask { () -> String? in
                    // Some servers have an answer to everything, such as the big file itself.
                    guard let (bytes, response) = try? await session.bytes(from: place.address), response.isGood,
                          response.mimeType != "text/html", response.expectedContentLength <= 1 << 20
                    else { return nil }
                    var data = Data()
                    do {
                        for try await byte in bytes {
                            data.append(byte)
                            if data.count > 1 << 20 { return nil }
                        }
                    } catch { return nil }
                    return sha256(of: place.name, in: String(decoding: data, as: UTF8.self))
                }
            }
            for await found in group where found != nil {
                group.cancelAll()
                return found
            }
            return nil
        }
    }
}

/// Where the checksum of a file could be, if it is next to one of these links.
func checksumPlaces(for links: [URL]) -> [(address: URL, name: String)] {
    var places: [(address: URL, name: String)] = []
    for link in links where link.query() == nil && !link.pathExtension.isEmpty && !link.hasDirectoryPath {
        let name = link.lastPathComponent
        let folder = link.deletingLastPathComponent()
        for address in [folder.appending(component: name + ".sha256"), folder.appending(component: "SHA256SUMS")]
        where !places.contains(where: { $0.address == address }) {
            places.append((address, name))
        }
    }
    return places
}

/// Finds a file in a list of checksums, in any of the usual forms:
///
///     9f86d0…  name.iso
///     9f86d0… *folder/name.iso
///     SHA256 (name.iso) = 9f86d0…
///
/// A line with nothing but the checksum counts as well. A checksum for another name doesn't. Files in several folders can have
/// the same name, so with a folder in front, it only counts if there is no other.
func sha256(of name: String, in list: String) -> String? {
    var others: Set<String> = []
    for line in list.split(whereSeparator: \.isNewline) {
        guard let match = line.firstMatch(of: /\b[0-9a-fA-F]{64}\b/) else { continue }
        let hash = match.0.lowercased()
        let rest = (line[..<match.range.lowerBound] + line[match.range.upperBound...]).trimmingCharacters(in: .whitespaces)
        if rest.contains("(\(name))") { return hash }
        let listed = rest.hasPrefix("*") ? String(rest.dropFirst()) : rest
        if listed == name || listed == "./" + name { return hash }
        if rest.isEmpty || listed.hasSuffix("/" + name) { others.insert(hash) }
    }
    return others.count == 1 ? others.first : nil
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

/// Lets a session follow a site to the new place of something, such as a model with another name by now. It stops at the answer
/// with the checksum, which leads on to the file itself.
private final class StopsAtChecksum: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        let hasChecksum = response.value(forHTTPHeaderField: "X-Linked-Etag") != nil
        return hasChecksum || request.url?.host() != response.url?.host() ? nil : request
    }
}

extension URLSession {
    /// - Parameter cookies: Nil to neither send nor keep any.
    convenience init(cookies: HTTPCookieStorage?, timeout: TimeInterval) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = cookies
        configuration.timeoutIntervalForRequest = timeout
        self.init(configuration: configuration)
    }
}
