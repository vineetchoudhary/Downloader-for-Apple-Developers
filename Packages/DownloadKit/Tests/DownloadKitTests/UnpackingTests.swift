import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Sites

@MainActor @Suite struct UnpackingTests {
    /// A ZIP file with a folder in it. What is in there is random, so that it doesn't get any smaller.
    private func archive() async throws -> Data {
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

    /// Only those archives that went to the Trash.
    private func watchTrash(of list: DownloadList) -> () -> [String] {
        let names = Names()
        list.discard = { file in
            names.all.append(file.lastPathComponent)
            try? FileManager.default.removeItem(at: file)
        }
        return { names.all }
    }

    @MainActor private final class Names { var all: [String] = [] }

    @Test func leavesWhatWasInAZIPAndNothingElse() async throws {
        try await withSetup(file: try await archive()) { it in
            it.list.settings.unpacksArchives = true
            let trash = watchTrash(of: it.list)
            it.list.add(it.link("public"), to: it.folder)
            let end = try await it.waitForEnd()
            #expect(end == .finished(isVerified: false))
            #expect(it.files == ["Photos"])
            #expect(try contents(of: it.folder.appending(path: "Photos")) == ["one.jpg", "two.jpg"])
            #expect(trash() == [TestServer.fileName])
            #expect(try it.download.unpackedItem?.lastPathComponent == "Photos")
            #expect(try it.download.hasOnlyContents)
            #expect(try it.download.isSignedByApple == nil)
        }
    }

    @Test func leavesWhatWasInATarFile() async throws {
        let archive = try await withTemporaryFolder { folder in
            let unpacked = folder.appending(path: "Photos.zip"), place = folder.appending(path: "a.tar.gz")
            try await self.archive().write(to: unpacked)
            _ = try await Archive(file: unpacked).unpack()
            let result = try await run([["/usr/bin/bsdtar", "-czf", place.path(percentEncoded: false), "Photos"]], in: folder)
            #expect(result.statuses == [0])
            return try Data(contentsOf: place)
        }
        try await withSetup(file: archive) { it in
            it.list.settings.unpacksArchives = true
            let trash = watchTrash(of: it.list)
            let file = FileList.File(path: "Photos-1.0.tar.gz", link: it.link("public"))
            it.list.add([file], from: FileList(title: "Photos", files: [file]), to: it.folder)
            let end = try await it.waitForEnd()
            #expect(end == .finished(isVerified: false))
            #expect(it.files == ["Photos"])
            #expect(trash() == ["Photos-1.0.tar.gz"])
        }
    }

    @Test func comparesTheChecksumFirst() async throws {
        try await withSetup(file: try await archive()) { it in
            it.list.settings.unpacksArchives = true
            _ = watchTrash(of: it.list)
            it.server.change { $0.bytesPerSecond = 1 << 20 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress(1 << 16)
            it.list.expect(Checksum(kind: .sha256, value: sha256Text(of: it.server.file)), for: try it.download.id)
            #expect(try await it.waitForEnd() == .finished(isVerified: true))
            #expect(it.files == ["Photos"])
        }
    }

    @Test func leavesAZIPThatIsNotTheRightOne() async throws {
        try await withSetup(file: try await archive()) { it in
            it.list.settings.unpacksArchives = true
            let trash = watchTrash(of: it.list)
            it.server.change { $0.bytesPerSecond = 1 << 20 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress(1 << 16)
            it.list.expect(Checksum(kind: .sha256, value: String(repeating: "0", count: 64)), for: try it.download.id)
            try await it.expectFile()
            #expect(trash().isEmpty)
        }
    }

    @Test func keepsOneThatCannotBeUnpacked() async throws {
        try await withSetup { it in
            it.list.settings.unpacksArchives = true
            let trash = watchTrash(of: it.list)
            it.list.add(it.link("public"), to: it.folder)
            try await it.expectFile()
            #expect(try it.download.remark?.hasPrefix("Not unpacked: This archive is damaged") == true)
            #expect(trash().isEmpty)
        }
    }

    /// They may be parts of something, such as an old backup.
    @Test func leavesThoseThatWereChosenTogether() async throws {
        try await withSetup(file: try await archive()) { it in
            it.list.settings.unpacksArchives = true
            let trash = watchTrash(of: it.list)
            let files = ["a.zip", "b.zip"].map { FileList.File(path: $0, link: it.link("pub/\($0)")) }
            it.list.add(files, from: FileList(title: "Two", files: files), to: it.folder)
            try await wait(for: "both") { it.list.downloads.allSatisfy(\.isFinished) }
            #expect(it.files == ["a.zip", "b.zip"])
            #expect(trash().isEmpty)
        }
    }

    @Test func leavesThemUnlessSomeoneWantsIt() async throws {
        try await withSetup(file: try await archive()) { it in
            it.list.add(it.link("public"), to: it.folder)
            try await it.expectFile()
        }
    }
}
