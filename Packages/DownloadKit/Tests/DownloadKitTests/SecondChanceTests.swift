import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Engine
@testable import Sites

@MainActor @Suite struct NewLinkTests {
    /// Downloads half of a file, and stops.
    private func stopHalfway(_ it: Setup) async throws -> (id: Download.ID, kept: Int64) {
        it.server.change { $0.bytesPerSecond = 256 << 10 }
        it.list.add(it.link("public"), to: it.folder)
        try await it.waitForProgress(4 << 20)
        let id = try it.download.id
        it.list.pause(id)
        try await Task.sleep(for: .milliseconds(600))
        it.server.change { $0.bytesPerSecond = nil }
        return (id, try it.download.bytesDone)
    }

    /// Waits for the end, and says how much was here at the worst moment.
    private func finish(_ it: Setup) async throws -> Int64 {
        var least = Int64.max
        try await wait(for: "it to finish") {
            least = min(least, try it.download.bytesDone)
            return try it.download.isFinished
        }
        return least
    }

    @Test func goesOnWithAnotherLink() async throws {
        try await withSetup { it in
            let (id, kept) = try await stopHalfway(it)
            try await it.list.renew(id, with: it.link("pub/elsewhere"))
            #expect(try await finish(it) >= kept, "It should not start over")
            #expect(try it.download.link == it.link("pub/elsewhere"))
            try await it.expectFile()
        }
    }

    /// Another server marks the same file in its own way, so the pieces have to tell.
    @Test func comparesThePiecesIfTheMarksDiffer() async throws {
        try await withSetup { it in
            let (id, kept) = try await stopHalfway(it)
            it.server.change { $0.mark = "of another server" }
            try await it.list.renew(id, with: it.link("pub/elsewhere"))
            #expect(try await finish(it) >= kept, "It should not start over")
            try await it.expectFile()
        }
    }

    @Test func refusesAnotherFile() async throws {
        try await withSetup { it in
            let (id, kept) = try await stopHalfway(it)
            it.server.change { $0.pages["/small.zip"] = .init(Data(count: 2_000_000)) }
            for (path, reason) in [
                ("small.zip", "another file, with 2 MB"), ("page", "doesn't lead straight to a file"),
                ("get", "needs a sign-in"), ("nothing", "doesn't have this file"),
            ] {
                let problem = await #expect(throws: (any Error).self) { try await it.list.renew(id, with: it.link(path)) }
                #expect(problem?.localizedDescription.contains(reason) == true, "\(path): \(problem?.localizedDescription ?? "")")
            }
            // The same name and size, but something else is in it.
            it.server.replaceFile()
            let problem = await #expect(throws: (any Error).self) { try await it.list.renew(id, with: it.link("pub/other")) }
            #expect(problem?.localizedDescription == "This link leads to another version of the file.")

            #expect(try it.download.state == .paused)
            #expect(try it.download.link == it.link("public"))
            #expect(try it.download.bytesDone == kept)
        }
    }

    /// The parts of a big archive can all have the same size and date.
    @Test func doesNotTrustTheMarks() async throws {
        try await withSetup { it in
            it.server.change { $0.mark = "the same for all" }
            let (id, kept) = try await stopHalfway(it)
            it.server.replaceFile()
            let problem = await #expect(throws: (any Error).self) { try await it.list.renew(id, with: it.link("pub/part-2")) }
            #expect(problem?.localizedDescription == "This link leads to another version of the file.")
            #expect(try it.download.bytesDone == kept)
        }
    }

    @Test(arguments: [true, false])
    func refusesASiteThatCannotContinue(sendsLength: Bool) async throws {
        try await withSetup { it in
            let (id, kept) = try await stopHalfway(it)
            it.server.change {
                $0.sendsLength = sendsLength
                $0.supportsRanges = false
            }
            let problem = await #expect(throws: (any Error).self) { try await it.list.renew(id, with: it.link("pub/other")) }
            #expect(problem?.localizedDescription.contains("can't continue a file") == true)
            #expect(try it.download.bytesDone == kept)
        }
    }

