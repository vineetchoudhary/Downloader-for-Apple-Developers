import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Engine
@testable import Sites

/// What comes after everything has arrived can take minutes. The app may be closed in the middle of it, or crash.
@MainActor @Suite struct RestartTests {
    private let mismatch = "Doesn't match the checksum you have for it"

    /// Starts the app with a complete file that wasn't compared or unpacked to the end.
    private func restart(
        with content: Data, unpacks: Bool = false, change: (inout Download, URL) throws -> Void = { _, _ in },
        _ check: (DownloadList, _ files: URL) async throws -> Void
    ) async throws {
        try await withTemporaryFolder { folder in
            let files = folder.appending(path: "files", directoryHint: .isDirectory), saved = folder.appending(path: "Downloads.json")
            try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
            try content.write(to: files.appending(path: "Photos.zip"))
            var download = Download(link: URL(string: "https://example.com/Photos.zip")!, siteID: nil, folder: files)
            download.fileName = "Photos.zip"
            download.originalName = "Photos.zip"
            download.bytesDone = Int64(content.count)
            // Comparing is saved like this, too, because older versions don't know a state for it.
            download.state = .unpacking
            try change(&download, files)
            try JSONEncoder().encode([download]).write(to: saved)
            var settings = DownloadSettings()
            settings.unpacksArchives = unpacks
            let list = DownloadList(
                engine: DownloadEngine(program: aria2), sites: SiteList(builtIn: [], savedAt: nil), settings: settings, savedAt: saved,
                retryDelay: .milliseconds(200)
            )
            list.discard = {
                // By now, this start has to count, in case the app crashes.
                #expect(try JSONDecoder().decode([Download].self, from: Data(contentsOf: saved))[0].restarts == 1)
                try FileManager.default.removeItem(at: $0)
            }
            await list.startEngine()
            try await wait(for: "the last steps") { list.downloads[0].isFinished }
            try await check(list, files)
            #expect(list.downloads[0].restarts == nil)
            await list.stopEngine()
        }
    }

    @Test(arguments: [true, false]) func comparesTheFileAfterAll(isRight: Bool) async throws {
        let content = Data("Everything is here".utf8)
        try await restart(with: content) { download, _ in
            download.wanted = Checksum(kind: .sha256, value: isRight ? sha256Text(of: content) : String(repeating: "0", count: 64))
        } _: { list, files in
            #expect(list.downloads[0].state == .finished(isVerified: isRight))
            #expect(list.downloads[0].remark == (isRight ? nil : mismatch))
            let names = try contents(of: files)
            #expect(names == ["Photos.zip"])
        }
    }

    @Test func unpacksTheArchiveAfterAll() async throws {
        try await restart(with: archiveOfPhotos(), unpacks: true) { list, files in
            #expect(list.downloads[0].unpackedItem?.lastPathComponent == "Photos")
            let names = try contents(of: files)
            #expect(names == ["Photos"])
        }
    }

