import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Sites

/// What only works inside the browser.
@MainActor @Suite struct BrowserDownloadTests {
    /// Opens a page that starts a download by itself, and hands that to the list the way the app does.
    private func open(_ page: String, _ it: Setup) -> SiteBrowser {
        let browser = SiteBrowser(site: it.site, in: it.sites) { file, own in
            it.list.add(file, startedAs: own, from: it.site, to: it.folder)
        }
        browser.open(it.link(page))
        return browser
    }

    @Test(arguments: ["once", "form"])
    func savesWhatNobodyElseCanGet(page: String) async throws {
        try await withSetup { it in
            let browser = open(page, it)
            try await wait(for: "the download") { !it.list.downloads.isEmpty }
            try await it.expectFile()
            #expect(try it.download.link == it.link(page), "To get it again, someone has to go back to the page")
            #expect(browser.problem == nil)
        }
    }

    /// The app closes a page for signing in as soon as that has led to a file.
    @Test func aDownloadGoesOnWithoutItsPage() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 4 << 20 }
            var browser: SiteBrowser?
            browser = SiteBrowser(site: it.site, in: it.sites) { file, own in
                it.list.add(file, startedAs: own, from: it.site, to: it.folder)
                #expect(browser?.isUsedUp == true)
                browser = nil
            }
            weak let page = browser?.view
            browser?.open(try #require(URL(string: "/login?next=/ticket/works-once", relativeTo: it.server.address)))
            try await wait(for: "some of it to arrive") { it.list.downloads.first.map { $0.bytesDone > 0 } ?? false }
            #expect(page == nil)
            #expect(try it.download.isInBrowser)
            try await it.expectFile()
        }
    }

    @Test func savesAFileThatThePageMakes() async throws {
        try await withSetup { it in
            let browser = open("blob", it)
            try await wait(for: "the download") { !it.list.downloads.isEmpty }
            #expect(try await it.waitForEnd() == .finished(isVerified: false))
            #expect(it.files == ["made here.bin"])
            #expect(try Data(contentsOf: it.folder.appending(path: "made here.bin")).count == 300_000)
            #expect(browser.problem == nil)
        }
    }

    @Test func leavesEverythingElseToAria2() async throws {
        try await withSetup { it in
            let browser = open("login", it)
            try await wait(for: "the download") { !it.list.downloads.isEmpty }
            #expect(try !it.download.isInBrowser)
            try await it.expectFile()
            #expect(it.server.bytesSent >= it.server.file.count)
            #expect(browser.problem == nil)
        }
    }

    @Test func aLostOneSendsPeopleBackToThePage() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 1 << 20 }
            let browser = open("once", it)
            try await wait(for: "some of it to arrive") { it.list.downloads.first.map { $0.bytesDone > 0 } ?? false }
            #expect(try it.download.isInBrowser)
            // There is no way to continue it later.
            it.list.pauseAll()
            #expect(try it.download.state == .downloading)
            it.server.change { $0.isDown = true }
            _ = try await it.waitForFailure()
            #expect(it.files.isEmpty)

            it.server.change {
                $0.isDown = false
                $0.bytesPerSecond = nil
                $0.pages["/once"] = .init("<h1>Choose</h1>", type: "text/html")
            }
            it.list.resume(try it.download.id)
            #expect(try await it.waitForEnd() == .needsChoice)
            it.server.change { $0.pages = [:] }
            browser.open(it.link("once"))
            try await wait(for: "it to start again") { try it.download.state != .needsChoice }
            try await it.expectFile()
        }
    }

    @Test func removingOneStopsTheBrowser() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 1 << 20 }
            let browser = open("form", it)
            try await wait(for: "some of it to arrive") { it.list.downloads.first.map { $0.bytesDone > 0 } ?? false }
            it.list.remove(try it.download.id)
            try await wait(for: "the file to go") { it.files.isEmpty }
            #expect(browser.problem == nil)
        }
    }

    @Test func aWindowForSigningInTalksToItsPage() async throws {
        try await withSetup { it in
            let browser = open("popup", it)
            try await wait(for: "the page") { browser.address != nil && !browser.view.isLoading }
            try await browser.view.evaluateJavaScript("document.querySelector('button').click()")
            try await wait(for: "the window") { browser.popup?.address?.path() == "/popup/login" }
            let popup = try #require(browser.popup)
            #expect(it.list.downloads.isEmpty)
            try await wait(for: "its page") { !popup.view.isLoading }
            _ = try await popup.view.evaluateJavaScript("document.forms[0].submit()")
            try await wait(for: "the window to close") { browser.popup == nil }
            try await wait(for: "the download") { !it.list.downloads.isEmpty }
            try await it.expectFile()
        }
    }

    @Test func listsTheFilesOnAPage() async throws {
        try await withSetup { it in
            it.server.change {
                $0.pages["/files.html"] = .init("""
                    <title>Images</title><a href="/pub/a.iso">A</a> <a href="pub/b.iso">B</a> <a href="/page">More</a>
                    """, type: "text/html")
            }
            let browser = open("files.html", it)
            try await wait(for: "the page") { browser.address != nil && !browser.view.isLoading }
            let list = try #require(await browser.filesOnPage())
            #expect(list.title == "Images")
            #expect(list.files.map(\.link) == [it.link("pub/a.iso"), it.link("pub/b.iso")])
            browser.open(it.link("page"))
            try await wait(for: "the other page") { browser.address?.path() == "/page" && !browser.view.isLoading }
            #expect(await browser.filesOnPage() == nil)
        }
    }
}