    @Test func leavesEverythingIfTheDiskIsNotThere() async throws {
        try await withSetup { it in
            let (id, kept) = try await stopHalfway(it)
            let elsewhere = it.folder.deletingLastPathComponent().appending(path: "\(UUID().uuidString)")
            try FileManager.default.moveItem(at: it.folder, to: elsewhere)
            let problem = await #expect(throws: (any Error).self) { try await it.list.renew(id, with: it.link("pub/other")) }
            try FileManager.default.moveItem(at: elsewhere, to: it.folder)
            #expect(problem?.localizedDescription.contains("isn't there. If it's on another disk") == true)
            #expect(try it.download.link == it.link("public"))
            #expect(try it.download.bytesDone == kept)
        }
    }

    @Test func saysSoIfItHasGoneOn() async throws {
        try await withSetup { it in
            let (id, _) = try await stopHalfway(it)
            it.server.change { $0.bytesPerSecond = 64 << 10 }
            it.list.resume(id)
            let problem = await #expect(throws: (any Error).self) { try await it.list.renew(id, with: it.link("pub/other")) }
            #expect(problem?.localizedDescription.contains("has gone on in the meantime") == true)
            #expect(try it.download.link == it.link("public"))
        }
    }

    /// Pictures of whole disks can be the same in all the places that are compared.
    @Test func aNewVersionOnTheSameSiteIsANewDownload() async throws {
        try await withSetup { it in
            let (id, kept) = try await stopHalfway(it)
            it.server.change { $0.mark = "of the next night" }
            it.list.add(it.link("pub/newer"), to: it.folder)
            try await wait(for: "the new one to finish") { it.list.downloads[0].isFinished }
            #expect(it.list.downloads.count == 2)
            #expect(it.list[id]?.bytesDone == kept)
        }
    }

    @Test func aPauseWhileItComparesIsAPause() async throws {
        try await withSetup { it in
            _ = try await stopHalfway(it)
            // Comparing up to six parts takes a while then, and nothing else may start.
            it.server.change { $0.delay = .milliseconds(500) }
            it.list.settings.downloadsAtOnce = 0
            it.list.add(it.link("pub/fresh"), to: it.folder)
            try await Task.sleep(for: .milliseconds(900))
            #expect(it.list.downloads.count == 2)
            it.list.pause(it.list.downloads[0].id)
            try await Task.sleep(for: .seconds(1))
            #expect(it.list.downloads.map(\.state) == [.paused, .paused])
        }
    }

    @Test func aPastedLinkToTheSameFileContinuesIt() async throws {
        try await withSetup { it in
            let (id, kept) = try await stopHalfway(it)
            var continued: [Download.ID] = []
            it.list.didContinue = { continued.append($0.id) }
            it.server.change { $0.bytesPerSecond = 1 << 20 }
            it.list.add(it.link("pub/fresh"), to: it.folder)
            try await wait(for: "the old one to go on") { it.list.downloads.count == 1 && it.list.downloads[0].isActive }
            #expect(continued == [id])
            #expect(try it.download.id == id)
            #expect(try await finish(it) >= kept, "It should not start over")
            try await it.expectFile()
        }
    }

    @Test func aPastedLinkToAnotherVersionIsANewDownload() async throws {
        try await withSetup { it in
            let (id, kept) = try await stopHalfway(it)
            it.server.replaceFile()
            it.list.add(it.link("pub/newer"), to: it.folder)
            try await wait(for: "the new one to finish") { it.list.downloads[0].isFinished }
            #expect(it.list.downloads.count == 2)
            #expect(it.list[id]?.bytesDone == kept)
            #expect(it.list[id]?.state == .paused)
        }
    }

