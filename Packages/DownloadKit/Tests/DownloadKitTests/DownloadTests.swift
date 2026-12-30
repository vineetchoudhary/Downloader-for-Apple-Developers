import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Engine
@testable import Sites

extension Setup {
    /// After a pause, aria2 takes a moment to hang up. Its notes alone don't say that, because it also saves them every ten
    /// seconds.
    fileprivate func waitForSilence(in folder: URL) async throws {
        var sent = server.bytesSent, silentSince = ContinuousClock.now
        try await wait(for: "aria2 to let go") {
            if server.bytesSent != sent { (sent, silentSince) = (server.bytesSent, .now) }
            return try silentSince.duration(to: .now) > .milliseconds(500) && contents(of: folder).contains { $0.hasSuffix(".aria2") }
        }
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

    @Test func asksForASignInOnlyWhereThereAreAccounts() async throws {
        try await withSetup { it in
            it.server.change { $0.allowance = 0 }
            let refused = it.link("signed/used-up")
            let answer = try await it.sites.lookUp(refused, as: it.site)
            #expect(answer == .signIn)
            let open = Site(id: UUID(), name: "Files", homePage: it.server.address, hosts: [], signInCookies: [])
            await #expect(throws: LinkProblem.refused) { _ = try await it.sites.lookUp(refused, as: open) }
        }
    }

    @Test(arguments: [
        (["session"], .signedIn), (["another"], .onlyCookies), ([], .onlyCookies), (nil, .onlyCookies),
    ] as [(Set<String>?, SiteList.Visit)])
    func knowsWhereSomeoneIsSignedIn(signInCookies: Set<String>?, visit: SiteList.Visit) async throws {
        try await withSetup(signInCookies: signInCookies) { it in
            await it.sites.updateVisits()
            #expect(it.sites.visits.isEmpty)
            _ = try await it.fileChosen(on: it.site.homePage)
            // The browser makes the list look after every page.
            try await wait(for: "the list to notice") { it.sites.visits[it.site.id] == visit }

            // A page that asks for a sign-in knows better than the cookies.
            await it.sites.didOpen(it.link("login"), of: it.site)
            #expect(it.sites.visits[it.site.id] == .onlyCookies)
            await it.sites.didOpen(it.link("home"), of: it.site)
            #expect(it.sites.visits[it.site.id] == visit)

            await it.sites.signOut(of: it.site)
            #expect(it.sites.visits.isEmpty)
            await it.sites.updateVisits()
            #expect(it.sites.visits.isEmpty)
        }
    }

    @Test func signingOutForgetsTheCookies() async throws {
        try await withSetup { it in
            func names() async -> Set<String> {
                Set(await it.sites.store(for: it.site).httpCookieStore.allCookies().map(\.name))
            }
            let file = try await it.fileChosen(on: it.site.homePage)
            #expect(await names() == ["session", "profile"])
            #expect(try await it.sites.lookUp(file.source, as: it.site) != .signIn)
            await it.sites.signOut(of: it.site)
            #expect(await names() == [])
            #expect(try await it.sites.lookUp(file.source, as: it.site) == .signIn)
            #expect(it.sites.inSidebar == [it.site])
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

    /// By then, the app knows what the file is called. Going on after a pause is no new start.
    @Test func saysWhenADownloadStarts() async throws {
        try await withSetup { it in
            var names: [String] = []
            it.list.didStart = { names.append($0.name) }
            it.server.change { $0.bytesPerSecond = 256 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            // At first, there is no speed yet.
            try await wait(for: "a speed") { it.list.timeLeft != nil }
            #expect(names == [TestServer.fileName])
            #expect(it.list.timeLeft.map { (0.01...120).contains($0) } == true)
            let id = try it.download.id
            it.list.pause(id)
            #expect(it.list.timeLeft == nil)
            it.server.change { $0.bytesPerSecond = nil }
            it.list.resume(id)
            try await it.expectFile()
            #expect(names.count == 1)
            #expect(it.list.timeLeft == nil)
        }
    }

    /// Someone who comes back to the site would get the same file again and again, and never see a page.
    @Test func aPageForSigningInIsNoneToComeBackTo() async throws {
        try await withSetup(signInCookies: ["session"]) { it in
            var files = 0
            let browser = SiteBrowser(site: it.site, in: it.sites) { _, _ in files += 1 }
            browser.open(it.link("page"))
            try await wait(for: "the page") { browser.address?.path() == "/page" && !browser.view.isLoading }
            browser.open(it.link("private"))
            try await wait(for: "the file") { files == 1 }
            #expect(browser.address?.path() == "/login")
            browser.view.reload()
            try await wait(for: "the same file") { files == 2 }

            #expect(browser.isUsedUp)
            #expect(browser.pageBefore == it.link("page"))
            try await wait(for: "the list to notice the sign-in") { it.sites.visits[it.site.id] == .signedIn }
            browser.open(it.link("page"))
            try await wait(for: "the page") { browser.address?.path() == "/page" && !browser.view.isLoading }
            #expect(!browser.isUsedUp)
        }
    }

    /// Some sites have an address for signing in that says nothing about it.
    @Test(arguments: [true, false])
    func knowsWhatAPageWasOpenedFor(isToSignIn: Bool) async throws {
        try await withSetup { it in
            it.server.change {
                $0.pages["/account"] = .init(
                    "<form method=post action='/login?next=/private'></form><script>document.forms[0].submit()</script>", type: "text/html"
                )
            }
            var hasFile = false
            let browser = SiteBrowser(site: it.site, in: it.sites) { _, _ in hasFile = true }
            browser.open(it.link("account"), toSignIn: isToSignIn)
            try await wait(for: "the file") { hasFile }
            #expect(browser.isUsedUp == isToSignIn)
        }
    }

    @Test func comesBackToAPageWhereSomeoneClicked() async throws {
        try await withSetup { it in
            // The name of this page has "sso" in it, but nobody signs in here.
            it.server.change {
                $0.pages["/crossover"] = .init("<a href=/public>Get</a><script>document.links[0].click()</script>", type: "text/html")
            }
            var hasFile = false
            let browser = SiteBrowser(site: it.site, in: it.sites) { _, _ in hasFile = true }
            browser.open(it.link("crossover"), toSignIn: true)
            try await wait(for: "the file") { hasFile }
            #expect(!browser.isUsedUp)
        }
    }

    /// Whoever is still signed in gets the file without seeing any page. There would be nothing to see later, either.
    @Test func aLinkStraightToAFileLeavesNoPage() async throws {
        try await withSetup { it in
            var hasFile = false
            let browser = SiteBrowser(site: it.site, in: it.sites) { _, _ in hasFile = true }
            browser.open(it.link("public"))
            try await wait(for: "the file") { hasFile }
            #expect(browser.address == nil)
            #expect(browser.isUsedUp)
            #expect(browser.pageBefore == nil)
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
            // aria2 takes a moment to hang up, above all on a busy Mac.
            var sent = it.server.bytesSent
            var quietSince = ContinuousClock.now
            try await wait(for: "the transfer to stop") {
                if it.server.bytesSent != sent { (sent, quietSince) = (it.server.bytesSent, .now) }
                return quietSince.duration(to: .now) > .milliseconds(500)
            }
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

    /// By then, aria2 has deleted its notes about the file. The app looks only twice a second, so someone can be faster.
    @Test(arguments: [true, false]) func aPauseAfterTheLastByteLosesNothing(hasChecksum: Bool) async throws {
        try await withSetup { it in
            it.list.add(it.link("public"), to: it.folder)
            let id = try it.download.id
            if hasChecksum { it.list.expect(Checksum(kind: .sha256, value: sha256Text(of: it.server.file)), for: id) }
            try await wait(for: "the last byte") { it.server.bytesSent >= it.server.file.count }
            try await Task.sleep(for: .milliseconds(100))
            // On a busy Mac, the pause can come too late for this, or too early. Then aria2 keeps its notes.
            if try !it.download.isComplete { it.list.pause(id) }
            try await wait(for: "aria2 to let go") { try it.download.isFinished || it.files.contains { $0.hasSuffix(".aria2") } }
            it.list.resume(id)
            try await wait(for: "the end") { try it.download.isFinished }
            try await it.expectFile(isVerified: hasChecksum)
            // At this speed, some of it is always on its way for nothing.
            #expect(it.server.bytesSent < it.server.file.count * 7 / 4, "It should not start over")
        }
    }

    @Test func quittingAfterTheLastByteLosesNothing() async throws {
        try await withSetup { it in
            let saved = it.folder.appending(path: "list.json"), files = it.folder.appending(path: "files")
            let first = DownloadList(engine: DownloadEngine(program: aria2), sites: it.sites, savedAt: saved)
            await first.startEngine()
            first.add(it.link("public"), to: files)
            try await wait(for: "the last byte") { it.server.bytesSent >= it.server.file.count }
            try await Task.sleep(for: .milliseconds(100))
            await first.stopEngine()

            // What has happened while it was quitting has to be in the saved list, too.
            let second = DownloadList(engine: DownloadEngine(program: aria2), sites: it.sites, savedAt: saved)
            #expect(second.downloads[0].isFinished == first.downloads[0].isFinished)
            await second.startEngine()
            try await wait(for: "the end") { second.downloads[0].isFinished }
            let names = try contents(of: files)
            #expect(names == [TestServer.fileName])
            #expect(it.server.bytesSent < it.server.file.count * 7 / 4, "It should not start over")
            await second.stopEngine()
        }
    }

    /// An archive can be unpacked just then, or the last byte arrives.
    @Test func whatHappensWhileQuittingIsSaved() async throws {
        try await withSetup { it in
            let saved = it.folder.appending(path: "list.json"), checksum = Checksum(kind: .md5, value: String(repeating: "a", count: 32))
            it.server.change { $0.delay = .milliseconds(300) }
            // Without the engine, it is over in no time.
            let list = DownloadList(engine: DownloadEngine(program: aria2), sites: it.sites, savedAt: saved)
            list.add(it.link("public"), to: it.folder)
            let quitting = Task { await list.stopEngine() }
            await Task.yield()
            list.expect(checksum, for: list.downloads[0].id)
            await quitting.value
            let read = try JSONDecoder().decode([Download].self, from: Data(contentsOf: saved))
            #expect(read.map(\.wanted) == [checksum])
        }
    }

    @Test func startsOverWhenTheFileHasChanged() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 32 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            it.list.pause(try it.download.id)
            try await it.waitForSilence(in: it.folder)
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

    /// Only the first one to notice starts aria2 again. The others then ask that one about downloads that it doesn't know.
    @Test func allOfThemCarryOnAfterAnEngineCrash() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 64 << 10 }
            for name in ["a", "b", "c"] { it.list.add(it.link("pub/\(name)"), to: it.folder) }
            try await wait(for: "all to start") { it.list.downloads.allSatisfy { $0.bytesDone > 0 } }
            kill(try #require(await it.engine.processID), SIGKILL)
            let deadline = ContinuousClock.now + .seconds(20)
            while (try? await it.engine.start()) == nil, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
            it.server.change { $0.bytesPerSecond = nil }
            try await wait(for: "all to finish") { it.list.downloads.allSatisfy(\.isFinished) }
        }
    }

    /// Lists of files come with checksums. Of a nightly version, there is a new one each day.
    @Test func aNewVersionDoesNotNeedTheOldChecksum() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 32 << 10 }
            let file = FileList.File(path: "nightly.zip", link: it.link("public"), sha256: sha256Text(of: it.server.file))
            it.list.add([file], from: FileList(title: "Nightly", files: [file]), to: it.folder)
            try await it.waitForProgress()
            it.list.pause(try it.download.id)
            try await it.waitForSilence(in: it.folder)
            it.server.replaceFile()
            it.server.change { $0.bytesPerSecond = nil }
            it.list.resume(try it.download.id)
            try await it.expectFile(named: "nightly.zip")
        }
    }

    @Test func cancellingAndQuittingRightAfterThatLeavesNothingBehind() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 64 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress(1)
            it.list.remove(try it.download.id)
            await it.list.stopEngine()
            #expect(it.files.isEmpty)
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
            #expect(reason == "The disk “Not Connected” isn't connected. This download goes on as soon as it is.")
            #expect(try it.download.missingDisk == "Not Connected")
        }
    }

    /// Right after the login, the app can be faster than the disk.
    @Test func goesOnAsSoonAsTheDiskIsThere() async throws {
        try await withSetup(fileSize: 24 << 20) { it in
            // A link to a disk that isn't there stands in for the disk itself.
            let disk = it.folder.appending(path: "disk"), away = it.folder.appending(path: "away")
            try FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
            it.server.change { $0.bytesPerSecond = 256 << 10 }
            it.list.add(it.link("public"), to: disk)
            try await it.waitForProgress()
            let id = try it.download.id
            it.list.pause(id)
            try await it.waitForSilence(in: disk)
            try FileManager.default.moveItem(at: disk, to: away)
            try FileManager.default.createSymbolicLink(at: disk, withDestinationURL: URL(filePath: "/Volumes/\(UUID().uuidString)"))
            it.list.resume(id)
            // This one hasn't started yet.
            it.list.add(it.link("signed"), to: disk)
            try await wait(for: "both to say so") { it.list.downloads.allSatisfy { $0.waitsForDisk == true && !$0.isActive } }
            let kept = it.list.downloads[1].bytesDone
            #expect(kept > 0, "What has arrived isn't lost")

            it.server.change { $0.bytesPerSecond = nil }
            try FileManager.default.removeItem(at: disk)
            try FileManager.default.moveItem(at: away, to: disk)
            var least = kept
            try await wait(for: "both to finish") {
                least = min(least, it.list.downloads[1].bytesDone)
                return it.list.downloads.allSatisfy(\.isFinished)
            }
            #expect(least > kept / 2, "The first should not start over")
        }
    }

    private func size(of file: URL) throws -> (whole: Int, onDisk: Int) {
        let values = try file.resourceValues(forKeys: [.fileSizeKey, .fileAllocatedSizeKey])
        return (try #require(values.fileSize), try #require(values.fileAllocatedSize))
    }

    /// Otherwise, macOS fills the gaps between the connections with zeros.
    @Test func aFileTakesUpOnlyAsMuchRoomAsHasArrived() async throws {
        try await withSetup(fileSize: 24 << 20) { it in
            it.server.change { $0.bytesPerSecond = 64 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            let size = try size(of: it.download.unfinishedFile)
            #expect(size.whole == it.server.file.count)
            #expect(size.onDisk < it.server.file.count / 2)
        }
    }

    /// Version 3.2.0 didn't give a file its full size at the start.
    @Test func goesOnWithAFileThatHasNotItsFullSize() async throws {
        try await withSetup(fileSize: 24 << 20) { it in
            it.server.change { $0.bytesPerSecond = 256 << 10 }
            it.list.settings.engineOptions = "file-allocation=none"
            try await Task.sleep(for: .milliseconds(200))
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            it.list.pause(try it.download.id)
            #expect(try size(of: it.download.unfinishedFile).whole < it.server.file.count)
            it.list.settings.engineOptions = ""
            it.server.change { $0.bytesPerSecond = realisticSpeed }
            try await Task.sleep(for: .milliseconds(200))
            it.list.resume(try it.download.id)
            try await it.expectFile()
            #expect(it.server.bytesSent < it.server.file.count * 5 / 4, "It should not start over")
        }
    }

    @Test func leavesRoomForWhatIsOnItsWay() async throws {
        try await withSetup { it in
            it.list.freeSpace = { _ in 10_000_000 }
            it.server.change { $0.bytesPerSecond = 16 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress(1)
            it.list.add(it.link("signed"), to: it.folder)
            try await wait(for: "the second to fail") { !it.list.downloads[0].isActive }
            guard case .failed(let reason) = it.list.downloads[0].state else { throw CocoaError(.featureUnsupported) }
            #expect(reason.hasPrefix("This needs 8.4 MB, but the disk has only ") && reason.hasSuffix(" MB left for it."))
            // One that is paused doesn't take up any more.
            it.list.pause(it.list.downloads[1].id)
            it.list.resume(it.list.downloads[0].id)
            try await wait(for: "the second to start") { it.list.downloads[0].bytesDone > 0 }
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
    /// A later version can save something that this one doesn't know.
    @Test func anOddEntryDoesNotTakeTheOthersAlong() async throws {
        try await withTemporaryFolder { folder in
            let saved = folder.appending(path: "Downloads.json"), sites = SiteList(builtIn: [], savedAt: nil)
            @MainActor func names() -> [String] {
                DownloadList(engine: DownloadEngine(program: aria2), sites: sites, savedAt: saved).downloads.map(\.name)
            }
            func copies() throws -> [String] { try contents(of: folder).filter { $0 != "Downloads.json" } }
            #expect(names() == [])
            let good = ["a", "b", "c"].map { Download(link: URL(string: "https://example.com/\($0)")!, siteID: nil, folder: folder) }
            let list = try JSONEncoder().encode(good)
            try list.write(to: saved)
            #expect(names() == ["a", "b", "c"])
            #expect(try copies().isEmpty)

            var entries = try #require(JSONSerialization.jsonObject(with: list) as? [[String: Any]])
            entries[1]["state"] = ["dreaming": [String: Any]()]
            let odd = try JSONSerialization.data(withJSONObject: entries)
            try odd.write(to: saved)
            #expect(names() == ["a", "c"])
            #expect(try copies() == ["Downloads (not readable).json"])
            // Another one gets its own copy.
            try Data("[{".utf8).write(to: saved)
            #expect(names() == [])
            #expect(try copies() == ["Downloads (not readable) 2.json", "Downloads (not readable).json"])
            #expect(try Data(contentsOf: folder.appending(path: "Downloads (not readable).json")) == odd)
        }
    }

    /// Up to 3.2.0, a list didn't say whether files got a folder of their own.
    @Test func knowsWhichFolderIsOnlyForItsFiles() async throws {
        try await withSetup { it in
            let files = ["a", "b"].map { FileList.File(path: $0, link: it.link("pub/\($0)")) }
            it.list.add(files, from: FileList(title: "Both", files: files), to: it.folder.appending(path: "Both"), isOwnFolder: true)
            #expect(it.list.downloads.map(\.batch?.isOwnFolder) == [true, true])
            let text = String(decoding: try JSONEncoder().encode(it.list.downloads), as: UTF8.self)
            let old = text.replacing(/,?"isOwnFolder":true/, with: "")
            #expect(old != text)
            let read = try JSONDecoder().decode([Download].self, from: Data(old.replacing("{,", with: "{").utf8))
            #expect(read.map(\.batch?.name) == ["Both", "Both"])
            #expect(read.map(\.batch?.isOwnFolder) == [nil, nil])
        }
    }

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

    /// Sites name the folder for the files of a list, too. In cloud storage, people can call it anything.
    @Test(arguments: [("whisper-large-v3", "whisper-large-v3"), ("..", "Download"), (".", "Download"), ("../a", "-a"), (".ssh", "ssh")])
    func aFolderStaysInItsPlace(name: String, expected: String) {
        #expect(FileList(title: "Things", folder: name, files: []).safeFolder == expected)
    }

    @Test(arguments: [
        ("a.zip", "a.zip"), ("2026/01/a.zip", "2026/01/a.zip"), (".gitattributes", "gitattributes"), ("../../a.zip", "Download/Download/a.zip"),
        ("a//b:c.zip", "a/b-c.zip"),
    ])
    func knowsWhereAFileGoes(path: String, expected: String) throws {
        let file = FileList.File(path: path, link: try #require(URL(string: "https://example.com")))
        #expect(file.place(in: URL(filePath: "/Downloads/", directoryHint: .isDirectory)).path(percentEncoded: false) == "/Downloads/" + expected)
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