    /// It is unpacked in a hidden folder first, and nobody would ever find that.
    @Test(arguments: [true, false]) func nothingHiddenStaysBehind(unpacks: Bool) async throws {
        try await restart(with: archiveOfPhotos(), unpacks: unpacks) { download, files in
            let half = files.appending(path: ".\(download.id.uuidString)"), outside = files.deletingLastPathComponent().appending(path: "outside")
            for folder in [half, outside] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try Data("1".utf8).write(to: folder.appending(path: "one"))
            }
            // Whatever a link leads to is none of its business.
            try FileManager.default.createSymbolicLink(at: half.appending(path: "link"), withDestinationURL: outside)
            if !unpacks { download.state = .finished(isVerified: false) }
        } _: { _, files in
            try await wait(for: "the hidden folder to go") { try contents(of: files) == [unpacks ? "Photos" : "Photos.zip"] }
            #expect(try contents(of: files.deletingLastPathComponent().appending(path: "outside")) == ["one"])
        }
    }

    /// After a crash, the program that was unpacking goes on. What it puts into the folder must not get in the way.
    @Test(.timeLimit(.minutes(1))) func anOldProgramDoesNotGetInTheWay() async throws {
        var old: pid_t = 0
        try await restart(with: archiveOfPhotos(), unpacks: true) { download, files in
            let half = files.appending(path: ".\(download.id.uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: half, withIntermediateDirectories: true)
            // It makes a new file every few milliseconds, for a minute at the most. Without its parent, it is like one from
            // before a crash.
            let parent = Process(), pipe = Pipe()
            parent.executableURL = URL(filePath: "/bin/zsh")
            parent.arguments = ["-fc", "zmodload zsh/zselect; (repeat 6000 { mkdir -p a/b; : >a/b/$RANDOM; zselect -t 1 }) >/dev/null & echo $!"]
            parent.currentDirectoryURL = half
            parent.standardOutput = pipe
            try parent.run()
            parent.waitUntilExit()
            old = try #require(pid_t(String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)))
            #expect(kill(old, 0) == 0)
        } _: { list, files in
            #expect(list.downloads[0].unpackedItem?.lastPathComponent == "Photos")
            #expect(list.downloads[0].remark == nil)
            let names = try contents(of: files)
            #expect(names == ["Photos"])
            #expect(kill(old, 0) == -1)
        }
    }

    /// The disk with the file can take a while longer than the app, or be somewhere else.
    @Test(arguments: [true, false]) func waitsForTheDisk(unpacks: Bool) async throws {
        try await restart(with: archiveOfPhotos(), unpacks: unpacks) { download, files in
            if !unpacks { download.wanted = Checksum(kind: .sha256, value: sha256Text(of: try Data(contentsOf: files.appending(path: "Photos.zip")))) }
            // A link to a disk that isn't there stands in for the disk itself.
            download.folder = files.deletingLastPathComponent().appending(path: "disk")
            try FileManager.default.createSymbolicLink(at: download.folder, withDestinationURL: URL(filePath: "/Volumes/\(UUID().uuidString)"))
        } _: { list, files in
            #expect(list.downloads[0].remark == "Not \(unpacks ? "unpacked" : "checked") yet, because its disk isn't connected")
            let disk = list.downloads[0].folder
            try FileManager.default.removeItem(at: disk)
            try FileManager.default.createSymbolicLink(at: disk, withDestinationURL: files)
            try await wait(for: "the last steps") { list.downloads[0].waitsForDisk == nil && list.downloads[0].isFinished }
            #expect(list.downloads[0].state == .finished(isVerified: !unpacks))
            #expect(list.downloads[0].remark == nil)
            let names = try contents(of: files)
            #expect(names == [unpacks ? "Photos" : "Photos.zip"])
        }
    }

    /// Apple's list of checksums only comes with a connection.
    @Test func comparesAnInstallerOnceThereIsAConnection() async throws {
        try await withTemporaryFolder { folder in
            let server = try await TestServer(fileSize: 100_000), saved = folder.appending(path: "Downloads.json")
            func bytes(_ number: some FixedWidthInteger) -> Data { withUnsafeBytes(of: number.littleEndian) { Data($0) } }
            let start = Data("CNKL".utf8) + bytes(UInt32(36)) + Data([1, 1, 2, 0]) + bytes(UInt64(1)) + bytes(UInt64(36)) + bytes(UInt64(72))
            let list = start + bytes(UInt32(server.file.count)) + Data(SHA256.hash(data: server.file))
            server.change {
                $0.pages["/pub/a.pkg.integrityDataV1"] = .init(list)
                $0.isDown = true
            }
            let site = testSite(at: server, checksums: .inPieces)
            try server.file.write(to: folder.appending(path: "a.pkg"))
            var download = Download(link: server.address.appending(path: "pub/a.pkg"), siteID: site.id, folder: folder)
            download.fileName = "a.pkg"
            download.state = .unpacking
            download.restarts = 1
            try JSONEncoder().encode([download]).write(to: saved)
            let downloads = DownloadList(
                engine: DownloadEngine(program: aria2), sites: SiteList(builtIn: [site], savedAt: nil), savedAt: saved, retryDelay: .milliseconds(200)
            )
            await downloads.startEngine()
            // Waiting is no reason to give up after the next start.
            try await wait(for: "it to notice") { downloads.downloads[0].restarts == nil }
            #expect(downloads.downloads[0].state == .comparing)
            server.change { $0.isDown = false }
            try await wait(for: "the comparison") { downloads.downloads[0].isFinished }
            #expect(downloads.downloads[0].state == .finished(isVerified: true))
            #expect(downloads.downloads[0].remark == nil)
            await downloads.stopEngine()
        }
    }

    /// Otherwise, an archive that makes the app crash would do that at every start.
    @Test(arguments: [true, false]) func givesUpInTheEnd(unpacks: Bool) async throws {
        try await restart(with: archiveOfPhotos(), unpacks: unpacks) { download, _ in
            download.restarts = 2
            if !unpacks { download.wanted = Checksum(kind: .sha256, value: String(repeating: "0", count: 64)) }
        } _: { list, files in
            #expect(list.downloads[0].remark == (unpacks ? "Not unpacked: The app was closed in the middle of it." : "Couldn't be compared with the checksum you have for it"))
            let names = try contents(of: files)
            #expect(names == ["Photos.zip"])
        }
    }

    /// The list itself says that a file is gone.
    @Test func leavesFilesThatAreGoneAlone() async throws {
        try await restart(with: Data("Gone".utf8)) { download, files in
            download.wanted = Checksum(kind: .sha256, value: String(repeating: "0", count: 64))
            try FileManager.default.removeItem(at: files.appending(path: "Photos.zip"))
        } _: { list, _ in
            #expect(list.downloads[0].remark == nil)
        }
    }

    /// That is something else than a wrong checksum.
    @Test func saysIfTheFileCannotBeRead() async throws {
        try await restart(with: Data("Locked".utf8)) { download, files in
            download.wanted = Checksum(kind: .sha256, value: sha256Text(of: Data("Locked".utf8)))
            try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: files.appending(path: "Photos.zip").path(percentEncoded: false))
        } _: { list, _ in
            #expect(list.downloads[0].state == .finished(isVerified: false))
            #expect(list.downloads[0].remark == "Couldn't be compared with the checksum you have for it")
        }
    }
}
