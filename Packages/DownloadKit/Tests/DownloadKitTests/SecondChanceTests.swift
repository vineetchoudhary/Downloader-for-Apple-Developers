import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Engine
@testable import Sites

@MainActor @Suite struct OrderTests {
    @Test func theChosenOnesGoFirst() async throws {
        try await withSetup { it in
            it.list.settings.downloadsAtOnce = 1
            it.server.change { $0.bytesPerSecond = 512 << 10 }
            let names = ["a", "b", "c", "d", "e"]
            let files = names.map { FileList.File(path: $0 + ".zip", link: it.link("pub/\($0)")) }
            it.list.add(files, from: FileList(title: "Five", files: files), to: it.folder)
            @MainActor func one(_ name: String) throws -> Download { try #require(it.list.downloads.first { $0.originalName == name + ".zip" }) }
            try await wait(for: "the others to wait") { it.list.downloads.count { $0.state == .queued } == 4 }
            it.list.startNext([try one("d").id, try one("e").id])
            it.list.startNext([try one("c").id])
            #expect(try one("c").isPreferred == true)
            // One that leaves the line must not take another one with it.
            it.list.pause(try one("d").id)
            it.server.change { $0.bytesPerSecond = nil }
            var order: [String] = []
            try await wait(for: "four of them") {
                for download in it.list.downloads where download.isFinished && !order.contains(download.name) { order.append(download.name) }
                return order.count == 4
            }
            #expect(order == ["a.zip", "c.zip", "e.zip", "b.zip"])
            #expect(try one("c").isPreferred == nil)
            #expect(try one("d").state == .paused)
        }
    }

    @Test func stayInOrderAfterAPause() async throws {
        try await withSetup { it in
            it.list.settings.downloadsAtOnce = 1
            it.server.change { $0.bytesPerSecond = 512 << 10 }
            for name in ["a", "b", "c"] {
                let file = FileList.File(path: name, link: it.link("pub/\(name)"))
                it.list.add([file], from: FileList(title: name, files: [file]), to: it.folder)
            }
            try await wait(for: "the others to wait") { it.list.downloads.map(\.state)[..<2] == [.queued, .queued] }
            it.list.pauseAll()
            it.server.change { $0.bytesPerSecond = nil }
            // Nobody clicks twice before the engine has let go of the file.
            try await Task.sleep(for: .seconds(1))
            it.list.resumeAll()
            var order = ""
            try await wait(for: "all of them") {
                for download in it.list.downloads where download.isFinished && !order.contains(download.name) { order += download.name }
                return order.count == 3
            }
            #expect(order == "abc")
        }
    }

    @Test func stayInOrderAfterARestart() async throws {
        try await withSetup { it in
            let saved = it.folder.appending(path: "Downloads.json"), files = it.folder.appending(path: "files")
            var settings = DownloadSettings()
            settings.downloadsAtOnce = 1
            let first = DownloadList(engine: DownloadEngine(program: aria2), sites: it.sites, settings: settings, savedAt: saved)
            await first.startEngine()
            it.server.change { $0.bytesPerSecond = 256 << 10 }
            @MainActor func add(_ names: [String]) {
                let list = names.map { FileList.File(path: $0, link: it.link("pub/\($0)")) }
                first.add(list, from: FileList(title: "Files", files: list), to: files)
            }
            add(["a"])
            add(["b", "c"])
            add(["d"])
            add(["e"])
            try await wait(for: "the first to run") { first.downloads.last!.bytesDone > 0 }
            first.startNext([first.downloads[1].id])
            await first.stopEngine()

            it.server.change { $0.bytesPerSecond = nil }
            let second = DownloadList(engine: DownloadEngine(program: aria2), sites: it.sites, settings: settings, savedAt: saved)
            await second.startEngine()
            var order = ""
            try await wait(for: "all of them") {
                for download in second.downloads where download.isFinished && !order.contains(download.name) { order += download.name }
                return order.count == 5
            }
            #expect(order == "adbce")
            await second.stopEngine()
        }
    }

    @Test func aCancelledOneLeavesTheLineWhereverItIs() async {
        let turns = Turns { true } mayStart: { _ in true }
        let ids = (0..<6).map { _ in UUID() }
        var tasks: [Task<Void, Never>] = []
        for id in ids {
            tasks.append(Task { await turns.wait(id) })
            await Task.yield()
        }
        turns.moveToFront([ids[4], ids[2]])
        for index in [2, 0, 5, 4, 1, 3] {
            tasks[index].cancel()
            await tasks[index].value
        }
        #expect(turns.running.isEmpty)
    }
}

@Suite struct ListsOnDiskTests {
    @Test func bringsBackAList() async throws {
        try await withTemporaryFolder { folder in
            let lists = SavedLists(in: folder.appending(path: "Lists")), day = Date(timeIntervalSince1970: 1_766_000_000)
            #expect(lists.list("Xcode", of: AppleVersion.self) == nil)
            let version = AppleVersion(
                name: "macOS Tahoe 26.7.5", build: "25G450", date: day, stage: .final, neededMacOS: nil, isSigned: nil, macs: .alsoIntel,
                file: FileList.File(path: "a.pkg", link: URL(string: "https://swcdn.apple.com/a.pkg")!, size: 18_400_000_000)
            )
            lists.save([version], as: "Xcode", at: day)
            let saved = try #require(lists.list("Xcode", of: AppleVersion.self))
            #expect(saved.entries == [version] && saved.date == day)
            // Something else must not be taken for it.
            #expect(lists.list("Xcode", of: AppleDevice.self) == nil)
            #expect(lists.list("iPhone18,1", of: AppleVersion.self) == nil)
        }
    }

    @Test func staysInItsFolder() async throws {
        try await withTemporaryFolder { folder in
            let lists = SavedLists(in: folder.appending(path: "Lists"))
            lists.save(["a"], as: "../../elsewhere")
            let found = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            #expect(found == ["Lists"])
        }
    }
}
