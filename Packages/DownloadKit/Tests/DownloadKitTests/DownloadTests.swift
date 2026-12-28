import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Engine
@testable import Sites

/// A list with an engine of its own, a folder to save in, and the test server as its site.
@MainActor private struct Setup {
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
        let browser = SiteBrowser(site: site, in: sites) { chosen = $0 }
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
private let realisticSpeed = 2 << 20

private func hash(of file: URL) throws -> SHA256.Digest {
    SHA256.hash(data: try Data(contentsOf: file))
}

/// A site as they come, except that it lists checksums the way Hugging Face does.
private func testSite(at server: TestServer, cookies: Set<String>? = nil) -> Site {
    Site(
        id: UUID(), name: "Test", homePage: server.address.appending(path: "login"),
        hosts: [server.address.shortHost], downloadCookies: cookies, checksums: .inRedirect
    )
}

@MainActor private func withSetup(
    fileSize: Int = 8 << 20, cookies: Set<String>? = nil, _ body: (Setup) async throws -> Void
) async throws {
    try await withTemporaryFolder { folder in
        let server = try await TestServer(fileSize: fileSize)
        let site = testSite(at: server, cookies: cookies)
        let sites = SiteList(builtIn: [site], savedAt: nil)
        let engine = DownloadEngine(program: aria2)
        let setup = Setup(
            server: server, engine: engine, site: site, sites: sites,
            list: DownloadList(engine: engine, sites: sites, savedAt: nil, retryDelay: .milliseconds(200)), folder: folder
        )
        await setup.list.startEngine()
        #expect(setup.list.engineState == .ready(version: "1.37.0"))
        try await body(setup)
        await setup.list.stopEngine()
    }
}

@MainActor @Suite struct PastedLinkTests {
    @Test func savesTheFile() async throws {
        try await withSetup { it in
            it.list.add(it.link("public"), to: it.folder)
            try await it.expectFile()
            let file = try #require(try it.download.file)
            #expect(file.lastPathComponent == TestServer.fileName)
            let quarantine = try file.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties
            #expect(quarantine != nil, "macOS should treat the file as downloaded")
        }
    }

    @Test func aWebPageNeedsAChoice() async throws {
        try await withSetup { it in
            it.list.add(it.link("page"), to: it.folder)
            #expect(try await it.waitForEnd() == .needsChoice)
            #expect(it.files.isEmpty)

            // The file that someone then picks takes the place of the page.
            let file = RemoteFile(source: it.link("public"), link: it.link("public"), name: "a.zip")
            it.list.add(file, from: it.site, to: it.folder, for: try it.download.id)
            try await it.expectFile(named: "a.zip")
        }
    }

    @Test func aFileBehindASignInWaitsForIt() async throws {
        try await withSetup { it in
            it.list.add(it.link("get"), to: it.folder)
            #expect(try await it.waitForEnd() == .needsSignIn)
            #expect(it.files.isEmpty)

            let id = try it.download.id
            it.list.add(try await it.fileChosen(on: it.link("get")), from: it.site, to: it.folder, for: id)
            try await it.expectFile()
        }
    }

    @Test func aMissingFileSaysSo() async throws {
        try await withSetup { it in
            it.list.add(it.link("nothing"), to: it.folder)
            let reason = try await it.waitForFailure()
            #expect(reason.contains("doesn't have this file"))
        }
    }

    @Test func aFileThatDoesNotFitSaysSo() async throws {
        try await withSetup { it in
            let link = it.link("public")
            it.list.add(RemoteFile(source: link, link: link, name: "a.zip", size: 1 << 60), from: it.site, to: it.folder)
            let reason = try await it.waitForFailure()
            #expect(reason.contains("the disk has only"))
            #expect(it.files.isEmpty)
        }
    }

    @Test func theSameLinkTwiceIsOneDownload() async throws {
        try await withSetup { it in
            it.list.add(it.link("public"), to: it.folder)
            it.list.add(it.link("public"), to: it.folder)
            try await it.expectFile()
        }
    }

    @Test func twoFilesWithOneNameAreKeptApart() async throws {
        try await withSetup { it in
            it.list.add(it.link("public"), to: it.folder)
            it.list.add(it.link("signed"), to: it.folder)
            try await wait(for: "both to finish") { it.list.downloads.allSatisfy(\.isFinished) }
            let names = it.files
            #expect(names == ["My Big File 2.zip", "My Big File.zip"])
            for name in names {
                #expect(try hash(of: it.folder.appending(path: name)) == SHA256.hash(data: it.server.file))
            }
        }
    }

