import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Engine
@testable import Sites

/// The aria2 that ships in the app. Build it with Tools/build-aria2.sh.
let aria2 = URL(filePath: #filePath).deletingLastPathComponent()
    .appending(path: "../../../../build/aria2/aria2c").standardizedFileURL

/// Runs a test in a new folder and deletes it afterwards.
func withTemporaryFolder<Result>(
    isolation: isolated (any Actor)? = #isolation, _ body: (URL) async throws -> Result
) async throws -> Result {
    let folder = FileManager.default.temporaryDirectory.appending(path: "DownloadKitTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    return try await body(folder)
}

func contents(of folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted()
}

/// Waits until something is true, for at most 20 seconds.
func wait(
    for what: Comment, isolation: isolated (any Actor)? = #isolation, until isTrue: () throws -> Bool
) async throws {
    let deadline = ContinuousClock.now + .seconds(20)
    while try !isTrue() {
        try #require(ContinuousClock.now < deadline, "Gave up waiting for \(what)")
        try await Task.sleep(for: .milliseconds(50))
    }
}

/// A list with an engine of its own, a folder to save in, and the test server as its site.
@MainActor struct Setup {
    let server: TestServer
    let engine: DownloadEngine
    let site: Site
    let sites: SiteList
    let list: DownloadList
    let folder: URL

    /// The only download in the list.
    var download: Download {
        get throws {
            try #require(list.downloads.count == 1)
            return list.downloads[0]
        }
    }

    var files: [String] { (try? contents(of: folder)) ?? ["The folder can't be read"] }

    func link(_ path: String) -> URL { server.address.appending(path: path) }

    func waitForEnd() async throws -> Download.State {
        try await wait(for: "the download to end") { try !download.isActive }
        return try download.state
    }

    /// Waits for a download that should fail, and returns the reason it gives.
    func waitForFailure() async throws -> String {
        guard case .failed(let reason) = try await waitForEnd() else {
            Issue.record("It should fail")
            return ""
        }
        return reason
    }

    /// Lets a download get going, so there is something to interrupt.
    func waitForProgress(_ bytes: Int = 1 << 20) async throws {
        try await wait(for: "some of the file to arrive") { try download.bytesDone >= bytes }
    }

    /// Opens a page in the site's browser, which signs in and clicks the download link by itself.
    func fileChosen(on page: URL) async throws -> RemoteFile {
        var chosen: RemoteFile?
        let browser = SiteBrowser(site: site, in: sites) { file, _ in chosen = file }
        browser.open(page)
        try await wait(for: "the browser to catch the download") { chosen != nil }
        #expect(browser.problem == nil)
        return try #require(chosen)
    }

    /// Waits for the download to finish, and checks that the folder holds nothing but the complete file.
    func expectFile(
        named name: String = TestServer.fileName, isVerified: Bool = false, at place: SourceLocation = #_sourceLocation
    ) async throws {
        let end = try await waitForEnd()
        try #require(end == .finished(isVerified: isVerified), sourceLocation: place)
        #expect(files == [name], sourceLocation: place)
        #expect(try hash(of: folder.appending(path: name)) == SHA256.hash(data: server.file), sourceLocation: place)
    }
}

/// Per connection. At full speed on one Mac, megabytes are already on their way when aria2 closes a connection,
/// so counting what was sent would say little about what was downloaded twice.
let realisticSpeed = 2 << 20

func hash(of file: URL) throws -> SHA256.Digest {
    SHA256.hash(data: try Data(contentsOf: file))
}

/// A site as they come, except that it lists checksums the way Hugging Face does.
func testSite(
    at server: TestServer, cookies: Set<String>? = nil, signInCookies: Set<String>? = nil,
    checksums: Site.Checksums? = .inRedirect, collections: Site.Collections? = nil
) -> Site {
    Site(
        id: UUID(), name: "Test", homePage: server.address.appending(path: "login"),
        hosts: [server.address.shortHost], downloadCookies: cookies, signInCookies: signInCookies,
        checksums: checksums, collections: collections
    )
}

@MainActor func withSetup(
    fileSize: Int = 8 << 20, file: Data? = nil, cookies: Set<String>? = nil, signInCookies: Set<String>? = nil,
    checksums: Site.Checksums? = .inRedirect, collections: Site.Collections? = nil,
    triesAgain: Bool = false, now: @escaping () -> Date = { Date() }, _ body: (Setup) async throws -> Void
) async throws {
    try await withTemporaryFolder { folder in
        let server = try await TestServer(fileSize: fileSize, file: file)
        let site = testSite(
            at: server, cookies: cookies, signInCookies: signInCookies, checksums: checksums, collections: collections
        )
        let sites = SiteList(builtIn: [site], savedAt: nil)
        let engine = DownloadEngine(program: aria2)
        var settings = DownloadSettings()
        settings.triesAgain = triesAgain
        let setup = Setup(
            server: server, engine: engine, site: site, sites: sites,
            list: DownloadList(
                engine: engine, sites: sites, settings: settings, savedAt: nil, retryDelay: .milliseconds(200),
                clockInterval: .milliseconds(100), now: now
            ),
            folder: folder
        )
        await setup.list.startEngine()
        #expect(setup.list.engineState == .ready(version: "1.37.0"))
        try await body(setup)
        await setup.list.stopEngine()
    }
}

func sha256Text(of data: Data) -> String { SHA256.hash(data: data).hex }

/// A ZIP file with a folder in it. What is in there is random, so that it doesn't get any smaller.
func archiveOfPhotos() async throws -> Data {
    try await withTemporaryFolder { folder in
        let inside = folder.appending(path: "Photos")
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
        for name in ["one.jpg", "two.jpg"] {
            try Data((0..<1_000_000).map { _ in .random(in: 0...255) }).write(to: inside.appending(path: name))
        }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--keepParent", inside.path(percentEncoded: false), folder.appending(path: "a.zip").path(percentEncoded: false)]
        try process.run()
        process.waitUntilExit()
        return try Data(contentsOf: folder.appending(path: "a.zip"))
    }
}
