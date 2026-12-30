import Foundation

/// The newest installers of some Linux systems, for virtual machines on Macs with Apple silicon.
///
/// This asks those who make each system. Their own lists say which files there are, and what their checksums should be.
///
/// - Parameter known: The list from the last time. It stands in for those that don't answer.
/// - Returns: The versions, and the systems that didn't answer.
public func linuxVersions(known: [SoftwareVersion] = []) async throws -> (versions: [SoftwareVersion], missing: [String]) {
    typealias Reader = @Sendable (URLSession) async throws -> [SoftwareVersion]
    let systems: [(name: String, read: Reader)] = [
        ("Ubuntu", ubuntuVersions), ("Debian", debianVersions), ("Fedora", fedoraVersions), ("Kali", kaliVersions),
    ]
    let session = URLSession(cookies: nil, timeout: patience)
    defer { session.finishTasksAndInvalidate() }
    let answers = await withTaskGroup(of: (String, Result<[SoftwareVersion], any Error>).self) { group in
        for system in systems {
            group.addTask {
                do { return (system.name, .success(try full(await system.read(session)))) } catch { return (system.name, .failure(error)) }
            }
        }
        return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
    }
    return try combined(answers, in: systems.map(\.name), known: known)
}

/// Puts together what has arrived. Throws if nobody has answered, which mostly means that this Mac is offline.
func combined(
    _ answers: [String: Result<[SoftwareVersion], any Error>], in order: [String], known: [SoftwareVersion]
) throws -> (versions: [SoftwareVersion], missing: [String]) {
    let missing = order.filter { if case .success = answers[$0] { false } else { true } }
    if missing == order { _ = try order.first.flatMap { answers[$0] }?.get() }
    let versions = order.flatMap { name in (try? answers[name]?.get()) ?? known.filter { $0.family == name } }
    return (versions, missing)
}

private func text(at address: String, in session: URLSession) async throws -> String {
    String(decoding: try await answer(from: URL(string: address)!, in: session), as: UTF8.self)
}

/// An installer that is known by its name so far. The lists of checksums don't say how big the files are.
struct LinuxInstaller: Equatable {
    let family, name: String
    var remark: String?
    let link: URL
    let sha256: String

    /// - Parameter folder: With a "/" at the end.
    init(family: String, name: String, remark: String? = nil, file: ListedFile, in folder: String) {
        self.family = family
        self.name = name
        self.remark = remark
        link = URL(string: folder + file.name)!
        sha256 = file.sha256
    }

    fileprivate func version(in session: URLSession) async -> SoftwareVersion {
        var request = URLRequest(url: link)
        request.httpMethod = "HEAD"
        let response = try? await session.data(for: request).1
        let size = response.flatMap { $0.isGood && $0.expectedContentLength > 0 ? $0.expectedContentLength : nil }
        return SoftwareVersion(
            name: name, build: "", date: nil, stage: .final, neededMacOS: nil, isSigned: nil, family: family, remark: remark,
            file: FileList.File(path: link.lastPathComponent, link: link, size: size, sha256: sha256)
        )
    }
}

/// Asks for the sizes of all of them at the same time.
private func versions(of installers: [LinuxInstaller], in session: URLSession) async -> [SoftwareVersion] {
    await withTaskGroup(of: (Int, SoftwareVersion).self) { group in
        for (place, installer) in installers.enumerated() { group.addTask { (place, await installer.version(in: session)) } }
        return await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }.map(\.1)
    }
}

/// A line in a list such as SHA256SUMS.
struct ListedFile: Equatable {
    let name, sha256: String
}

/// Finds the newest file whose name fits, and says which version it is.
///
/// - Parameter pattern: With the version as its only group.
func newest(_ pattern: Regex<(Substring, Substring)>, in list: String) -> (version: String, file: ListedFile)? {
    list.split(whereSeparator: \.isNewline).compactMap { line -> (version: String, file: ListedFile)? in
        guard let parts = line.wholeMatch(of: /([0-9a-f]{64}) [ *](\S+)/), let name = parts.2.wholeMatch(of: pattern) else { return nil }
        return (String(name.1), ListedFile(name: String(parts.2), sha256: String(parts.1)))
    }
    .max { $0.version.compare($1.version, options: .numeric) == .orderedAscending }
}

// MARK: Ubuntu

/// The newest version, and the newest one that gets updates for a long time. Every two years, that is the same.
private func ubuntuVersions(in session: URLSession) async throws -> [SoftwareVersion] {
    async let all = text(at: "https://changelogs.ubuntu.com/meta-release", in: session)
    async let longTerm = text(at: "https://changelogs.ubuntu.com/meta-release-lts", in: session)
    let series = try await ubuntuSeries(all: all, longTerm: longTerm)
    var lists: [(series: String, list: String)] = []
    for name in series.names where !lists.contains(where: { $0.series == name }) {
        lists.append((name, try await text(at: ubuntuFolder(name) + "SHA256SUMS", in: session)))
    }
    return await versions(of: ubuntuInstallers(in: lists, longTerm: series.longTerm), in: session)
}

/// Which versions there are to offer. If the second list can't be read, nobody knows which one gets updates for a long time.
func ubuntuSeries(all: String, longTerm: String) -> (names: [String], longTerm: String?) {
    let longTerm = newestUbuntu(in: longTerm)
    return ([newestUbuntu(in: all), longTerm].compactMap(\.self), longTerm)
}