    @Test func cookiesStayWithTheirSite() async throws {
        try await withSetup { it in
            _ = try await it.fileChosen(on: it.site.homePage)
            it.list.add(it.link("elsewhere"), to: it.folder)
            #expect(try await it.waitForEnd() == .finished(isVerified: false))
            let port = it.server.address.port!
            let toSite = it.server.requests.filter { $0.path == "/elsewhere" }
            let toOther = it.server.requests.filter { $0.headers["host"] == "localhost:\(port)" }
            #expect(toSite.contains { $0.headers["cookie"]?.contains("session=") == true })
            #expect(toOther.count > 1)
            #expect(toOther.allSatisfy { $0.headers["cookie"] == nil })
        }
    }
}

@MainActor @Suite struct BrowserTests {
    @Test func catchesADownloadBehindASignIn() async throws {
        try await withSetup { it in
            let file = try await it.fileChosen(on: it.site.homePage)
            #expect(file.source == URL(string: "/get?id=42", relativeTo: it.server.address)?.absoluteURL)
            #expect(file.link == it.link("files/42"))
            #expect(file.name == TestServer.fileName)
            #expect(file.size == Int64(it.server.file.count))
            #expect(file.headers["Cookie"]?.contains("session=1") == true)
            #expect(file.headers["User-Agent"]?.contains("AppleWebKit") == true)
            #expect(file.headers["Referer"]?.hasPrefix(it.server.address.absoluteString) == true)
        }
    }

    @Test func signingInHelpsEveryDownloadThatWaitsForIt() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = realisticSpeed }
            it.list.add(it.link("files/42"), to: it.folder)
            #expect(try await it.waitForEnd() == .needsSignIn)
            let file = try await it.fileChosen(on: it.site.homePage)
            it.list.add(file, from: it.site, to: it.folder)
            it.list.add(file, from: it.site, to: it.folder)
            #expect(it.list.downloads.count == 2, "Clicking twice should not download it twice")
            try await wait(for: "both to finish") { it.list.downloads.allSatisfy(\.isFinished) }
        }
    }

    @Test func passesOnOnlyTheCookiesASiteNeeds() async throws {
        try await withSetup(cookies: ["session"]) { it in
            let file = try await it.fileChosen(on: it.site.homePage)
            #expect(file.headers["Cookie"] == "session=1")
        }
    }

    @Test func savesWhatWasChosen() async throws {
        try await withSetup { it in
            it.list.add(try await it.fileChosen(on: it.site.homePage), from: it.site, to: it.folder)
            try await it.expectFile()
        }
    }

    @Test func refusesASignInPageInPlaceOfTheFile() async throws {
        try await withSetup { it in
            let size = Int64(it.server.file.count)
            let file = RemoteFile(source: it.link("get"), link: it.link("files/42"), name: "Xcode.xip", size: size)
            it.list.add(file, from: it.site, to: it.folder)
            let end = try await it.waitForEnd()
            #expect(end == .needsSignIn)
            #expect(it.files.isEmpty)
        }
    }

    @Test func signingInAgainContinuesADownload() async throws {
        try await withSetup(fileSize: 24 << 20) { it in
            it.server.change {
                $0.allowance = 9 << 20
                $0.bytesPerSecond = realisticSpeed
            }
            it.list.add(try await it.fileChosen(on: it.site.homePage), from: it.site, to: it.folder)
            #expect(try await it.waitForEnd() == .needsSignIn)
            #expect(try it.download.bytesDone > 4 << 20)
            #expect(it.files == ["My Big File.zip.part", "My Big File.zip.part.aria2"])

            // Another one from the same site has the same trouble.
            it.list.add(it.link("files/42"), to: it.folder)
            try await wait(for: "the second to need a sign-in") { it.list.downloads[0].state == .needsSignIn }

            it.server.change { $0.allowance = nil }
            it.list.add(try await it.fileChosen(on: it.list.downloads[1].link), from: it.site, to: it.folder)
            try await wait(for: "both to finish") { it.list.downloads.allSatisfy(\.isFinished) }
            for name in it.files {
                #expect(try hash(of: it.folder.appending(path: name)) == SHA256.hash(data: it.server.file))
            }
            #expect(it.server.bytesSent < it.server.file.count * 9 / 4, "The first should not start over")
        }
    }
}

@MainActor @Suite struct InterruptionTests {
    @Test func pausesAndContinues() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 256 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            it.list.pauseAll()
            #expect(try it.download.state == .paused)
            #expect(it.files == ["My Big File.zip.part", "My Big File.zip.part.aria2"])
            try await Task.sleep(for: .milliseconds(400))
            let sent = it.server.bytesSent
            try await Task.sleep(for: .milliseconds(400))
            #expect(it.server.bytesSent == sent, "Nothing should arrive during a pause")
            #expect(try it.download.state == .paused)

