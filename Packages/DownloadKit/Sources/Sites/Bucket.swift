import Foundation

/// A link to a file or a folder in public cloud storage. Amazon S3 and Google Cloud call the place for files a bucket.
struct BucketLink: Equatable {
    enum Service: Equatable {
        /// Nil if the link doesn't say in which region of the world the bucket is.
        case amazon(region: String?)
        case google
        /// Only tests have one.
        case other(URL)
    }

    private(set) var service: Service
    let bucket: String
    /// The whole name of a file, or how the names of all files in a folder begin. Empty for the whole bucket.
    let key: String
    /// Whether it can't be for a file. Without a "/" at the end, only the service knows.
    let isFolder: Bool

    init(service: Service, bucket: String, key: String) {
        self.init(service: service, bucket: bucket, key: key, isFolder: key.isEmpty || key.hasSuffix("/"))
    }

    private init(service: Service, bucket: String, key: String, isFolder: Bool) {
        self.service = service
        self.bucket = bucket
        self.key = key
        self.isFolder = isFolder
    }

    /// Nil if the link is for something else, or if it is good for one file only.
    init?(_ link: URL) {
        guard ["http", "https"].contains(link.scheme), let host = link.host()?.lowercased() else { return nil }
        var path = link.path(percentEncoded: false).dropFirst()
        /// Takes the first part off the path.
        func next() -> String {
            let part = path.prefix { $0 != "/" }
            path = path.dropFirst(part.count + 1)
            return String(part)
        }

        let service: Service, bucket: String
        /// Google's own page for looking around, and there the one for a single file.
        var isConsole = false, isDetails = false
        let amazon = /(?:(.+)\.)?s3(?:[.-]dualstack)?(?:[.-]([a-z]{2}(?:-[a-z]+)+-[0-9]+))?\.amazonaws\.com/
        if let match = host.wholeMatch(of: amazon) {
            service = .amazon(region: match.2.map(String.init))
            bucket = match.1.map(String.init) ?? next()
        } else if ["storage.googleapis.com", "commondatastorage.googleapis.com", "storage.cloud.google.com"].contains(host) {
            // Programs have an address of their own there, which looks alike.
            if path.contains(/^(download\/|upload\/)?storage\/v1\//) { return nil }
            service = .google
            bucket = next()
        } else if host.hasSuffix(".storage.googleapis.com") {
            service = .google
            bucket = String(host.dropLast(".storage.googleapis.com".count))
        } else if host == "console.cloud.google.com", next() == "storage", next() == "browser" {
            path = path.prefix(upTo: path.firstRange(of: ";tab=")?.lowerBound ?? path.endIndex)
            isConsole = true
            isDetails = path.hasPrefix("_details/")
            if isDetails { _ = next() }
            service = .google
            bucket = next()
        } else {
            return nil
        }
        guard bucket.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9._-]{2,221}/) != nil else { return nil }