    @Test func readsWhatAria2HasWritten() async throws {
        try await withSetup { it in
            _ = try await stopHalfway(it)
            let data = try Data(contentsOf: it.download.progressFile)
            let progress = try #require(SameFile.Progress(data))
            #expect(progress.fileSize == Int64(it.server.file.count))
            // What it says is here has to be right.
            #expect(progress.parts.count > 1)
            let here = try Data(contentsOf: it.download.unfinishedFile)
            for part in progress.parts {
                let range = Int(part.lowerBound)..<Int(part.upperBound)
                #expect(here[range] == it.server.file[range])
            }
            for length in 0..<data.count { #expect(SameFile.Progress(data.prefix(length)) == nil) }
            // A damaged one can say anything.
            for place in 0..<data.count {
                for byte: UInt8 in [0, 1, 0x7F, 0x80, 0xFF] {
                    var damaged = data
                    damaged[place] = byte
                    #expect(SameFile.Progress(damaged)?.parts.allSatisfy { $0.lowerBound >= 0 && $0.count <= 16 << 10 } ?? true)
                }
            }
        }
    }

    @Test func survivesNumbersThatAreTooBig() {
        func bytes(_ number: UInt64, _ count: Int) -> Data { Data((0..<count).reversed().map { UInt8(truncatingIfNeeded: number >> ($0 * 8)) }) }
        func progress(pieceSize: UInt64, fileSize: UInt64, piece: UInt64) -> SameFile.Progress? {
            // One byte for the pieces that are here, and one piece that is partly here.
            let start = bytes(1, 2) + bytes(0, 4) + bytes(0, 4) + bytes(pieceSize, 4) + bytes(fileSize, 8) + bytes(0, 8)
            return SameFile.Progress(start + bytes(1, 4) + [0xFF] + bytes(1, 4) + bytes(piece, 4) + bytes(0, 4) + bytes(1, 4) + [0xFF])
        }
        let most = UInt64(Int64.max), long = UInt64(UInt32.max)
        #expect(progress(pieceSize: 1 << 20, fileSize: 3 << 20, piece: 2)?.parts.count == 4)
        for pieceSize in [1, 1 << 20, long] {
            for fileSize in [1, 1 << 20, most - 1, most, .max] {
                for piece in [0, 1, long] { _ = progress(pieceSize: pieceSize, fileSize: fileSize, piece: piece) }
            }
        }
        #expect(progress(pieceSize: long, fileSize: 1 << 20, piece: long) == nil)
    }
}

@MainActor @Suite struct DownloadAgainTests {
    @Test func bringsBackAFileThatIsGone() async throws {
        try await withSetup { it in
            it.list.add(it.link("public"), to: it.folder)
            try await it.expectFile()
            try FileManager.default.removeItem(at: #require(it.download.file))
            it.list.downloadAgain([try it.download.id])
            #expect(try it.download.isActive)
            try await it.expectFile()
            #expect(it.list.downloads.count == 1)
        }
    }

    /// Lists of files come with checksums, and those are for the version of that day.
    @Test func takesTheNewVersionWithItsChecksum() async throws {
        try await withSetup { it in
            let file = FileList.File(path: "nightly.zip", link: it.link("public"), sha256: sha256Text(of: it.server.file))
            it.list.add([file], from: FileList(title: "Nightly", files: [file]), to: it.folder)
            try await it.expectFile(named: "nightly.zip", isVerified: true)
            try FileManager.default.removeItem(at: #require(it.download.file))
            it.server.replaceFile()
            it.list.downloadAgain([try it.download.id])
            try await it.expectFile(named: "nightly.zip")
        }
    }

    /// If the site still marks it in the same way, the checksum from the list is good for this one, too.
    @Test(arguments: [true, false]) func checksTheSameFileOnceMore(isDamaged: Bool) async throws {
        try await withSetup { it in
            it.server.change { $0.mark = "the same" }
            let file = FileList.File(path: "studio.dmg", link: it.link("public"), sha256: sha256Text(of: it.server.file))
            it.list.add([file], from: FileList(title: "Studio", files: [file]), to: it.folder)
            try await it.expectFile(named: "studio.dmg", isVerified: true)
            try FileManager.default.removeItem(at: #require(it.download.file))
            if isDamaged { it.server.replaceFile() }
            it.list.downloadAgain([try it.download.id])
            if isDamaged {
                #expect(try await it.waitForFailure().contains("arrived damaged"))
            } else {
                try await it.expectFile(named: "studio.dmg", isVerified: true)
            }
        }
    }

    @Test func keepsWhatIsStillThere() async throws {
        try await withSetup { it in
            it.list.add(it.link("public"), to: it.folder)
            try await it.expectFile()
            it.list.downloadAgain([try it.download.id])
            _ = try await it.waitForEnd()
            #expect(it.files.count == 2)
        }
    }
}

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

@MainActor @Suite struct OwnChecksumTests {
    @Test(arguments: [
        ("900150983cd24fb0d6963f7d28e17f72", Checksum.Kind.md5), ("a9993e364706816aba3e25717850c26c9cd0d89d", .sha1),
        ("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", .sha256),
        ("cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7", .sha384),
        ("ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd"
            + "454d4423643ce80e2a9ac94fa54ca49f", .sha512),
    ])
    func computesWhatOthersDo(value: String, kind: Checksum.Kind) async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "abc")
            try Data("abc".utf8).write(to: file)
            #expect(try await Checksum(kind, of: file) == Checksum(in: value))
            #expect(Checksum(in: value)?.kind == kind)
        }
    }