            it.server.change { $0.bytesPerSecond = realisticSpeed }
            it.list.resumeAll()
            try await it.expectFile()
            #expect(it.server.bytesSent < it.server.file.count * 5 / 4, "It should not start over")
        }
    }

    @Test func aQuickPauseAndResumeDoesNoHarm() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 512 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            let id = try it.download.id
            for _ in 0..<12 {
                try await Task.sleep(for: .milliseconds(.random(in: 0...120)))
                it.list.pause(id)
                it.list.resume(id)
            }
            it.server.change { $0.bytesPerSecond = nil }
            try await it.expectFile()
        }
    }

    @Test func startsOverWhenTheFileHasChanged() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 256 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            it.list.pause(try it.download.id)
            it.server.replaceFile()
            it.server.change { $0.bytesPerSecond = nil }
            it.list.resume(try it.download.id)
            try await it.expectFile()
        }
    }

    @Test(arguments: [true, false])
    func startsOverWhenTheServerCannotContinue(sendsLength: Bool) async throws {
        try await withSetup { it in
            it.server.change {
                $0.supportsRanges = false
                $0.sendsLength = sendsLength
                $0.bytesPerSecond = 4 << 20
            }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            #expect(try it.download.bytesTotal == (sendsLength ? Int64(it.server.file.count) : nil))
            it.list.pause(try it.download.id)
            it.server.change { $0.bytesPerSecond = nil }
            it.list.resume(try it.download.id)
            try await it.expectFile()
        }
    }

    @Test func keepsWhatIsHereIfTheServerUsuallyContinues() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 512 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            it.list.pause(try it.download.id)
            it.server.change { $0.forgetsRanges = true }
            it.list.resume(try it.download.id)
            let reason = try await it.waitForFailure()
            #expect(reason.contains("didn't continue"))
            #expect(try it.download.bytesDone > 0)
            #expect(it.files == ["My Big File.zip.part", "My Big File.zip.part.aria2"])

            it.server.change { $0.forgetsRanges = false }
            it.list.resume(try it.download.id)
            try await it.expectFile()
        }
    }

    @Test func getsAFreshLinkWhenASignedOneExpires() async throws {
        try await withSetup(fileSize: 24 << 20) { it in
            it.server.change {
                $0.allowance = 6 << 20
                $0.bytesPerSecond = realisticSpeed
            }
            it.list.add(it.link("signed"), to: it.folder)
            try await it.expectFile()
            #expect(it.server.bytesSent < it.server.file.count * 5 / 4, "It should not start over")
        }
    }

    @Test func waitsForALostConnection() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 256 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            it.server.change { $0.isDown = true }
            try await wait(for: "it to notice") { try it.download.state == .offline }
            it.server.change {
                $0.isDown = false
                $0.bytesPerSecond = nil
            }
            try await it.expectFile()
        }
    }

    @Test func carriesOnAfterAnEngineCrash() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 256 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            kill(try #require(await it.engine.processID), SIGKILL)
            it.server.change { $0.bytesPerSecond = nil }
            try await it.expectFile()
            #expect(it.list.engineState == .ready(version: "1.37.0"))
        }
    }

    @Test func removingAnUnfinishedDownloadDeletesItsFiles() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 64 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress(1)
            #expect(it.files == ["My Big File.zip.part", "My Big File.zip.part.aria2"])
            it.list.remove(try it.download.id)
            #expect(it.list.downloads.isEmpty)
            try await wait(for: "the files to go") { it.files.isEmpty }
        }
    }

    @Test func quittingIsQuickAndKeepsUnfinishedFiles() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 64 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress(1)
            let time = await ContinuousClock().measure { await it.list.stopEngine() }
            #expect(time < .seconds(2))
            #expect(it.files == ["My Big File.zip.part", "My Big File.zip.part.aria2"])
        }
    }
}

@MainActor @Suite struct ChecksumTests {
    @Test func verifiesAFile() async throws {
        try await withSetup { it in
            let checksum = SHA256.hash(data: it.server.file).map { String(format: "%02x", $0) }.joined()
            it.server.change { $0.checksum = "\"\(checksum)\"" }
            it.list.add(it.link("resolve"), to: it.folder)
            try await it.expectFile(isVerified: true)
        }
    }

