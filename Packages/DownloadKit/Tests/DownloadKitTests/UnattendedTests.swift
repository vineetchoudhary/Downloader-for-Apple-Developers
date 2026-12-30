import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Engine
@testable import Sites

@MainActor @Suite struct TryingAgainTests {
    private func reason(_ it: Setup) throws -> String? {
        if case .retrying(let reason, _) = try it.download.state { reason } else { nil }
    }

    @Test func waitsForASiteToRecover() async throws {
        try await withSetup(triesAgain: true) { it in
            it.list.breaks = [.milliseconds(100), .milliseconds(100), .seconds(1), .seconds(20)]
            it.server.change { $0.outage = "503 Service Unavailable" }
            it.list.add(it.link("public"), to: it.folder)
            try await wait(for: "it to wait") { try reason(it) != nil }
            #expect(try reason(it) == "The site isn't working right now (error 503).")
            #expect(try it.download.isActive, "It goes on by itself")
            it.server.change { $0.outage = nil }
            try await it.expectFile()
        }
    }

    @Test func continuesWhereItStopped() async throws {
        try await withSetup(fileSize: 24 << 20, triesAgain: true) { it in
            it.list.breaks = [.seconds(1), .seconds(1), .seconds(20)]
            it.server.change { $0.bytesPerSecond = 512 << 10 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress(4 << 20)
            // Hangs up in the middle, and then is too busy for everyone.
            it.server.change {
                $0.isDown = true
                $0.outage = "503 Service Unavailable"
            }
            try await Task.sleep(for: .milliseconds(300))
            it.server.change { $0.isDown = false }
            try await wait(for: "it to wait") { try reason(it) != nil }
            let kept = try it.download.bytesDone
            #expect(kept >= 4 << 20)
            it.server.change {
                $0.outage = nil
                $0.bytesPerSecond = nil
            }
            var least = kept
            try await wait(for: "it to finish") {
                least = min(least, try it.download.bytesDone)
                return try it.download.isFinished
            }
            #expect(least == kept, "It should not start over")
            try await it.expectFile()
        }
    }

    /// Hugging Face answers like this for files over 50 GB. Trying again for hours wouldn't help.
    @Test(arguments: [nil, 84_800_000_000, 3_100_000_000] as [Int64?]) func saysWhoGetsVeryBigFiles(size: Int64?) async throws {
        try await withSetup(collections: .models, triesAgain: true) { it in
            it.server.change { $0.outage = "400 Bad Request" }
            let file = FileList.File(path: "model.gguf", link: it.link("owner/a-model/resolve/main/model.gguf"), size: size)
            it.list.add([file], from: FileList(title: "owner/a-model", files: [file]), to: it.folder)
            let reason = try await it.waitForFailure()
            // With a small file, something else must be wrong.
            #expect(reason == (size == 3_100_000_000
                ? "The site isn't working right now (error 400). Try again later."
                : "Hugging Face gives out files over 50 GB only through its own command, hf."))
            #expect(it.server.requests.count == 1)
        }
    }

    @Test func blamesNoOtherSiteForBigFiles() async throws {
        try await withSetup { it in
            it.server.change { $0.outage = "400 Bad Request" }
            it.list.add(it.link("public"), to: it.folder)
            let reason = try await it.waitForFailure()
            #expect(reason == "The site isn't working right now (error 400). Try again later.")
        }
    }

    @Test func givesUpInTheEnd() async throws {
        try await withSetup(triesAgain: true) { it in
            it.list.breaks = [.milliseconds(50), .milliseconds(50)]
            it.server.change { $0.outage = "500 Internal Server Error" }
            it.list.add(it.link("public"), to: it.folder)
            let reason = try await it.waitForFailure()
            #expect(reason == "The site isn't working right now (error 500). Try again later.")
            #expect(it.server.requests.count == 3)
        }
    }

    @Test func doesNotWaitWhenSomeoneIsInAHurry() async throws {
        try await withSetup(triesAgain: true) { it in
            it.server.change { $0.outage = "503 Service Unavailable" }
            it.list.add(it.link("public"), to: it.folder)
            try await wait(for: "it to wait") { try reason(it) != nil }
            if case .retrying(_, let date) = try it.download.state { #expect((50...61).contains(date.timeIntervalSinceNow)) }
            it.server.change { $0.outage = nil }
            it.list.resume(try it.download.id)
            try await it.expectFile()
        }
    }

    @Test func staysPaused() async throws {
        try await withSetup(triesAgain: true) { it in
            it.list.breaks = [.milliseconds(300)]
            it.server.change { $0.outage = "503 Service Unavailable" }
            it.list.add(it.link("public"), to: it.folder)
            try await wait(for: "it to wait") { try reason(it) != nil }
            it.list.pause(try it.download.id)
            it.server.change { $0.outage = nil }
            try await Task.sleep(for: .milliseconds(700))
            #expect(try it.download.state == .paused)
            #expect(it.server.requests.count == 1)
        }
    }

    /// Waiting doesn't bring back a file that isn't there, or a name that nobody knows.
    @Test(arguments: ["nothing", nil]) func failsRightAwayWhenWaitingIsPointless(path: String?) async throws {
        try await withSetup(triesAgain: true) { it in
            it.list.add(path.map(it.link) ?? URL(string: "http://no-such-host.invalid/a.zip")!, to: it.folder)
            _ = try await it.waitForFailure()
        }
    }

    @Test func othersFromTheSameSiteGoOn() async throws {
        try await withSetup(triesAgain: true) { it in
            it.list.breaks = [.seconds(20)]
            it.server.change { $0.outage = "503 Service Unavailable" }
            it.list.add(it.link("public"), to: it.folder)
            try await wait(for: "it to wait") { try reason(it) != nil }
            it.server.change { $0.outage = nil }
            it.list.add(it.link("pub/other.zip"), to: it.folder)
            try await wait(for: "the other to finish") { it.list.downloads[0].isFinished }
            #expect(it.list.downloads[1].isRetrying)
        }
    }

    @Test func triesAgainIfTheEngineCrashesTwice() async throws {
        try await withSetup(triesAgain: true) { it in
            it.list.breaks = [.milliseconds(300), .milliseconds(300), .seconds(20)]
            // So nothing has arrived by the time of the crash.
            it.server.change { $0.delay = .milliseconds(500) }
            it.list.add(it.link("public"), to: it.folder)
            func questions() -> Int { it.server.requests.count { $0.headers["want-digest"] != nil } }
            for _ in 1...2 {
                let before = questions()
                try await wait(for: "aria2 to ask for the file") { questions() > before }
                kill(try #require(await it.engine.processID), SIGKILL)
                try await Task.sleep(for: .milliseconds(100))
            }
            it.server.change { $0.delay = nil }
            try await it.expectFile()
        }
    }

    /// Some sites have their files on many computers, and one of those can be down.
    @Test func whatNobodyCanReachDoesNotHoldUpTheOthers() async throws {
        try await withSetup { it in
            it.list.settings.downloadsAtOnce = 1
            // Nothing answers there.
            let dead = ["dead 1", "dead 2"].map { FileList.File(path: $0, link: URL(string: "http://127.0.0.1:1/\($0.last!)")!) }
            let good = ["a", "b", "c"].map { FileList.File(path: $0, link: it.link("pub/\($0)")) }
            it.list.add(dead + good, from: FileList(title: "Files", files: []), to: it.folder)
            try await wait(for: "the others") { it.list.downloads.count(where: \.isFinished) == 3 }
            #expect(it.files == ["a", "b", "c"])
            #expect(it.list.downloads.count(where: \.isActive) == 2, "These keep trying")
        }
    }

    @Test func triesAgainAfterARestart() async throws {
        try await withTemporaryFolder { folder in
            let list = folder.appending(path: "Downloads.json")
            let server = try await TestServer()
            server.change { $0.outage = "503 Service Unavailable" }
            @MainActor func open() async -> DownloadList {
                let downloads = DownloadList(
                    engine: .init(program: aria2), sites: SiteList(builtIn: [], savedAt: nil), savedAt: list
                )
                await downloads.startEngine()
                return downloads
            }
            let first = await open()
            first.add(server.address.appending(path: "public"), to: folder)
            try await wait(for: "it to wait") { first.downloads[0].isRetrying }
            // Version 3.1.0 has to be able to read what is on the disk.
            func saved() -> String { (try? String(contentsOf: list, encoding: .utf8)) ?? "" }
            try await wait(for: "the list to be saved") { saved().contains("queued") }
            await first.stopEngine()
            #expect(saved().contains("queued") && !saved().contains("retrying"))
            server.change { $0.outage = nil }
            let second = await open()
            try await wait(for: "it to finish") { second.downloads.first?.isFinished == true }
            await second.stopEngine()
        }
    }
}

@MainActor @Suite struct SortingTests {
    @Test(arguments: [
        ("Xcode_27.3.xip", .installer), ("disk.DMG", .installer), ("macOS.pkg", .installer), ("a_Restore.ipsw", .installer),
        ("ubuntu.iso", .installer), ("app-1.0.tar.gz", .archive), ("a.zip", .archive), ("a.7z", .archive),
        ("wwdc2026-102_hd.mp4", .video), ("a.mkv", .video), ("a.mov", .video), ("song.mp3", .audio), ("a.flac", .audio),
        ("a.HEIC", .picture), ("a.png", .picture), ("manual.pdf", .document), ("table.xlsx", .document), ("a.txt", .document),
        ("model.safetensors", nil), ("main.swift", nil), ("config.json", nil), ("README", nil), ("", nil), (".zip", nil),
        ("pytorch_model.bin", nil), ("index.ts", nil), ("go.mod", nil), ("cloud-arm64.raw", nil),
    ] as [(String, FileKind?)])
    func knowsWhatAFileIs(name: String, kind: FileKind?) {
        #expect(FileKind(ofFileNamed: name) == kind)
    }

    @Test func putsFilesInTheFolderForTheirKind() async throws {
        try await withSetup { it in
            it.list.settings.kindFolders = [.archive: it.folder.appending(path: "Archives", directoryHint: .isDirectory)]
            it.list.add(it.link("public"), to: it.folder, isSorted: true)
            _ = try await it.waitForEnd()
            #expect(it.files == ["Archives"])
            #expect(try hash(of: #require(try it.download.file)) == SHA256.hash(data: it.server.file))
            #expect(try it.download.file?.path().hasSuffix("/Archives/My%20Big%20File.zip") == true)
            // The same name again, but this time it isn't to be sorted.
            it.list.add(it.link("signed"), to: it.folder)
            try await wait(for: "the second to finish") { it.list.downloads[0].isFinished }
            #expect(it.files == ["Archives", TestServer.fileName])
        }
    }

    @Test func leavesOtherKindsWhereTheyAre() async throws {
        try await withSetup { it in
            it.list.settings.kindFolders = [.video: it.folder.appending(path: "Videos", directoryHint: .isDirectory)]
            it.list.add(it.link("public"), to: it.folder, isSorted: true)
            try await it.expectFile()
        }
    }

    @Test func aFileThatHasBegunStaysInItsFolder() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 256 << 10 }
            it.list.add(it.link("public"), to: it.folder, isSorted: true)
            try await it.waitForProgress(1)
            it.list.pause(try it.download.id)
            it.list.settings.kindFolders = [.archive: it.folder.appending(path: "Archives", directoryHint: .isDirectory)]
            it.server.change { $0.bytesPerSecond = nil }
            it.list.resume(try it.download.id)
            try await it.expectFile()
        }
    }

    @Test func filesThatBelongTogetherStayTogether() async throws {
        try await withSetup { it in
            it.list.settings.kindFolders = [.archive: it.folder.appending(path: "Archives", directoryHint: .isDirectory)]
            let files = ["a.zip", "b.zip"].map { FileList.File(path: $0, link: it.link("pub/\($0)")) }
            it.list.add(files, from: FileList(title: "Both", files: files), to: it.folder, isSorted: true)
            try await wait(for: "both to finish") { it.list.downloads.allSatisfy(\.isFinished) }
            #expect(it.files == ["a.zip", "b.zip"])
            it.list.add([files[0]], from: FileList(title: "One", files: files), to: it.folder, isSorted: true)
            try await wait(for: "the third to finish") { it.list.downloads.allSatisfy(\.isFinished) }
            #expect(it.files == ["Archives", "a.zip", "b.zip"])
        }
    }
}