        let key = String(path), query = URLComponents(url: link, resolvingAgainstBaseURL: true)?.queryItems ?? []
        if isConsole {
            self.init(service: service, bucket: bucket, key: key, isFolder: !isDetails)
        } else if query.contains(where: { $0.name.lowercased().hasSuffix("signature") }) {
            // It was made for exactly this address.
            return nil
        } else if ["", "index.html"].contains(key) {
            // Many public buckets have a page to look around. What comes after "#" or "?prefix=" is the open folder.
            let folder = link.fragment(percentEncoded: false) ?? query.first { $0.name == "prefix" }?.value ?? ""
            self.init(service: service, bucket: bucket, key: String(folder.trimmingPrefix("/")), isFolder: true)
        } else {
            // Whatever else is in the address, such as a version, belongs to a file.
            guard query.isEmpty else { return nil }
            self.init(service: service, bucket: bucket, key: key)
        }
    }

    // MARK: Addresses

    /// All files in the bucket are below this address.
    var address: URL {
        switch service {
        case .amazon(let region):
            let host = ["s3", region, "amazonaws.com"].compactMap(\.self).joined(separator: ".")
            // Their certificate only fits simple names in front.
            let isSimple = bucket.wholeMatch(of: /[a-z0-9-]+/) != nil
            return URL(string: isSimple ? "https://\(bucket).\(host)/" : "https://\(host)/\(bucket)/")!
        case .google: return URL(string: "https://storage.googleapis.com/\(bucket)/")!
        case .other(let address): return address
        }
    }

    func link(to key: String) -> URL { URL(string: address.absoluteString + key.escaped(except: "/"))! }

    /// Where to ask for the file behind a link. Mostly that is the link itself.
    func address(for link: URL) -> URL {
        let hasBucketInFront = link.host()?.lowercased().hasPrefix(bucket + ".") == true
        // Google's pages want people to sign in, even for what is open to everyone. And no certificate fits a name with
        // dots in front.
        return link.isGoogleCloudPage || bucket.contains(".") && hasBucketInFront ? self.link(to: key) : link
    }

    /// How the names of all files in the folder begin.
    private var prefix: String { key.isEmpty || key.hasSuffix("/") ? key : key + "/" }

    /// Asks which region the bucket is in. False if that is no news.
    mutating func findRegion() async -> Bool {
        guard case .amazon = service else { return false }
        let session = URLSession(cookies: nil, timeout: 20)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: address)
        request.httpMethod = "HEAD"
        return learnRegion(from: try? await session.data(for: request).1)
    }

    /// Amazon mostly answers in the right region only, but it always says which one that is.
    private mutating func learnRegion(from response: URLResponse?) -> Bool {
        guard case .amazon(let known) = service, let response = response as? HTTPURLResponse,
              let region = response.value(forHTTPHeaderField: "x-amz-bucket-region"), region != known
        else { return false }
        service = .amazon(region: region)
        return true
    }

    // MARK: Files

    /// Some folders have millions of files. Nobody picks from more than this.
    private static let pageLimit = 10

    /// The files in the folder, with those in the folders below. If one answer isn't enough for that, only what is
    /// directly in it, and those folders to open.
    ///
    /// - Parameter path: Where the folder is, as seen from the one that someone has begun with.
    func fileList(at path: String = "") async throws -> FileList {
        let session = URLSession(cookies: nil, timeout: 20)
        defer { session.invalidateAndCancel() }
        var place = self
        var page = try await place.page(isOneLevel: false, in: session)
        if page.next != nil {
            page = try await place.page(isOneLevel: true, in: session)
            for _ in 1..<Self.pageLimit {
                guard let next = page.next else { break }
                let more = try await place.page(isOneLevel: true, after: next, in: session)
                page.files += more.files
                page.folders += more.folders
                page.next = more.next
            }
        }
        let start = prefix.unicodeScalars.count
        func seenFromTop(_ key: String) -> String {
            (path.isEmpty ? "" : path + "/") + String(key.unicodeScalars.dropFirst(start))
        }
        let names = [bucket] + prefix.split(separator: "/").map(String.init)
        return FileList(
            title: names.joined(separator: "/"), folder: names.last,
            files: page.files.map { FileList.File(path: seenFromTop($0.key), link: place.link(to: $0.key), size: $0.size) },
            folders: page.folders.map { FileList.Folder(path: String(seenFromTop($0).dropLast()), link: place.link(to: $0)) },
            hasMore: page.next != nil
        )
    }

    private mutating func page(isOneLevel: Bool, after last: String? = nil, in session: URLSession) async throws -> BucketPage {
        func ask() async throws -> (Data, URLResponse) {
            let query = ["list-type=2", "max-keys=1000", "prefix=" + prefix.escaped()] + (isOneLevel ? ["delimiter=%2F"] : [])
                + (last.map { ["continuation-token=" + $0.escaped()] } ?? [])
            return try await session.data(from: URL(string: address.absoluteString + "?" + query.joined(separator: "&"))!)
        }
        var (data, response) = try await ask()
        if learnRegion(from: response), !response.isGood { (data, response) = try await ask() }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: break
        case 401, 403: throw LinkProblem.notListed
        case 404: throw LinkProblem.notFound
        case let status: throw LinkProblem.siteError(status)
        }
        guard let page = BucketPage(data) else { throw URLError(.cannotParseResponse) }
        return page
    }
}