    @Test func refusesADamagedFile() async throws {
        try await withSetup { it in
            it.server.change { $0.checksum = String(repeating: "0", count: 64) }
            it.list.add(it.link("resolve"), to: it.folder)
            let reason = try await it.waitForFailure()
            #expect(reason.contains("damaged"))
            #expect(it.files.isEmpty)

            // Trying again downloads it from the start.
            it.server.change { $0.checksum = "" }
            it.list.resume(try it.download.id)
            try await it.expectFile()
        }
    }
}

@MainActor @Suite struct SettingsTests {
    /// How many times aria2 asked for the file. Each connection asks at least once.
    private func connections(to server: TestServer) -> Int {
        server.requests.filter { $0.headers["want-digest"] != nil }.count
    }

    @Test(arguments: [1, 3, 16])
    func usesTheChosenNumberOfConnections(number: Int) async throws {
        try await withSetup(fileSize: 24 << 20) { it in
            it.server.change { $0.bytesPerSecond = 1 << 20 }
            it.list.settings.connectionsPerFile = number
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress(1)
            try await Task.sleep(for: .milliseconds(600))
            // With many, some are done with their part early and take over another.
            #expect(number == 16 ? connections(to: it.server) >= 16 : connections(to: it.server) == number)
        }
    }

    @Test func startsOnlySoManyAtOnce() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 64 << 10 }
            it.list.settings.downloadsAtOnce = 1
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress(1)
            it.list.add(it.link("signed"), to: it.folder)
            try await wait(for: "the second to queue") { it.list.downloads[0].state == .queued }
            #expect(it.list.downloads[1].state == .downloading)

            // This one doesn't have to wait for the next download.
            it.list.settings.downloadsAtOnce = 2
            try await wait(for: "the second to start") { it.list.downloads[0].state == .downloading }
        }
    }

    @Test func limitsTheSpeed() async throws {
        try await withSetup { it in
            it.list.settings.bytesPerSecond = 2 << 20
            try await Task.sleep(for: .milliseconds(100))
            it.list.add(it.link("public"), to: it.folder)
            let time = try await ContinuousClock().measure { try await it.expectFile() }
            #expect(time > .seconds(2.5), "8 MB at 2 MB/s should take about 4 seconds")
        }
    }

    @Test func passesOnExtraOptions() async throws {
        try await withSetup(fileSize: 24 << 20) { it in
            it.server.change { $0.bytesPerSecond = 1 << 20 }
            it.list.settings.engineOptions = """
                # A comment
                --split=2
                 max-tries = 10

                """
            try await Task.sleep(for: .milliseconds(200))
            #expect(it.list.optionsProblem == nil)
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress(1)
            try await Task.sleep(for: .milliseconds(600))
            #expect(connections(to: it.server) == 2, "Extra options should win")
        }
    }

    @Test(arguments: [
        ("split=many", "aria2 doesn't accept this value for “split”."),
        ("max-connection-per-server=40", "aria2 doesn't accept this value for “max-connection-per-server”."),
        ("splitt=4", "aria2 doesn't know “splitt”, or can't set it for a single download."),
        ("disk-cache=64M", "aria2 doesn't know “disk-cache”, or can't set it for a single download."),
        ("on-download-complete=/bin/ls", "aria2 doesn't know “on-download-complete”, or can't set it for a single download."),
        ("timeout", "“timeout” needs a value, as in timeout=value."),
        ("timeout=", "“timeout” needs a value, as in timeout=value."),
        ("max-tries=10\ndir=/tmp", "The app sets “dir” itself, so it can't be changed here."),
        ("always-resume=false", "The app sets “always-resume” itself, so it can't be changed here."),
    ])
    func explainsWhatIsWrongWithAnOptionAndCarriesOn(text: String, problem: String) async throws {
        try await withSetup { it in
            it.list.settings.engineOptions = text
            try await wait(for: "aria2 to look at it") { it.list.optionsProblem != nil }
            #expect(it.list.optionsProblem == problem)
            it.list.add(it.link("public"), to: it.folder)
            try await it.expectFile()
            it.list.settings.engineOptions = ""
            try await wait(for: "the problem to go") { it.list.optionsProblem == nil }
        }
    }

    @Test func settingsAreInPlaceWhenDownloadsContinueAtLaunch() async throws {
        try await withSetup { it in
            var settings = DownloadSettings()
            settings.downloadsAtOnce = 1
            settings.engineOptions = "nonsense=1"
            let list = DownloadList(engine: DownloadEngine(program: aria2), sites: it.sites, settings: settings, savedAt: nil)
            it.server.change { $0.bytesPerSecond = 64 << 10 }
            list.add(it.link("public"), to: it.folder)
            list.add(it.link("signed"), to: it.folder)
            try await wait(for: "one to start and one to queue") {
                Set(list.downloads.map(\.state)) == [.downloading, .queued]
            }
            #expect(list.optionsProblem?.contains("nonsense") == true)
            await list.stopEngine()
        }
    }

    @Test func aFolderOnAMissingDiskSaysSo() async throws {
        try await withSetup { it in
            it.list.add(it.link("public"), to: URL(filePath: "/Volumes/Not Connected/Downloads"))
            let reason = try await it.waitForFailure()
            #expect(reason.contains("“Downloads” isn't there"))
        }
    }

    @Test func makesAFolderThatIsMissing() async throws {
        try await withSetup { it in
            let folder = it.folder.appending(path: "new/folder")
            it.list.add(it.link("public"), to: folder)
            _ = try await it.waitForEnd()
            let names = try contents(of: folder)
            #expect(names == [TestServer.fileName])
        }
    }
}

