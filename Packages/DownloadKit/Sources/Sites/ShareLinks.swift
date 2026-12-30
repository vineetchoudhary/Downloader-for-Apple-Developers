import Foundation

extension URL {
    /// The address of the file itself, for a link that someone shared from Google Drive or Dropbox. Nil for any other
    /// link.
    ///
    /// Some links don't say whether they are for a file, a folder or a document. If nothing is at this address, the
    /// link itself may still lead to a page.
    var sharedFile: URL? {
        switch shortHost {
        case "drive.google.com", "docs.google.com", "drive.usercontent.google.com": fileOnDrive
        case "dropbox.com", "dl.dropbox.com", "dl.dropboxusercontent.com": fileOnDropbox
        default: nil
        }
    }

    /// What to call the file behind this link until its site has said more.
    public var likelyName: String {
        // The last part of such a link is only something like "view".
        if isOnGoogleDrive || isDriveFile { return "Link to Google Drive" }
        return pathComponents.last { $0 != "/" } ?? readableHost
    }

    /// Whether this is the page where Google asks people to sign in. It refuses to do that inside other apps.
    var isGoogleSignIn: Bool { shortHost == "accounts.google.com" }

    var isOnGoogleDrive: Bool { ["drive.google.com", "docs.google.com"].contains(shortHost) }

    /// Whether this is the address of a file on Google Drive, without a page around it.
    var isDriveFile: Bool { shortHost == "drive.usercontent.google.com" }

    /// Links look like /file/d/ID/view, /open?id=ID or /uc?id=ID. Some have the number of an account in them, as in
    /// /file/u/0/d/ID/view.
    private var fileOnDrive: URL? {
        let parts = pathComponents.filter { $0 != "/" }
        let query = URLComponents(url: self, resolvingAgainstBaseURL: true)?.queryItems ?? []
        func value(of name: String) -> String? { query.first { $0.name == name }?.value }
        // Word, Excel and PowerPoint files have links like Google's own documents, except for "rtpof".
        let isFile = parts.contains("file") || value(of: "rtpof") == "true"
        let id: String? = if isFile, let place = parts.firstIndex(of: "d") {
            parts[(place + 1)...].first
        } else if ["open", "uc", "download"].contains(parts.last) {
            value(of: "id")
        } else {
            nil
        }
        // If the ID is missing, this could be the word after it, such as "view".
        guard let id, id.wholeMatch(of: /[A-Za-z0-9_-]{10,}/) != nil else { return nil }
        var file = URLComponents(string: "https://drive.usercontent.google.com/download")!
        file.queryItems = [
            URLQueryItem(name: "id", value: id), URLQueryItem(name: "export", value: "download"),
            // Otherwise a page comes first if the file is too big for Google's virus scanner.
            URLQueryItem(name: "confirm", value: "t"),
        ] + query.filter { $0.name == "resourcekey" }
        return file.url
    }

    /// Links look like /scl/fi/ID/NAME, or /scl/fo/ID/KEY for a folder, with the name of something in it after that.
    /// Old ones begin with /s and /sh instead.
    private var fileOnDropbox: URL? {
        guard let link = URLComponents(url: self, resolvingAgainstBaseURL: true) else { return nil }
        let parts = link.percentEncodedPath.split(separator: "/")
        let kind = parts.prefix(parts.first == "scl" ? 2 : 1)
        let isFile: Bool
        switch (kind.joined(separator: "/"), parts.count - kind.count) {
        case ("s", 2), ("scl/fi", 2): isFile = true
        // Only the ending tells a file from another folder.
        case ("sh", 2...), ("scl/fo", 2...): isFile = !pathExtension.isEmpty
        default: return nil
        }
        var file = URLComponents()
        file.scheme = "https"
        // For a file, www.dropbox.com leads to a new address each time, which often refuses a second request. aria2
        // makes many. The other host sends the file right away, but only www.dropbox.com makes a ZIP file of a folder.
        file.host = isFile ? "dl.dropboxusercontent.com" : "www.dropbox.com"
        file.percentEncodedPath = "/" + parts.joined(separator: "/")
        // With "raw" next to "dl", Dropbox forgets the name of the file.
        file.percentEncodedQueryItems = (link.percentEncodedQueryItems ?? []).filter { !["dl", "raw"].contains($0.name) }
            + [URLQueryItem(name: "dl", value: "1")]
        return file.url
    }
}
