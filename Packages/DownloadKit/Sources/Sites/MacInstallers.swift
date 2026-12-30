import CryptoKit
import Foundation

/// All installers for macOS that Apple offers, the newest first. This is the same list that Software Update uses.
///
/// - Parameter known: The list from the last time.
/// - Returns: The installers, and how many there are that nothing is known about yet.
public func macInstallers(known: [SoftwareVersion] = []) async throws -> (versions: [SoftwareVersion], missing: Int) {
    let session = URLSession(cookies: nil, timeout: patience)
    defer { session.finishTasksAndInvalidate() }
    let offers = try await macOffers(from: catalogs(for: ProcessInfo.processInfo.operatingSystemVersion.majorVersion), in: session)
    let (versions, missing) = await versions(of: offers, known: known, in: session)
    return (try full(sorted(versions)), missing)
}

/// What each of them is called is in a file of its own. If one of these doesn't arrive, the list from the last time can help
/// out, because every version has its own link.
func versions(
    of offers: [MacOffer], known: [SoftwareVersion], in session: URLSession
) async -> (versions: [SoftwareVersion], missing: Int) {
    await withTaskGroup(of: (MacOffer, Data?).self) { group in
        for offer in offers { group.addTask { (offer, try? await answer(from: offer.description, in: session)) } }
        return await group.reduce(into: ([], 0)) { list, answer in
            let (offer, text) = answer
            if let text {
                // Without a name in it, it isn't one that people can use.
                if let version = offer.version(describedBy: String(decoding: text, as: UTF8.self)) { list.0.append(version) }
            } else if let version = known.first(where: { $0.file.link == offer.link }) {
                list.0.append(version)
            } else {
                list.1 += 1
            }
        }
    }
}

/// Where Apple's list is, the best place first. Every new macOS gets a list of its own that also has the older ones.
/// The one for developers has the test versions, too.
func catalogs(for system: Int) -> [URL] {
    let old = "15-14-13-12-10.16-10.15-10.14-10.13-10.12-10.11-10.10-10.9-mountainlion-lion-snowleopard-leopard"
    return (27...max(27, system)).reversed().flatMap { newest in
        let all = (26...newest).reversed().map(String.init).joined(separator: "-") + "-" + old
        return ["\(newest)seed-\(all)", all].map {
            URL(string: "https://swscan.apple.com/content/catalogs/others/index-\($0).merged-1.sucatalog.gz")!
        }
    }
}

private func macOffers(from catalogs: [URL], in session: URLSession) async throws -> [MacOffer] {
    var problem: any Error = URLError(.cannotParseResponse)
    for catalog in catalogs {
        do {
            let offers = try macOffers(in: await answer(from: catalog, in: session))
            if !offers.isEmpty { return offers }
        } catch {
            problem = error
        }
    }
    throw problem
}

/// An installer in Apple's list, which doesn't say what it is called.
struct MacOffer: Equatable {
    let link: URL
    let size: Int64?
    let date: Date?
    /// Where Apple describes it.
    let description: URL
}

func macOffers(in catalog: Data) throws -> [MacOffer] {
    // Links are text here. Property lists have a form of their own for a URL.
    struct Catalog: Decodable {
        struct Product: Decodable {
            struct Package: Decodable {
                let link: String, size: Int64?
                enum CodingKeys: String, CodingKey { case link = "URL", size = "Size" }
            }
            let packages: [Package]?, descriptions: [String: String]?, date: Date?
            enum CodingKeys: String, CodingKey { case packages = "Packages", descriptions = "Distributions", date = "PostDate" }
        }
        let products: [String: Product]
        enum CodingKeys: String, CodingKey { case products = "Products" }
    }
    return try PropertyListDecoder().decode(Catalog.self, from: catalog).products.values.compactMap { product in
        guard let package = product.packages?.first(where: { $0.link.hasSuffix("/InstallAssistant.pkg") }),
              let link = URL(string: package.link)?.secureAtApple,
              let text = product.descriptions?["English"] ?? product.descriptions?["en"],
              let description = URL(string: text)?.secureAtApple
        else { return nil }
        return MacOffer(link: link, size: package.size, date: product.date, description: description)
    }
}