@MainActor @Suite struct SavedListTests {
    @Test func continuesAfterARelaunch() async throws {
        try await withSetup { it in
            let saved = it.folder.appending(path: "list/Downloads.json")
            try FileManager.default.createDirectory(at: saved.deletingLastPathComponent(), withIntermediateDirectories: true)
            let files = it.folder.appending(path: "files")
            try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)

            let first = DownloadList(engine: DownloadEngine(program: aria2), sites: it.sites, savedAt: saved)
            await first.startEngine()
            it.server.change { $0.bytesPerSecond = realisticSpeed }
            first.add(it.link("signed"), to: files)
            try await wait(for: "the first to finish") { first.downloads[0].isFinished }
            it.server.change { $0.bytesPerSecond = 256 << 10 }
            first.add(try await it.fileChosen(on: it.site.homePage), from: it.site, to: files)
            try await wait(for: "the second to have a name") { first.downloads[0].fileName != nil }
            first.add(it.link("public"), to: files)
            try await wait(for: "the others to get going") { first.downloads.allSatisfy { $0.bytesDone > 1 << 20 } }
            first.pause(first.downloads[0].id)
            await first.stopEngine()

            let text = try String(contentsOf: saved, encoding: .utf8)
            #expect(!text.contains("session"), "Cookies must not end up on disk")

            let second = DownloadList(engine: DownloadEngine(program: aria2), sites: it.sites, savedAt: saved)
            #expect(second.downloads.map(\.name) == ["My Big File 3.zip", "My Big File 2.zip", "My Big File.zip"])
            #expect(second.downloads.map(\.isActive) == [false, true, false])
            #expect(second.downloads[0].state == .paused)
            it.server.change { $0.bytesPerSecond = realisticSpeed }
            await second.startEngine()
            try await wait(for: "the second to finish") { second.downloads[1].isFinished }
            #expect(second.downloads[0].state == .paused)
            second.resumeAll()
            try await wait(for: "the third to finish") { second.downloads[0].isFinished }
            for name in try contents(of: files) {
                #expect(try hash(of: files.appending(path: name)) == SHA256.hash(data: it.server.file))
            }
            #expect(it.server.bytesSent < it.server.file.count * 7 / 2, "Nothing should start over")
            second.removeFinished()
            #expect(second.downloads.isEmpty)
            #expect(try contents(of: files).count == 3)
            await second.stopEngine()
        }
    }
}

@Suite struct FileNameTests {
    @Test(arguments: [
        ("Xcode 27.xip", "Xcode 27.xip"),
        ("../../etc/passwd", "-..-etc-passwd"),
        ("a:b/c\n.zip", "a-b-c-.zip"),
        (".hidden", "hidden"),
        ("  ", "Download"),
        ("", "Download"),
    ])
    func makesNamesSafe(name: String, expected: String) {
        #expect(safeFileName(name) == expected)
    }

    @Test func shortensLongNamesAndKeepsTheEnding() {
        let name = safeFileName(String(repeating: "é", count: 300) + ".zip")
        #expect(name.hasSuffix(".zip"))
        #expect((name + ".part.aria2").utf8.count <= 255)
    }

    @Test func neverReusesANameInTheFolder() async throws {
        try await withTemporaryFolder { folder in
            for name in ["a.zip", "a 2.zip.part", "b"] { try Data().write(to: folder.appending(path: name)) }
            #expect(unusedFileName("a.zip", in: folder) == "a 3.zip")
            #expect(unusedFileName("b", in: folder) == "b 2")
            #expect(unusedFileName("c.zip", in: folder) == "c.zip")
            #expect(unusedFileName("c.zip", in: folder, reserved: ["C.zip"]) == "c 2.zip")
        }
    }
}
