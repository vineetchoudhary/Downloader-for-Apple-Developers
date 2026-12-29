import Foundation
import Testing
@testable import Sites

@Suite struct ShareLinkTests {
    private static let onDrive =
        "https://drive.usercontent.google.com/download?id=1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234&export=download&confirm=t"

    @Test(arguments: [
        "https://drive.google.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/view?usp=sharing",
        "https://drive.google.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/edit",
        "https://drive.google.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234",
        "https://drive.google.com/file/u/0/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/view",
        "https://drive.google.com/a/example.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/view",
        "https://docs.google.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/edit",
        "https://drive.google.com/open?id=1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234&usp=drive_open",
        "https://drive.google.com/uc?id=1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234",
        "https://drive.google.com/uc?export=download&confirm=AbCd&id=1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234",
        "https://drive.google.com/u/0/uc?id=1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234&export=download",
        "https://docs.google.com/uc?id=1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234",
        "https://drive.usercontent.google.com/download?id=1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234&authuser=0",
        // A Word file that Google opens in its own editor.
        "https://docs.google.com/document/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/edit?usp=sharing&rtpof=true&sd=true",
        // Odd, but good enough.
        "http://drive.google.com/open?id=1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234",
        "HTTPS://Drive.Google.COM/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/view",
        "https://drive.google.com//file/d//1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234//view",
        "https://drive.google.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz%5F%2D1234/view",
        "https://drive.google.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/view#page=2",
        // The address of the file stays as it is.
        onDrive,
    ])
    func findsAFileOnGoogleDrive(link: String) throws {
        #expect(try #require(URL(string: link)).sharedFile?.absoluteString == Self.onDrive)
    }

    @Test(arguments: [
        "https://drive.google.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/view?usp=sharing&resourcekey=0-AbC_d-1",
        "https://drive.google.com/open?resourcekey=0-AbC_d-1&id=1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234",
    ])
    func keepsTheKeyOfAnOldFile(link: String) throws {
        #expect(try #require(URL(string: link)).sharedFile?.absoluteString == Self.onDrive + "&resourcekey=0-AbC_d-1")
    }

    @Test(arguments: [
        ("https://www.dropbox.com/scl/fi/abc123/a.zip?rlkey=k1&dl=0",
         "https://dl.dropboxusercontent.com/scl/fi/abc123/a.zip?rlkey=k1&dl=1"),
        ("https://www.dropbox.com/scl/fi/abc123/a.zip?rlkey=k1&e=1&st=x&dl=1",
         "https://dl.dropboxusercontent.com/scl/fi/abc123/a.zip?rlkey=k1&e=1&st=x&dl=1"),
        ("https://www.dropbox.com/scl/fi/abc123/a.zip?raw=1&rlkey=k1",
         "https://dl.dropboxusercontent.com/scl/fi/abc123/a.zip?rlkey=k1&dl=1"),
        ("https://www.dropbox.com/s/abc123/a.zip", "https://dl.dropboxusercontent.com/s/abc123/a.zip?dl=1"),
        ("https://www.dropbox.com/s/abc123/README?dl=0", "https://dl.dropboxusercontent.com/s/abc123/README?dl=1"),
        ("https://dl.dropbox.com/s/abc123/a.zip", "https://dl.dropboxusercontent.com/s/abc123/a.zip?dl=1"),
        // Something in a folder.
        ("https://www.dropbox.com/scl/fo/abc123/AbC/A%20%26%20B%2B.pdf?rlkey=k1&dl=0",
         "https://dl.dropboxusercontent.com/scl/fo/abc123/AbC/A%20%26%20B%2B.pdf?rlkey=k1&dl=1"),
        ("https://www.dropbox.com/scl/fo/abc123/h/more/a.zip?rlkey=k1",
         "https://dl.dropboxusercontent.com/scl/fo/abc123/h/more/a.zip?rlkey=k1&dl=1"),
        ("https://www.dropbox.com/sh/abc123/AbC/a.zip?dl=0", "https://dl.dropboxusercontent.com/sh/abc123/AbC/a.zip?dl=1"),
        ("https://www.dropbox.com/scl/fo/abc123/AbC/Old?rlkey=k1&dl=0",
         "https://www.dropbox.com/scl/fo/abc123/AbC/Old?rlkey=k1&dl=1"),
        // A whole folder, as a ZIP file.
        ("https://www.dropbox.com/scl/fo/abc123/AbC?rlkey=k1&dl=0",
         "https://www.dropbox.com/scl/fo/abc123/AbC?rlkey=k1&dl=1"),
        ("https://www.dropbox.com/sh/abc123/AbC?dl=0", "https://www.dropbox.com/sh/abc123/AbC?dl=1"),
        // Odd, but good enough.
        ("http://DropBox.com//s/abc123//a.zip?dl=0#top", "https://dl.dropboxusercontent.com/s/abc123/a.zip?dl=1"),
        // The address of the file stays as it is.
        ("https://dl.dropboxusercontent.com/s/abc123/a.zip?dl=1", "https://dl.dropboxusercontent.com/s/abc123/a.zip?dl=1"),
    ])
    func findsAFileOnDropbox(link: String, file: String) throws {
        #expect(try #require(URL(string: link)).sharedFile?.absoluteString == file)
    }

