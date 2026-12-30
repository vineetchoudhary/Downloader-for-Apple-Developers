import Foundation

/// A command for the Terminal that gets a file, and continues it if a part of it is already there.
public struct CurlCommand: Sendable, Equatable {
    public let text: String
    /// Whether it contains cookies. Whoever has them can use the account that they are from.
    public let hasSignIn: Bool

    init(for file: RemoteFile, named name: String, followsLink: Bool) {
        // A site can put control characters into the name of a file. In the Terminal, they could run something else.
        func quoted(_ text: String) -> String {
            "'" + text.components(separatedBy: .controlCharacters).joined().replacing("'", with: #"'\''"#) + "'"
        }
        let link = file.link.absoluteString
        let cookies = file.headers["Cookie"]
        // Without -f, curl would save an error page in place of the file. With cookies, it must not follow the link
        // to another place, because it would take them along.
        var parts = ["curl", followsLink && cookies == nil ? "-fL" : "-f", "-C -", "-o " + quoted(savable(name))]
        if link.contains(where: "[]{}".contains) { parts.append("-g") }
        if cookies != nil || !followsLink {
            for (name, value) in file.headers.sorted(by: { $0.key < $1.key }) { parts.append("-H " + quoted("\(name): \(value)")) }
        }
        text = (parts + [quoted(link)]).joined(separator: " ")
        hasSignIn = cookies != nil
    }
}

extension SiteList {
    /// Makes a command that gets the same file, even one that needs a sign-in.
    public func curlCommand(
        for link: URL, named name: String?, referer: String? = nil, as site: Site? = nil
    ) async throws -> CurlCommand {
        let file: RemoteFile
        switch try await lookUp(link, referer: referer, as: site) {
        case .file(let found): file = found
        case .signIn: throw LinkProblem.needsSignIn
        case .files, .webPage: throw LinkProblem.notAFile
        }
        let name = name ?? file.name
        // Most files don't need any cookies, even if someone is signed in. Then nothing private is in the command, and
        // it works for as long as the link does.
        let plain = RemoteFile(
            source: file.source, link: sharedFile(file.source) ?? site.map { fileLink(for: file.source, on: $0) } ?? file.source,
            name: file.name, size: file.size,
            // Some sites send curl away.
            marks: file.marks, headers: ["User-Agent": "curl/8.7.1"]
        )
        if await canFetchAgain(plain) { return CurlCommand(for: plain, named: name, followsLink: true) }
        return CurlCommand(for: file, named: name, followsLink: false)
    }
}

/// Turns whatever a site calls a file into a name that can be saved on any computer.
private func savable(_ name: String) -> String {
    let unsafe = CharacterSet(charactersIn: "/:").union(.controlCharacters)
    // With a dot in front, it could be a file that some program reads its settings from.
    let name = name.components(separatedBy: unsafe).joined(separator: "-").trimmingCharacters(in: .whitespaces).drop { $0 == "." }
    if name.isEmpty { return "Download" }
    let ending = name.lastIndex(of: ".").map { name[$0...] }.flatMap { $0.count > 20 ? nil : $0 } ?? ""
    var stem = name.dropLast(ending.count)
    // Most disks allow 255 bytes.
    while stem.utf8.count + ending.utf8.count > 255 { stem.removeLast() }
    return String(stem + ending)
}