/// A part of what is in a bucket. Google answers in Amazon's form.
struct BucketPage: Equatable {
    struct File: Equatable {
        let key: String
        let size: Int64?
    }

    var files: [File]
    /// How the names in each folder begin, up to the "/".
    var folders: [String]
    /// Leads to the next part. Nil at the end.
    var next: String?

    init?(_ answer: Data) {
        let reader = Reader(), parser = XMLParser(data: answer)
        parser.delegate = reader
        guard parser.parse(), reader.isList else { return nil }
        // Some programs leave an empty file for each folder.
        files = reader.files.filter { !$0.key.hasSuffix("/") && !$0.key.hasSuffix("_$folder$") }
        folders = reader.folders
        next = reader.isCutOff ? reader.next : nil
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var isList = false, isCutOff = false
        var files: [File] = [], folders: [String] = []
        var next: String?
        private var parents: [String] = []
        private var text = "", key = ""
        private var size: Int64?

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String]
        ) {
            if parents.isEmpty { isList = name == "ListBucketResult" }
            parents.append(name)
            text = ""
        }

        func parser(_ parser: XMLParser, foundCharacters part: String) { text += part }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            parents.removeLast()
            switch (parents.last, name) {
            case ("Contents", "Key"): key = text
            case ("Contents", "Size"): size = Int64(text)
            case (_, "Contents"):
                files.append(File(key: key, size: size))
                (key, size) = ("", nil)
            case ("CommonPrefixes", "Prefix"): folders.append(text)
            case (_, "IsTruncated"): isCutOff = text == "true"
            case (_, "NextContinuationToken"): next = text
            default: break
            }
            text = ""
        }
    }
}

extension URL {
    /// Whether this is one of the pages where people look after their own files at Google.
    var isGoogleCloudPage: Bool { ["storage.cloud.google.com", "console.cloud.google.com"].contains(shortHost) }
}

extension SiteList {
    /// Opens a folder that a list has only named.
    public func open(_ folder: FileList.Folder) async throws -> FileList {
        guard let place = bucketLink(folder.link) else { throw LinkProblem.notFound }
        return try await place.fileList(at: folder.path)
    }
}

