import CryptoKit
import Foundation
import Testing
@testable import Downloads

/// One entry of a tar archive, as someone with bad intentions could write it.
private struct Entry {
    var name: String
    var data = Data()
    /// "0" is a file, "1" a second name for one, "2" a link, "5" a folder.
    var kind = "0"
    var target = ""

    var bytes: Data {
        func field(_ text: String, _ size: Int) -> Data { Data(text.utf8.prefix(size)) + Data(count: max(0, size - text.utf8.count)) }
        func number(_ value: Int, _ size: Int) -> Data { field(String(repeating: "0", count: size - 1 - String(value, radix: 8).count) + String(value, radix: 8), size) }
        let start = field(name, 100) + number(0o755, 8) + number(0, 8) + number(0, 8) + number(data.count, 12) + number(0, 12)
        let end = field(kind, 1) + field(target, 100) + Data("ustar\u{0}00".utf8) + Data(count: 247)
        let sum = (start + Data("        ".utf8) + end).reduce(0) { $0 + Int($1) }
        return start + number(sum, 7) + Data(" ".utf8) + end + data + Data(count: (512 - data.count % 512) % 512)
    }
}

private func tar(_ entries: [Entry]) -> Data { entries.reduce(Data()) { $0 + $1.bytes } + Data(count: 1024) }

private func shell(_ script: String, in folder: URL) throws {
    let process = Process()
    process.executableURL = URL(filePath: "/bin/zsh")
    process.arguments = ["-fc", script]
    process.currentDirectoryURL = folder
    try process.run()
    process.waitUntilExit()
    try #require(process.terminationStatus == 0)
}

/// Archives that don't say in advance what is in them.
@Suite struct TarArchiveTests {
    /// Unpacks an archive in a folder of its own.
    private func unpack(_ archive: Data, named name: String = "Things.tar", limit: Int64? = nil, in folder: URL) async throws -> URL {
        let place = folder.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try archive.write(to: place.appending(path: name))
        do {
            let result = place.appending(path: try await Archive(file: place.appending(path: name), limit: limit).unpack())
            #expect(try contents(of: place) == [name, result.lastPathComponent].sorted())
            return result
        } catch {
            #expect(try contents(of: place) == [name], "Nothing half-finished should stay")
            throw error
        }
    }

    @Test(arguments: [
        ("tar", ""), ("tar.gz", "-z"), ("tgz", "-z"), ("tar.bz2", "-j"), ("tbz", "-j"), ("tbz2", "-j"), ("tar.xz", "-J"), ("txz", "-J"),
        ("7z", "--format 7zip"), ("TAR.GZ", "-z"),
    ])
    func opensAllKinds(ending: String, options: String) async throws {
        try await withTemporaryFolder { folder in
            try shell("""
                mkdir -p "Übung 大学/bin"; echo hello >"Übung 大学/bin/tool"; chmod 755 "Übung 大学/bin/tool"
                ln -s bin/tool "Übung 大学/link"; echo 1 >one; echo 2 >two
                /usr/bin/bsdtar \(options) -cf alone "Übung 大学"; /usr/bin/bsdtar \(options) -cf several one two
                """, in: folder)
            let alone = try await unpack(Data(contentsOf: folder.appending(path: "alone")), named: "Tool-1.0.\(ending)", in: folder)
            #expect(alone.lastPathComponent == "Übung 大学")
            #expect(try String(contentsOf: alone.appending(path: "link"), encoding: .utf8) == "hello\n")
            #expect(FileManager.default.isExecutableFile(atPath: alone.appending(path: "bin/tool").path(percentEncoded: false)))
            let several = try await unpack(Data(contentsOf: folder.appending(path: "several")), named: "Tool-1.0.\(ending)", in: folder)
            #expect(several.lastPathComponent == "Tool-1.0")
            #expect(try contents(of: several) == ["one", "two"])
        }
    }

    @Test(arguments: [
        ("a.zip", true), ("A.ZIP", true), ("a-1.0.tar.gz", true), ("a.7z", true), ("a.txz", true), ("a.gz", false), ("a.img.xz", false),
        ("a.tar.zst", false), ("a.rar", false), ("a.dmg", false), ("Xcode_27.xip", false), (".tar.gz", false), ("zip", false),
    ])
    func knowsWhatItCanOpen(name: String, isArchive: Bool) {
        #expect(Archive.isArchive(name) == isArchive)
    }