    @Test(arguments: [
        ("sha256:%", true), ("SHA256 (a b.iso) = %", true), ("%  a.iso", true), ("  %\n", true), ("SHA-256: %.", true),
        ("x%", false), ("%f", false), ("", false), ("not a checksum", false), ("12345", false),
    ])
    func findsItInSomeText(text: String, isThere: Bool) {
        let value = String(repeating: "9F86d081884c7d65", count: 4)
        let found = Checksum(in: text.replacing("%", with: value))
        #expect((found?.value == value.lowercased()) == isThere)
    }

    @Test func comparesADownloadAtTheEnd() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 1 << 20 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            it.list.expect(Checksum(kind: .sha256, value: sha256Text(of: it.server.file)), for: try it.download.id)
            it.server.change { $0.bytesPerSecond = nil }
            try await it.expectFile(isVerified: true)
            #expect(try it.download.remark == nil)
        }
    }

    @Test func aFileThatDiffersStaysAndSaysSo() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 1 << 20 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            it.list.expect(Checksum(kind: .md5, value: String(repeating: "0", count: 32)), for: try it.download.id)
            it.server.change { $0.bytesPerSecond = nil }
            try await it.expectFile()
            #expect(try it.download.remark == "Doesn't match the checksum you have for it")
            var news = 0
            it.list.didStop = { _ in news += 1 }
            let right = Checksum(kind: .sha256, value: sha256Text(of: it.server.file))
            it.list.markVerified(try it.download.id, by: right)
            #expect(try it.download.state == .finished(isVerified: true))
            #expect(try it.download.wanted == right, "It should count the next time, too")
            #expect(try it.download.remark == nil)
            #expect(news == 0, "The download itself was over before")
        }
    }

    /// Someone may have taken the one of another version.
    @Test(arguments: [true, false]) func aChecksumCanBeTakenBack(isAtTheEnd: Bool) async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 1 << 20 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            let id = try it.download.id
            it.list.expect(Checksum(kind: .sha1, value: String(repeating: "0", count: 40)), for: id)
            if !isAtTheEnd { it.list.expect(nil, for: id) }
            it.server.change { $0.bytesPerSecond = nil }
            try await it.expectFile()
            if isAtTheEnd {
                #expect(try it.download.remark != nil)
                it.list.expect(nil, for: id)
            }
            #expect(try it.download.remark == nil)
            #expect(try it.download.wanted == nil)
        }
    }

    @Test func comparesWhatTheBrowserHasSaved() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 1 << 20 }
            let browser = SiteBrowser(site: it.site, in: it.sites) { file, own in
                it.list.add(file, startedAs: own, from: it.site, to: it.folder)
            }
            browser.open(it.link("once"))
            try await wait(for: "the download") { it.list.downloads.first?.isInBrowser == true }
            let value = Insecure.SHA1.hash(data: it.server.file).map { String(format: "%02x", $0) }.joined()
            it.list.expect(Checksum(kind: .sha1, value: value), for: try it.download.id)
            try await it.expectFile(isVerified: true)
        }
    }

    /// A list on the site can be out of date, and then this one counts.
    @Test func comparesAFileThatSomeoneKeeps() async throws {
        try await withSetup(checksums: nil) { it in
            it.server.change { $0.pages["/pub/disk.iso.sha256"] = .init(String(repeating: "0", count: 64)) }
            it.list.add(it.link("pub/disk.iso"), to: it.folder)
            _ = try await it.waitForFailure()
            #expect(try !it.download.canRenew, "Everything is here")
            it.list.expect(Checksum(kind: .sha256, value: sha256Text(of: it.server.file)), for: try it.download.id)
            it.list.keepAnyway(try it.download.id)
            try await it.expectFile(isVerified: true)
            #expect(try it.download.remark == nil)
        }
    }
}