/// When the app may put the Mac to sleep.
@MainActor @Suite struct FinishingTests {
    @MainActor private final class Count { var value = 0 }

    @Test func noticesWhenEverythingIsDone() async throws {
        try await withSetup { it in
            let times = Count()
            it.list.didFinishAll = { times.value += 1 }
            it.list.settings.downloadsAtOnce = 1
            for name in ["a", "b", "c"] { it.list.add(it.link("pub/\(name).zip"), to: it.folder) }
            // Nobody is there to sign in, so this doesn't hold the others up.
            it.list.add(it.link("get"), to: it.folder)
            try await wait(for: "all to end") { it.list.active.isEmpty }
            try await wait(for: "it to notice") { times.value > 0 }
            try await Task.sleep(for: .milliseconds(300))
            #expect(times.value == 1)
            #expect(it.list.downloads.count(where: \.isFinished) == 3)

            it.list.add(it.link("public"), to: it.folder)
            try await wait(for: "it to notice again") { times.value == 2 }
        }
    }

    @Test func aPauseIsNotTheEnd() async throws {
        try await withSetup { it in
            let times = Count()
            it.list.didFinishAll = { times.value += 1 }
            it.list.add(it.link("public"), to: it.folder)
            try await wait(for: "the first") { times.value == 1 }

            it.server.change { $0.bytesPerSecond = 128 << 10 }
            it.list.add(it.link("signed"), to: it.folder)
            try await wait(for: "it to start") { it.list.downloads[0].bytesDone > 0 }
            it.list.pause(it.list.downloads[0].id)
            // A link to the same file would continue the one that is paused.
            it.server.replaceFile()
            it.list.add(it.link("elsewhere"), to: it.folder)
            try await wait(for: "it to start") { it.list.downloads[0].bytesDone > 0 }
            it.list.remove(it.list.downloads[0].id)
            try await Task.sleep(for: .milliseconds(300))
            #expect(it.list.active.isEmpty)
            #expect(times.value == 1)

            it.server.change { $0.bytesPerSecond = nil }
            it.list.resumeAll()
            try await wait(for: "the paused one") { times.value == 2 }
        }
    }

    @Test func nothingNewIsNotTheEnd() async throws {
        try await withSetup { it in
            let times = Count()
            it.list.didFinishAll = { times.value += 1 }
            it.list.add(it.link("public"), to: it.folder)
            try await wait(for: "the first") { times.value == 1 }
            // Someone is there, and has just pasted these.
            for path in ["page", "get", "nothing"] { it.list.add(it.link(path), to: it.folder) }
            try await wait(for: "all to end") { it.list.active.isEmpty }
            try await Task.sleep(for: .milliseconds(300))
            #expect(times.value == 1)
        }
    }
}
