import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Sites

@MainActor @Suite struct UnpackingTests {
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
        try await withSetup(file: try await archiveOfPhotos()) { it in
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
            try await archiveOfPhotos().write(to: unpacked)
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
        try await withSetup(file: try await archiveOfPhotos()) { it in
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
        try await withSetup(file: try await archiveOfPhotos()) { it in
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

    /// Disks on the network have no Trash.
    @Test func saysIfTheArchiveStays() async throws {
        try await withSetup(file: try await archiveOfPhotos()) { it in
            it.list.settings.unpacksArchives = true
            it.list.discard = { _ in throw CocoaError(.featureUnsupported) }
            it.list.add(it.link("public"), to: it.folder)
            let end = try await it.waitForEnd()
            #expect(end == .finished(isVerified: false))
            #expect(it.files == [TestServer.fileName, "Photos"])
            #expect(try it.download.remark == "The archive couldn't be moved to the Trash")
            #expect(try !it.download.hasOnlyContents, "The archive is still there")
            #expect(try it.download.unpackedItem?.lastPathComponent == "Photos")
        }
    }

    /// They may be parts of something, such as an old backup.
    @Test func leavesThoseThatWereChosenTogether() async throws {
        try await withSetup(file: try await archiveOfPhotos()) { it in
            it.list.settings.unpacksArchives = true
            let trash = watchTrash(of: it.list)
            let files = ["a.zip", "b.zip"].map { FileList.File(path: $0, link: it.link("pub/\($0)")) }
            it.list.add(files, from: FileList(title: "Two", files: files), to: it.folder)
            try await wait(for: "both") { it.list.downloads.allSatisfy(\.isFinished) }
            #expect(it.files == ["a.zip", "b.zip"])
            #expect(trash().isEmpty)
        }
    }

    /// Someone can turn it on when the archive is here already.
    @Test(arguments: [true, false]) func unpacksWhatIsHereAlready(isVerified: Bool) async throws {
        try await withSetup(file: try await archiveOfPhotos()) { it in
            let trash = watchTrash(of: it.list)
            it.list.add(it.link("public"), to: it.folder)
            try await it.expectFile()
            let id = try it.download.id
            if isVerified { it.list.markVerified(id, by: Checksum(kind: .sha256, value: sha256Text(of: it.server.file))) }
            it.list.unpack([id, UUID()])
            #expect(try it.download.state == .unpacking)
            #expect(try await it.waitForEnd() == .finished(isVerified: isVerified))
            #expect(it.files == ["Photos"])
            #expect(trash() == [TestServer.fileName])
            // There is nothing left to do.
            it.list.unpack([id])
            #expect(try it.download.isFinished)
        }
    }

    @Test func leavesFilesWithAWarningAndThoseThatAreGone() async throws {
        try await withSetup(file: try await archiveOfPhotos()) { it in
            it.server.change { $0.bytesPerSecond = 1 << 20 }
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress(1 << 16)
            let id = try it.download.id
            // It isn't here yet.
            it.list.unpack([id])
            #expect(try it.download.state != .unpacking)
            it.list.expect(Checksum(kind: .sha256, value: String(repeating: "0", count: 64)), for: id)
            try await it.expectFile()
            it.list.unpack([id])
            #expect(try it.download.isFinished && it.files == [TestServer.fileName], "It isn't the right file")

            it.list.expect(nil, for: id)
            try FileManager.default.removeItem(at: it.folder.appending(path: TestServer.fileName))
            it.list.unpack([id])
            #expect(try it.download.isFinished && it.download.remark == nil)
        }
    }

    @Test func leavesThemUnlessSomeoneWantsIt() async throws {
        try await withSetup(file: try await archiveOfPhotos()) { it in
            it.list.add(it.link("public"), to: it.folder)
            try await it.expectFile()
        }
    }
}