    @Test(arguments: [
        // Folders and documents.
        "https://drive.google.com/drive/folders/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234?usp=sharing",
        "https://drive.google.com/drive/u/0/folders/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234",
        "https://drive.google.com/folderview?id=1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234",
        "https://docs.google.com/document/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/edit?usp=sharing",
        "https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/edit#gid=0",
        "https://docs.google.com/presentation/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/edit",
        // No ID, or not a possible one.
        "https://drive.google.com/file/d/view",
        "https://drive.google.com/file/d/",
        "https://drive.google.com/file/d//view",
        "https://drive.google.com/open",
        "https://drive.google.com/uc?export=download&id=",
        "https://drive.google.com/file/d/1AbCdEfGhIjK%2F..%2FlMnOpQrStUvWxYz/view",
        "https://www.dropbox.com/s/abc123",
        "https://www.dropbox.com/scl/fi/abc123?rlkey=k1",
        "https://www.dropbox.com/scl",
        // Other pages.
        "https://drive.google.com/drive/my-drive",
        "https://www.dropbox.com/",
        "https://www.dropbox.com/home/a.zip",
        "https://www.dropbox.com/t/AbCdEf",
        // Dropbox makes such addresses for one visit.
        "https://uc0123.dl.dropboxusercontent.com/cd/0/get/AbC/file?dl=1",
        // Other sites, even if they look the same.
        "https://drive.google.com.example.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/view",
        "https://drive.google.com@example.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/view",
        "https://mydrive.google.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/view",
        "https://drive-google.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/view",
        "https://dropbox.com.example.com/s/abc123/a.zip",
        "https://notdropbox.com/s/abc123/a.zip",
        "https://example.com/?url=https://www.dropbox.com/s/abc123/a.zip",
    ])
    func leavesOtherLinksAlone(link: String) throws {
        #expect(try #require(URL(string: link)).sharedFile == nil)
    }

    // MARK: What the app does with them

    /// Pretends that a page on the test server belongs to a file there.
    @MainActor private func pretend(_ it: Setup, page: String, isFor file: String) {
        let page = it.link(page), file = it.link(file)
        it.sites.sharedFile = { $0 == page ? file : nil }
    }

    @MainActor @Test func getsTheFileInsteadOfThePage() async throws {
        try await withSetup { it in
            pretend(it, page: "page", isFor: "pub/film")
            it.list.add(it.link("page"), to: it.folder)
            try await it.expectFile()
            #expect(try it.download.link == it.link("page"), "The link stays, so that it can be copied and asked again")
        }
    }

    @MainActor @Test(arguments: ["nothing", "get", "page"])
    func showsThePageIfThereIsNoFile(place: String) async throws {
        try await withSetup { it in
            it.server.change { $0.pages["/shared"] = .init("<h1>This link has been deleted</h1>", type: "text/html") }
            pretend(it, page: "shared", isFor: place)
            it.list.add(it.link("shared"), to: it.folder)
            let end = try await it.waitForEnd()
            #expect(end == .needsChoice)
        }
    }

    @MainActor @Test func givesTheTerminalTheFile() async throws {
        try await withSetup { it in
            pretend(it, page: "page", isFor: "pub/film")
            let command = try await it.sites.curlCommand(for: it.link("page"), named: "a.zip")
            #expect(command.text == "curl -fL -C - -o 'a.zip' '\(it.link("pub/film").absoluteString)'")
        }
    }

    /// Google Drive sends names in UTF-8 without saying so. Most others say it, or have nothing to say.
    @Test(arguments: [("2025大学実績単年.pdf", false), ("Übung.pdf", false), ("Übung.pdf", true), ("大学.pdf", true), ("a b.zip", false)])
    func readsNamesInAnyAlphabet(name: String, saysSo: Bool) throws {
        let link = try #require(URL(string: "https://example.com/x"))
        let field = saysSo ? "filename*=UTF-8''\(name.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)"
            : "filename=\"\(String(data: Data(name.utf8), encoding: .isoLatin1)!)\""
        let headers = ["Content-Disposition": "attachment; " + field]
        let response = try #require(HTTPURLResponse(url: link, statusCode: 200, httpVersion: nil, headerFields: headers))
        #expect(RemoteFile(response, at: link, from: link, headers: [:]).name == name)
    }

    @Test(arguments: [
        ("https://accounts.google.com/ServiceLogin?service=wise&continue=https://drive.google.com/open", true, true),
        ("https://accounts.google.com/v3/signin/identifier?continue=https://drive.google.com/open", true, true),
        ("https://ACCOUNTS.google.com/v3/signin/identifier", true, true),
        ("https://www.dropbox.com/login?cont=%2Fhome", false, true),
        // Dropbox asks for a sign-in right there, without leading to another address.
        ("https://www.dropbox.com/scl/fi/abc123/a.zip?dl=0", false, false),
        ("https://drive.google.com/file/d/1AbCdEfGhIjKlMnOpQrStUvWxYz_-1234/view", false, false),
        ("https://accounts.google.com.example.com/v3/signin/identifier", false, true),
        ("https://example.com/accounts.google.com", false, false),
    ])
    func knowsWhereGoogleAsksForASignIn(link: String, isGoogles: Bool, isSignIn: Bool) throws {
        let page = try #require(URL(string: link))
        #expect(page.isGoogleSignIn == isGoogles)
        #expect(page.looksLikeSignIn == isSignIn)
    }
}