private func ubuntuFolder(_ series: String) -> String { "https://cdimage.ubuntu.com/ubuntu/releases/\(series)/release/" }

/// Such as "26.04", from Ubuntu's list for its own updates. The newest one is at the end.
func newestUbuntu(in list: String) -> String? {
    list.split(separator: "\n\n").last { $0.contains("\nSupported: 1") }?
        .firstMatch(of: /\nVersion: ([0-9]{2}\.[0-9]{2})/).map { String($0.1) }
}

func ubuntuInstallers(in lists: [(series: String, list: String)], longTerm: String?) -> [LinuxInstaller] {
    [("Ubuntu", "desktop", nil), ("Ubuntu Server", "live-server", "Without a desktop")].flatMap { title, kind, remark in
        lists.compactMap { series, list in
            guard let pattern = try? Regex("ubuntu-(\(series.replacing(".", with: "\\."))(?:\\.[0-9]+)?)-\(kind)-arm64\\.iso", as: (Substring, Substring).self),
                  let found = newest(pattern, in: list)
            else { return nil }
            return LinuxInstaller(
                family: "Ubuntu", name: "\(title) \(found.version)" + (series == longTerm ? " LTS" : ""), remark: remark,
                file: found.file, in: ubuntuFolder(series)
            )
        }
    }
}

// MARK: Debian

private func debianVersions(in session: URLSession) async throws -> [SoftwareVersion] {
    let current = "https://cdimage.debian.org/debian-cd/current/arm64/"
    async let complete = text(at: current + "iso-dvd/SHA256SUMS", in: session)
    async let small = text(at: current + "iso-cd/SHA256SUMS", in: session)
    return await versions(of: try debianInstallers(complete: await complete, small: await small), in: session)
}

func debianInstallers(complete: String, small: String) -> [LinuxInstaller] {
    [
        // The other DVDs have programs that hardly anyone needs.
        (newest(/debian-([0-9.]+)-arm64-DVD-1\.iso/, in: complete), "iso-dvd", "DVD", "Complete, also installs without internet"),
        (newest(/debian-([0-9.]+)-arm64-netinst\.iso/, in: small), "iso-cd", "netinst", "Small, gets the rest from the internet"),
    ].compactMap { found, folder, kind, remark in
        found.map {
            // "Current" is another version one day, and then an unfinished download could not go on.
            LinuxInstaller(
                family: "Debian", name: "Debian \($0.version.replacing(/\.0$/, with: "")) \(kind)", remark: remark, file: $0.file,
                in: "https://cdimage.debian.org/debian-cd/\($0.version)/arm64/\(folder)/"
            )
        }
    }
}

// MARK: Fedora

/// Fedora's list has the sizes, too.
private func fedoraVersions(in session: URLSession) async throws -> [SoftwareVersion] {
    try fedoraVersions(in: await answer(from: URL(string: "https://fedoraproject.org/releases.json")!, in: session))
}

/// The two newest versions. Both still get updates.
func fedoraVersions(in answer: Data) throws -> [SoftwareVersion] {
    struct Entry: Decodable { let version, arch, link, subvariant: String, sha256, size: String? }
    let kinds = ["Workstation": ("Fedora Workstation", "With the GNOME desktop"), "KDE": ("Fedora KDE Plasma Desktop", nil)]
    let entries = try readable(JSONDecoder().decode([Readable<Entry>].self, from: answer)).compactMap { entry -> (number: Int, version: SoftwareVersion)? in
        // Without a number alone, it is a beta version, and most of those are gone.
        guard let number = Int(entry.version), entry.arch == "aarch64", let kind = kinds[entry.subvariant],
              let link = URL(string: entry.link), link.scheme == "https", link.shortHost == "download.fedoraproject.org",
              link.pathExtension == "iso"
        else { return nil }
        return (number, SoftwareVersion(
            name: "\(kind.0) \(number)", build: "", date: nil, stage: .final, neededMacOS: nil, isSigned: nil, family: "Fedora", remark: kind.1,
            file: FileList.File(path: link.lastPathComponent, link: link, size: entry.size.flatMap { Int64($0) }, sha256: entry.sha256.flatMap(sha256(from:)))
        ))
    }
    let newest = Set(entries.map(\.number)).sorted(by: >).prefix(2)
    return newest.flatMap { number in
        entries.filter { $0.number == number }.map(\.version).sorted { $0.name > $1.name }
    }
}

// MARK: Kali

private func kaliVersions(in session: URLSession) async throws -> [SoftwareVersion] {
    let list = try await text(at: "https://cdimage.kali.org/current/SHA256SUMS", in: session)
    return await versions(of: [kaliInstaller(in: list)].compactMap(\.self), in: session)
}

func kaliInstaller(in list: String) -> LinuxInstaller? {
    newest(/kali-linux-([0-9]{4}\.[0-9]+[a-z]?)-installer-arm64\.iso/, in: list).map {
        LinuxInstaller(family: "Kali", name: "Kali Linux \($0.version)", file: $0.file, in: "https://cdimage.kali.org/kali-\($0.version)/")
    }
}
