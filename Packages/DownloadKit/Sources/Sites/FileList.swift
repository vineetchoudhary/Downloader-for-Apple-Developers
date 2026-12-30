import Foundation

/// The files behind one link, such as those of a model or a release, for someone to choose from.
public struct FileList: Sendable, Equatable {
    public struct File: Sendable, Equatable, Identifiable, Codable {
        /// The name, after any folders it belongs in, such as "onnx/model.onnx".
        public let path: String
        public let link: URL
        /// Nil if the site doesn't say.
        public let size: Int64?
        /// Nil if the site doesn't publish it.
        public let sha256: String?
        public var id: URL { link }

        public init(path: String, link: URL, size: Int64? = nil, sha256: String? = nil) {
            self.path = path
            self.link = link
            self.size = size
            self.sha256 = sha256
        }
    }

    /// A folder that has too many files to list them all right away. Only cloud storage has such folders.
    public struct Folder: Sendable, Equatable, Identifiable {
        /// Its name, after any folders that it is in, such as "2026/001".
        public let path: String
        let link: URL
        public var id: URL { link }
    }

    /// What they are, such as "aria2/aria2".
    public let title: String
    /// Which version of it, if there are several.
    public let version: String?
    /// The name of a folder for them. Files that need each other should stay together.
    public let folder: String?
    public let files: [File]
    /// Folders to look into. Their files aren't among the others.
    public let folders: [Folder]
    /// Whether there are so many that some were left out.
    public let hasMore: Bool

    public init(
        title: String, version: String? = nil, folder: String? = nil, files: [File], folders: [Folder] = [], hasMore: Bool = false
    ) {
        self.title = title
        self.version = version
        self.folder = folder
        self.files = files
        self.folders = folders
        self.hasMore = hasMore
    }
}

extension SiteList {
    /// The files behind a link to a whole model or release. Nil if it leads to something else, or if the site
    /// doesn't answer.
    func fileList(behind link: URL, on site: Site) async -> FileList? {
        switch site.collections {
        case .releases(let api): await ReleasePage(link)?.fileList(from: api)
        case .models:
            // Some are only for people who are signed in.
            await ModelPage(link)?.fileList(cookies: CookieJar(site: site, store: store(for: site)).storage)
        case nil: nil
        }
    }

    /// The file itself, for a link to the page that a site has about it.
    func fileLink(for link: URL, on site: Site) -> URL {
        let part = switch site.collections {
        case .releases: "raw"
        case .models: "resolve"
        case nil: ""
        }
        guard !part.isEmpty, var address = URLComponents(url: link, resolvingAgainstBaseURL: false),
              let page = address.percentEncodedPath.firstRange(of: "/blob/")
        else { return link }
        address.percentEncodedPath.replaceSubrange(page, with: "/\(part)/")
        return address.url ?? link
    }
}

/// A release on GitHub, or the latest one of a repository.
struct ReleasePage: Equatable {
    let owner: String
    let repository: String
    /// Nil for the latest.
    let tag: String?

    /// Links look like /owner/repository, with /releases, /releases/latest or /releases/tag/1.0 after it.
    init?(_ link: URL) {
        let parts = link.pathComponents.filter { $0 != "/" }
        guard link.shortHost != "api.github.com", parts.count >= 2 else { return nil }
        owner = parts[0]
        repository = parts[1].hasSuffix(".git") ? String(parts[1].dropLast(4)) : parts[1]
        switch Array(parts[2...]) {
        case [], ["releases"], ["releases", "latest"]: tag = nil
        case let rest where rest.count >= 3 && rest[0] == "releases" && rest[1] == "tag":
            tag = rest[2...].joined(separator: "/")
        default: return nil
        }
    }

    func address(at api: URL) -> URL {
        api.appending(components: "repos", owner, repository, "releases")
            .appending(path: tag.map { "tags/" + $0 } ?? "latest")
    }

    fileprivate func fileList(from api: URL) async -> FileList? {
        guard let (data, response) = try? await URLSession.shared.data(from: address(at: api)), response.isGood
        else { return nil }
        return fileList(in: data)
    }

    func fileList(in answer: Data) -> FileList? {
        struct Release: Decodable {
            struct Asset: Decodable {
                let name: String, size: Int64, digest: String?, browser_download_url: URL
            }
            let tag_name: String
            let assets: [Asset]
        }
        guard let release = try? JSONDecoder().decode(Release.self, from: answer) else { return nil }
        let source = URL(string: "https://github.com")!
            .appending(components: owner, repository, "archive", "refs", "tags").appending(path: release.tag_name)
        let files = release.assets.map {
            FileList.File(
                path: $0.name, link: $0.browser_download_url, size: $0.size,
                sha256: $0.digest.flatMap { $0.hasPrefix("sha256:") ? sha256(from: String($0.dropFirst(7))) : nil }
            )
        } + ["zip", "tar.gz"].map { ending in
            // GitHub makes these when someone asks for them, so nobody knows how big they are.
            FileList.File(
                path: "\(repository)-\(release.tag_name.replacing("/", with: "-")) source code.\(ending)",
                link: source.appendingPathExtension(ending)
            )
        }
        return FileList(title: "\(owner)/\(repository)", version: release.tag_name, files: files)
    }
}