extension MacOffer {
    /// - Parameter text: Meant for the macOS Installer, so it is part web page and part program.
    func version(describedBy text: String) -> SoftwareVersion? {
        guard let title = text.firstMatch(of: /<title>([^<]+)<\/title>/)?.1,
              let number = text.firstMatch(of: /<key>VERSION<\/key>\s*<string>([^<]+)</)?.1,
              let build = text.firstMatch(of: /<key>BUILD<\/key>\s*<string>([^<]+)</)?.1
        else { return nil }
        // Such as "macOS Sequoia", or "macOS 27 Golden Gate Beta".
        let words = title.split(separator: " ")
        let isBeta = words.contains("Beta")
        let first = number.prefix { $0 != "." }
        var name = words.filter { $0 != "Beta" && $0 != first }.joined(separator: " ") + " " + number
        if isBeta { name += " beta" }

        func models(_ list: Substring?) -> Int { (list ?? "").count { $0 == "'" } / 2 }
        let intel = models(text.firstMatch(of: /supportedBoardIDs\s*=\s*\[([^\]]*)\]/)?.1)
        let all = intel + models(text.firstMatch(of: /supportedDeviceIDs\s*=\s*\[([^\]]*)\]/)?.1)
        return SoftwareVersion(
            name: name, build: String(build), date: date, stage: isBeta ? .beta : .final, neededMacOS: nil, isSigned: nil,
            macs: all == 0 ? nil : all < 10 ? .fewNew : intel > 0 ? .alsoIntel : .appleSilicon,
            // Apple gives all of them the same name.
            file: FileList.File(path: "\(name) (\(build)).pkg", link: link, size: size)
        )
    }
}

/// The newest version first. Of its builds, the one for most Macs comes before the others.
func sorted(_ versions: [SoftwareVersion]) -> [SoftwareVersion] {
    func key(_ version: SoftwareVersion) -> String {
        "\(version.name.drop { !$0.isNumber }) \(version.macs == .fewNew ? 0 : 1) \(version.build)"
    }
    return versions.sorted { key($0).compare(key($1), options: .numeric) == .orderedDescending }
}

extension URL {
    /// The same address with a secure connection. Nil if it isn't Apple's.
    fileprivate var secureAtApple: URL? {
        guard shortHost.hasSuffix(".apple.com"), var parts = URLComponents(url: self, resolvingAgainstBaseURL: false)
        else { return nil }
        parts.scheme = "https"
        return parts.url
    }
}

// MARK: Checking

/// What a file should consist of, with a checksum for each piece. Apple has such a list next to every installer.
struct PieceList: Equatable {
    struct Piece: Equatable {
        let size: Int
        let sha256: Data
    }

    let pieces: [Piece]

    init(pieces: [Piece]) { self.pieces = pieces }

    /// "CNKL", then the size of this part (4 bytes), its version and the kind of checksums (1 each), and after
    /// two more, how many pieces there are and where they begin (8 each). A piece has its size (4) and checksum (32).
    init?(_ data: Data) {
        let data = Data(data)
        /// Nil for a number that is too large to make sense.
        func number(at place: Int, bytes: Int) -> Int? {
            let number = data[place..<place + bytes].reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            return number < 1 << 32 ? Int(number) : nil
        }
        guard data.count >= 36, data.prefix(4) == Data("CNKL".utf8), data[8] == 1, data[9] == 1,
              let count = number(at: 12, bytes: 8), let start = number(at: 20, bytes: 8),
              count > 0, start >= 36, start + count * 36 <= data.count
        else { return nil }
        pieces = (0..<count).map { index in
            let place = start + index * 36
            return Piece(size: number(at: place, bytes: 4)!, sha256: data[place + 4..<place + 36])
        }
        guard pieces.allSatisfy({ $0.size > 0 && $0.size <= 1 << 28 }) else { return nil }
    }

    /// Whether a file consists of exactly these pieces.
    @concurrent func match(_ file: URL) async throws -> Bool {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        for piece in pieces {
            try Task.checkCancellation()
            let isRight = try autoreleasepool {
                let data = try handle.read(upToCount: piece.size) ?? Data()
                return data.count == piece.size && SHA256.hash(data: data).elementsEqual(piece.sha256)
            }
            if !isRight { return false }
        }
        return try handle.read(upToCount: 1)?.isEmpty ?? true
    }
}

extension SiteList {
    /// Whether the site has a list of the pieces that this file consists of.
    public func hasPieces(of link: URL, on site: Site?) -> Bool {
        if case .inPieces = site?.checksums { link.pathExtension == "pkg" } else { false }
    }

    /// Compares a complete file with the list of its pieces. Nil if that isn't there.
    public func match(_ file: URL, from link: URL) async throws -> Bool? {
        let session = URLSession(cookies: nil, timeout: 20)
        defer { session.finishTasksAndInvalidate() }
        guard let data = try? await answer(from: link.appendingPathExtension("integrityDataV1"), in: session) else { return nil }
        return try await PieceList(data)?.match(file)
    }
}