    /// What the archives try to reach is a folder next to them. Nothing about it may change.
    @Test func neverReachesOutside() async throws {
        try await withTemporaryFolder { folder in
            let outside = folder.appending(path: "outside"), secret = outside.appending(path: "secret")
            try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
            try Data("precious".utf8).write(to: secret)
            try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: secret.path(percentEncoded: false))
            func state() throws -> [String] {
                let values = try FileManager.default.attributesOfItem(atPath: secret.path(percentEncoded: false))
                return try contents(of: outside) + [
                    String(contentsOf: secret, encoding: .utf8), "\(values[.posixPermissions]!)", "\(values[.referenceCount]!)",
                    "\(values[.modificationDate]!)", "\(FileManager.default.listExtendedAttributes(of: secret))",
                ]
            }
            let before = try state(), path = outside.path(percentEncoded: false), new = Data("changed".utf8)
            let traps: [(String, [Entry])] = [
                ("a way up", [Entry(name: "../../outside/new", data: new)]),
                ("a second name", [Entry(name: "x", kind: "1", target: "../../outside/secret"), Entry(name: "x", data: new)]),
                ("a second name with the whole path", [Entry(name: "x", kind: "1", target: path + "/secret"), Entry(name: "x", data: new)]),
                ("a link to a folder", [Entry(name: "d", kind: "2", target: path), Entry(name: "d/secret", data: new), Entry(name: "d/new", data: new)]),
                ("a second name through a link", [
                    Entry(name: "d", kind: "2", target: path), Entry(name: "x", kind: "1", target: "d/secret"), Entry(name: "x", data: new),
                ]),
            ]
            for (name, entries) in traps {
                await #expect(throws: Archive.Problem.self, "\(name)") { _ = try await unpack(tar(entries), in: folder) }
                #expect(try state() == before, "\(name)")
            }
            // These do no harm, and may stay in the folder that they were unpacked in.
            for (name, entries) in [
                ("the whole path", [Entry(name: path + "/new", data: new)]),
                ("a link to a file", [Entry(name: "s", kind: "2", target: path + "/secret"), Entry(name: "s", data: new)]),
                ("only a link", [Entry(name: "s", kind: "2", target: path + "/secret"), Entry(name: "t", data: new)]),
            ] {
                _ = try await unpack(tar(entries), in: folder)
                #expect(try state() == before, "\(name)")
            }
        }
    }

    @Test func saysWhatIsWrong() async throws {
        try await withTemporaryFolder { folder in
            func problem(with archive: Data, named name: String = "Things.tar") async throws -> Archive.Problem? {
                await #expect(throws: Archive.Problem.self) { _ = try await unpack(archive, named: name, in: folder) }
            }
            // The words in these names must not count.
            try shell("""
                touch "Invalid encrypt CRC"; head -c 300000 /dev/urandom >"Invalid encrypt CRC.bin"
                for kind in "gz -z" "xz -J" "bz2 -j"; do set -- ${=kind}; /usr/bin/bsdtar $2 -cf a.tar.$1 Invalid*; done
                /usr/bin/bsdtar --format 7zip --options 7zip:compression=store -cf a.7z Invalid*.bin
                """, in: folder)
            for ending in ["tar.gz", "tar.xz", "tar.bz2", "7z"] {
                let whole = try Data(contentsOf: folder.appending(path: "a.\(ending)"))
                #expect(try await problem(with: whole.prefix(whole.count / 2), named: "a.\(ending)") == .damaged, "\(ending)")
            }
            #expect(try await problem(with: tar([Entry(name: "encrypt.c", data: Data(count: 5000))]).prefix(1200)) == .damaged)
            let trap = tar([Entry(name: "Invalid encrypt CRC", data: Data(count: 10)), Entry(name: "../x", data: Data(count: 10))])
            #expect(try await problem(with: trap) == .leadsOutside)
            #expect(try await problem(with: Data("<html>Sign in</html>".utf8), named: "a.tar.gz") == .damaged)
            #expect(try await problem(with: tar([])) == .empty)
            #expect(try await problem(with: tar([Entry(name: "Ä.txt"), Entry(name: "ä.txt")])) == .sameNames)
            #expect(try await problem(with: tar([Entry(name: "a/B"), Entry(name: "A/b")])) == .sameNames)

            // Changes how a 7z archive says that its file is packed: with a password, or in a way that nobody knows.
            let store = try Data(contentsOf: folder.appending(path: "a.7z"))
            for (coder, expected) in [
                (Data([0x24, 0x06, 0xF1, 0x07, 0x01, 0x02, 0x13, 0x00]), Archive.Problem.needsPassword),
                (Data([0x04, 0x04, 0xF7, 0x11, 0x04]), .unknownForm),
            ] {
                #expect(try await problem(with: packed(store, with: coder), named: "a.7z") == expected)
            }
        }
    }

    /// Puts something else in place of "not packed at all" in the list at the end of a 7z archive.
    private func packed(_ archive: Data, with coder: Data) throws -> Data {
        func number<Number: FixedWidthInteger>(at place: Int, as type: Number.Type) -> Number {
            archive[place..<place + MemoryLayout<Number>.size].reversed().reduce(0) { $0 << 8 | Number($1) }
        }
        func bytes(_ number: some FixedWidthInteger) -> Data { withUnsafeBytes(of: number.littleEndian) { Data($0) } }
        func checksum(_ data: Data) -> UInt32 {
            ~data.reduce(UInt32.max) { sum, byte in (0..<8).reduce(sum ^ UInt32(byte)) { value, _ in value & 1 == 1 ? value >> 1 ^ 0xEDB8_8320 : value >> 1 } }
        }
        let start = 32 + Int(number(at: 12, as: UInt64.self))
        var list = Data(archive[start...])
        let old = try #require(list.firstRange(of: Data([0x0B, 0x01, 0x00, 0x01, 0x01, 0x00])))
        list.replaceSubrange(old, with: Data([0x0B, 0x01, 0x00, 0x01]) + coder)
        let place = bytes(UInt64(start - 32)) + bytes(UInt64(list.count)) + bytes(checksum(list))
        return archive[0..<8] + bytes(checksum(place)) + place + archive[32..<start] + list
    }

    /// Whoever reads from a pipe waits until someone writes something into it. Here, that would be never.
    @Test(.timeLimit(.minutes(1))) func refusesWhatIsNeitherAFileNorAFolder() async throws {
        try await withTemporaryFolder { folder in
            for name in ["pipe", "a/b/pipe"] {
                await #expect(throws: Archive.Problem.oddThings) {
                    _ = try await unpack(tar([Entry(name: "note", data: Data([1])), Entry(name: name, kind: "6")]), in: folder)
                }
            }
        }
    }

    @Test func keepsTheNewerOfTwoFilesWithOneName() async throws {
        try await withTemporaryFolder { folder in
            let result = try await unpack(tar([Entry(name: "a", data: Data("old".utf8)), Entry(name: "a", data: Data("new".utf8))]), in: folder)
            #expect(try String(contentsOf: result, encoding: .utf8) == "new")
        }
    }

    /// A few hundred kilobytes can hold hundreds of megabytes.
    @Test func stopsBeforeTheDiskIsFull() async throws {
        try await withTemporaryFolder { folder in
            try shell("head -c 300000000 /dev/zero >zeros; /usr/bin/bsdtar -czf a.tgz zeros; rm zeros", in: folder)
            let archive = try Data(contentsOf: folder.appending(path: "a.tgz"))
            #expect(archive.count < 1_000_000)
            await #expect(throws: Archive.Problem.noSpace(needed: nil)) { _ = try await unpack(archive, named: "a.tgz", limit: 5_000_000, in: folder) }
            await #expect(throws: Archive.Problem.noSpace(needed: nil)) { _ = try await unpack(archive, named: "a.tgz", limit: 1000, in: folder) }
        }
    }

    @Test func readsWhatBsdtarSaysWithoutTheProgramsName() async throws {
        try await withTemporaryFolder { folder in
            // A folder in the place of a file that comes later.
            let archive = tar([Entry(name: "a/b", data: Data([1])), Entry(name: "a", data: Data([1]))])
            let problem = await #expect(throws: Archive.Problem.self) { _ = try await unpack(archive, in: folder) }
            guard case .failed(let reason) = problem else { throw try #require(problem) }
            #expect(!reason.isEmpty && !reason.contains("bsdtar"))
        }
    }
}

extension FileManager {
    fileprivate func listExtendedAttributes(of file: URL) -> Int { listxattr(file.path(percentEncoded: false), nil, 0, 0) }
}