/// A model, data set or space on Hugging Face, or a folder in one.
struct ModelPage: Equatable {
    private let origin: URL
    /// "models", "datasets" or "spaces".
    let kind: String
    /// Such as "openai/whisper-large-v3".
    let name: String
    let revision: String
    /// Empty for all of it.
    let folder: String

    /// Links look like /owner/name, with /tree/main/folder after it, or with /datasets before it.
    init?(_ link: URL) {
        guard let origin = URL(string: "/", relativeTo: link)?.absoluteURL else { return nil }
        self.origin = origin
        var parts = link.pathComponents.filter { $0 != "/" }
        kind = parts.first.map { ["datasets", "spaces"].contains($0) } == true ? parts.removeFirst() : "models"
        guard parts.count >= 2 else { return nil }
        name = parts[0] + "/" + parts[1]
        switch Array(parts[2...]) {
        case []: (revision, folder) = ("main", "")
        case let rest where rest.count >= 2 && rest[0] == "tree":
            (revision, folder) = (rest[1], rest[2...].joined(separator: "/"))
        default: return nil
        }
    }

    var address: URL {
        var address = origin.appending(path: "api/\(kind)/\(name)/tree").appending(component: revision)
        if !folder.isEmpty { address.append(path: folder) }
        return address.appending(queryItems: [URLQueryItem(name: "recursive", value: "true")])
    }

    func link(to path: String) -> URL {
        origin.appending(path: kind == "models" ? name : "\(kind)/\(name)").appending(path: "resolve")
            .appending(component: revision).appending(path: path)
    }

    /// Data sets can have millions of files. Nobody picks from more than this.
    private static let pageLimit = 10

    fileprivate func fileList(cookies: HTTPCookieStorage) async -> FileList? {
        let session = URLSession(cookies: cookies, timeout: 20)
        defer { session.invalidateAndCancel() }
        var files: [FileList.File] = []
        var next: URL? = address
        for _ in 0..<Self.pageLimit {
            guard let page = next else { break }
            guard let (data, response) = try? await session.data(from: page), response.isGood,
                  let more = self.files(in: data)
            else { return nil }
            files += more
            // <https://…>; rel="next"
            next = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Link")
                .flatMap { $0.firstMatch(of: /<([^>]+)>;\s*rel="next"/) }.flatMap { URL(string: String($0.1)) }
        }
        let folder = String(name.split(separator: "/")[1])
        return files.isEmpty ? nil : FileList(title: name, folder: folder, files: files, hasMore: next != nil)
    }

    func files(in answer: Data) -> [FileList.File]? {
        struct Entry: Decodable {
            struct LargeFile: Decodable { let oid: String }
            let type: String, path: String, size: Int64?, lfs: LargeFile?
        }
        guard let entries = try? JSONDecoder().decode([Entry].self, from: answer) else { return nil }
        return entries.filter { $0.type == "file" }.map {
            // Small files have a hash of another kind.
            FileList.File(path: $0.path, link: link(to: $0.path), size: $0.size, sha256: $0.lfs.flatMap { sha256(from: $0.oid) })
        }
    }
}

/// Picks out the links on a web page that lead to files.
///
/// - Parameter links: The links, and whether the page itself says that each one is a download.
func files(among links: [(link: URL, isDownload: Bool)]) -> [FileList.File] {
    var seen: Set<URL> = []
    return links.compactMap { link, isDownload in
        guard ["http", "https"].contains(link.scheme), isDownload || link.looksLikeFile else { return nil }
        var address = URLComponents(url: link, resolvingAgainstBaseURL: true)
        address?.fragment = nil
        guard let link = address?.url, seen.insert(link).inserted else { return nil }
        return FileList.File(path: link.lastPathComponent, link: link)
    }
}

extension URL {
    /// Whether the last part has the ending of a file, and not of a web page.
    fileprivate var looksLikeFile: Bool {
        let ending = pathExtension.lowercased()
        let pages: Set = ["html", "htm", "xhtml", "shtml", "php", "asp", "aspx", "jsp", "jspx", "do", "action", "cgi", "cfm"]
        return (1...8).contains(ending.count) && !pages.contains(ending) && ending.contains(where: \.isLetter)
            && ending.allSatisfy { $0.isLetter || $0.isNumber }
    }
}

extension URLResponse {
    var isGood: Bool { (self as? HTTPURLResponse).map { (200..<300).contains($0.statusCode) } ?? false }
}