/// Finds links such as "s3://bucket/folder/file.zip" and "gs://bucket/folder/". Only the commands of Amazon and Google
/// understand those, so this returns the web address for each.
func bucketLinks(in text: String) -> [(range: Range<String.Index>, link: URL)] {
    // The name of a bucket ends with a letter or a number, so a dot after it belongs to the text.
    let pattern = /(s3[an]?|gs):\/\/([a-z0-9][a-z0-9._-]{1,220}[a-z0-9])(?:\/([^\s"'<>`]{0,1024}))?/.ignoresCase()
    var links: [(range: Range<String.Index>, link: URL)] = [], place = text.startIndex
    while let match = text[place...].firstMatch(of: pattern) {
        place = match.range.upperBound
        let before = text[..<match.range.lowerBound]
        // In "logs://", it is only the end of a word.
        if let last = before.last, last.isASCII, last.isLetter || last.isNumber { continue }
        var key = match.3 ?? ""
        if match.3 != nil {
            // No name is longer than this, so what follows can be as long as it wants.
            let rest = text[place...].prefix(1024).prefix { !$0.isNewline }
            if let closing = before.last.flatMap({ closingQuotes[$0] }),
               let last = text[key.startIndex..<rest.endIndex].firstIndex(where: closing.contains) {
                // Names can have spaces in them, and here it's clear where this one ends.
                key = text[key.startIndex..<last]
            } else {
                // In the middle of a line, a space can only be the end. The same goes for a command.
                let isAlone = before.last { !$0.isWhitespace || $0.isNewline }?.isNewline ?? true
                let isPlain = isAlone && !rest.contains("://") && !rest.contains(" -")
                key = withoutMarks(key, after: before)
                key = storageName(key, upTo: isPlain ? rest.endIndex : key.endIndex, in: text)
            }
            place = key.endIndex
        }
        // In a command, "folder/*" stands for all files in there.
        let start = key.prefix(upTo: key.lastIndex { $0 != "*" }.map(key.index(after:)) ?? key.startIndex)
        if start.isEmpty || start.hasSuffix("/") { key = start }
        links.append((match.range.lowerBound..<place, bucketLink(match.1, bucket: match.2, key: String(key))))
    }
    return links
}

/// The web address for a link such as "s3://bucket/my%20file.zip". Nil if it is for something else.
func bucketLink(from link: URL) -> URL? {
    let pattern = /(s3[an]?|gs):\/\/([a-z0-9][a-z0-9._-]{1,220}[a-z0-9])(?:\/(.*))?/.ignoresCase()
    guard let match = link.absoluteString.wholeMatch(of: pattern) else { return nil }
    let key = match.3.map(String.init) ?? ""
    return bucketLink(match.1, bucket: match.2, key: key.removingPercentEncoding ?? key)
}

private func bucketLink(_ scheme: Substring, bucket: Substring, key: String) -> URL {
    BucketLink(service: scheme.lowercased() == "gs" ? .google : .amazon(region: nil), bucket: String(bucket), key: key).link(to: key)
}

/// What closes each kind of quotes. In some languages, they are the other way round.
private let closingQuotes: [Character: String] = [
    "\"": "\"", "'": "'", "`": "`", "“": "”", "”": "”", "„": "“”", "‘": "’", "’": "’", "‚": "‘’", "«": "»", "»": "«»", "‹": "›", "›": "‹›",
    "「": "」", "『": "』", "《": "》", "〈": "〉",
]

/// Finds out where a name in cloud storage ends. It takes as many words as it needs for the "/" of a folder or the ending of
/// a file, such as "my file.zip". Without any of these, the first word is the name, and what follows is about it.
private func storageName(_ first: Substring, upTo end: String.Index, in text: String) -> Substring {
    /// Leaves out the end of a sentence.
    func trimmed(_ name: Substring) -> Substring {
        var name = name
        while let last = name.last, ".,;:!?".contains(last) || name.endsInText { name.removeLast() }
        return name
    }
    // The 2 in "v1.2" is no ending.
    let ending = /\.(?=[0-9]*[a-z])[a-z0-9]{1,12}$/.ignoresCase()
    // In "U.S. Census.csv", "E.coli genome.fasta" and "1.Introduction to it.pdf", there is a better one later.
    let unclear = /\b[A-Z]\.[a-z]{4,}$|\.[A-Z][a-z]+$|\.[A-Za-z]$/
    // In Chinese and Japanese, there is no space after these.
    let stops = "，。、；：！？", all = text[first.startIndex..<end]
    var place = all.startIndex, guess: Substring?
    while place < all.endIndex {
        let stop = all[place...].firstIndex { $0.isWhitespace || stops.contains($0) } ?? all.endIndex
        let name = trimmed(all[..<stop])
        if name.isEmpty || name.hasSuffix("/") { return name }
        let word = name[(name.lastIndex { $0.isWhitespace || $0 == "/" }.map(name.index(after:)) ?? name.startIndex)...]
        if word.contains(ending) {
            if !word.contains(unclear) { return name }
            guess = guess ?? name
        }
        place = all[stop...].firstIndex { !$0.isWhitespace && !stops.contains($0) } ?? all.endIndex
    }
    return guess ?? trimmed(first.prefix { !stops.contains($0) })
}

extension String {
    /// Keeps only the signs that mean nothing special in any address. In a path, Amazon reads "+" as a space.
    fileprivate func escaped(except others: String = "") -> String {
        let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
        return addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: letters + "-._~" + others)) ?? self
    }
}