@MainActor @Suite struct CurlTests {
    /// Runs a command the way the Terminal does.
    private func run(_ command: String, in folder: URL) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/zsh")
        process.arguments = ["-fc", command]
        process.currentDirectoryURL = folder
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }

    @Test func getsAPublicFileWithoutCookies() async throws {
        try await withSetup { it in
            let command = try await it.sites.curlCommand(for: it.link("elsewhere"), named: "It's a \"file\" $HOME.zip", as: it.site)
            #expect(!command.hasSignIn)
            #expect(!command.text.contains("Cookie"))
            let file = it.folder.appending(path: "It's a \"file\" $HOME.zip")
            // It has to continue what is already there.
            try it.server.file.prefix(3_000_000).write(to: file)
            #expect(try run(command.text, in: it.folder) == 0)
            #expect(try hash(of: file) == SHA256.hash(data: it.server.file))
        }
    }

    @Test func takesTheSignInAlong() async throws {
        try await withSetup(signInCookies: ["session"]) { it in
            _ = try await it.fileChosen(on: it.link("get"))
            let command = try await it.sites.curlCommand(for: it.link("get"), named: "a.zip", as: it.site)
            #expect(command.hasSignIn)
            #expect(command.text.contains("Cookie: ") && !command.text.contains("-fL"))
            #expect(try run(command.text, in: it.folder) == 0)
            #expect(try hash(of: it.folder.appending(path: "a.zip")) == SHA256.hash(data: it.server.file))
        }
    }

    /// Pages that are made for each visitor often don't say how big they are.
    @Test func isNotFooledByASignInPage() async throws {
        try await withSetup(signInCookies: ["session"]) { it in
            it.server.change { $0.sendsLengthOfPages = false }
            _ = try await it.fileChosen(on: it.link("get"))
            let command = try await it.sites.curlCommand(for: it.link("get"), named: "a.zip", as: it.site)
            #expect(command.hasSignIn)
        }
    }

    @Test func doesNotSaveAPageInPlaceOfAFile() async throws {
        try await withSetup { it in
            await #expect(throws: LinkProblem.notAFile) { try await it.sites.curlCommand(for: it.link("page"), named: nil, as: it.site) }
            await #expect(throws: LinkProblem.needsSignIn) { try await it.sites.curlCommand(for: it.link("get"), named: nil, as: it.site) }
        }
    }
}

@Suite struct ListsOnDiskTests {
    @Test func bringsBackAList() async throws {
        try await withTemporaryFolder { folder in
            let lists = SavedLists(in: folder.appending(path: "Lists")), day = Date(timeIntervalSince1970: 1_766_000_000)
            #expect(lists.list("Xcode", of: SoftwareVersion.self) == nil)
            let version = SoftwareVersion(
                name: "macOS Tahoe 26.7.5", build: "25G450", date: day, stage: .final, neededMacOS: nil, isSigned: nil, macs: .alsoIntel,
                file: FileList.File(path: "a.pkg", link: URL(string: "https://swcdn.apple.com/a.pkg")!, size: 18_400_000_000)
            )
            lists.save([version], as: "Xcode", at: day)
            let saved = try #require(lists.list("Xcode", of: SoftwareVersion.self))
            #expect(saved.entries == [version] && saved.date == day)
            // Something else must not be taken for it.
            #expect(lists.list("Xcode", of: AppleDevice.self) == nil)
            #expect(lists.list("iPhone18,1", of: SoftwareVersion.self) == nil)
        }
    }

    /// If a part of it didn't arrive, the list is only as new as that part.
    @Test func knowsHowOldAListIs() async throws {
        try await withTemporaryFolder { folder in
            let lists = SavedLists(in: folder), device = try #require(AppleDevice(name: "iPhone", identifier: "iPhone1,1"))
            func date() -> TimeInterval? { lists.list("a", of: AppleDevice.self)?.date.timeIntervalSinceReferenceDate }
            lists.save([device], as: "a", isComplete: false, at: Date(timeIntervalSinceReferenceDate: 1))
            #expect(date() == 1)
            lists.save([device, device], as: "a", isComplete: false, at: Date(timeIntervalSinceReferenceDate: 2))
            #expect(date() == 1)
            #expect(lists.list("a", of: AppleDevice.self)?.entries.count == 2)
            lists.save([device], as: "a", at: Date(timeIntervalSinceReferenceDate: 3))
            #expect(date() == 3)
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
