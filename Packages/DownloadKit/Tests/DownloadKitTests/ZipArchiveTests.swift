import Foundation
import Testing
@testable import Downloads

/// Something in an archive made by hand. No proper tool makes the bad ones.
private struct Entry {
    var name: Data
    var content: Data
    var kind = S_IFREG
    /// A name stands in the archive twice. This one comes right before the content.
    var otherName: Data?
    /// What the archive says, if it isn't true.
    var size: Int?

    init(_ name: String, _ content: String = "x", otherName: String? = nil, size: Int? = nil) {
        self.init(Data(name.utf8), Data(content.utf8), otherName: otherName, size: size)
    }

    init(_ name: Data, _ content: Data, otherName: String? = nil, size: Int? = nil) {
        self.name = name
        self.content = content
        self.otherName = otherName.map { Data($0.utf8) }
        self.size = size
    }

    static func link(_ name: String, to target: String) -> Entry {
        var entry = Entry(name, target)
        entry.kind = S_IFLNK
        return entry
    }
}

/// - Parameter start: What the file begins with, before the archive.
private func zip(_ entries: [Entry], after start: Data = Data()) -> Data {
    func bytes(_ numbers: (value: Int, count: Int)...) -> Data {
        Data(numbers.flatMap { number in (0..<number.count).map { UInt8(truncatingIfNeeded: number.value >> ($0 * 8)) } })
    }
    var files = start
    var list = Data()
    for entry in entries {
        let size = entry.size ?? entry.content.count
        let shortSize = min(size, Int(UInt32.max))
        let extra = size == shortSize ? Data() : bytes((1, 2), (8, 2), (size, 8))
        let otherName = entry.otherName ?? entry.name
        let checksum = Int(~entry.content.reduce(~UInt32(0)) { checksum, byte in
            (0..<8).reduce(checksum ^ UInt32(byte)) { checksum, _ in checksum >> 1 ^ (checksum & 1) * 0xEDB8_8320 }
        })
        let place = files.count
        let numbers = bytes((20, 2), (0, 8), (checksum, 4), (entry.content.count, 4), (shortSize, 4))
        files += bytes((0x0403_4B50, 4)) + numbers + bytes((otherName.count, 2), (0, 2)) + otherName + entry.content
        list += bytes((0x0201_4B50, 4), (0x0314, 2)) + numbers
        list += bytes((entry.name.count, 2), (extra.count, 2), (0, 8), (Int(entry.kind | 0o755), 2), (place, 4))
        list += entry.name + extra
    }
    let count = (entries.count, 2)
    return files + list + bytes((0x0605_4B50, 4), (0, 4), count, count, (list.count, 4), (files.count, 4), (0, 2))
}

private func succeeds(_ script: String, in folder: URL) throws -> Bool {
    let process = Process()
    process.executableURL = URL(filePath: "/bin/bash")
    process.arguments = ["-ec", script]
    process.currentDirectoryURL = folder
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus == 0
}

private func shell(_ script: String, in folder: URL) throws { try #require(try succeeds(script, in: folder)) }

/// Links in these archives may only lead to places inside the folder of the test. An early version of the code followed
/// one to /tmp, and deleted everything there.
@Suite struct ZipArchiveTests {
    /// What macOS writes on everything that was downloaded.
    private let mark = "0083;6a4f5e00;Downloader;11111111-2222-3333-4444-555555555555"

    private func mark(of item: URL) -> String {
        var text = [UInt8](repeating: 0, count: 200)
        let size = getxattr(item.path(percentEncoded: false), "com.apple.quarantine", &text, text.count, 0, XATTR_NOFOLLOW)
        return String(decoding: text.prefix(max(0, size)), as: UTF8.self)
    }

    /// Unpacks an archive in a folder of its own, and makes sure that only what should be there is there.
    private func unpack(_ archive: Data, named name: String = "Things.zip", in folder: URL) async throws -> URL {
        let place = folder.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let file = place.appending(path: name)
        try archive.write(to: file)
        try #require(setxattr(file.path(percentEncoded: false), "com.apple.quarantine", mark, mark.utf8.count, 0, 0) == 0)
        do {
            let result = place.appending(path: try await Archive(file: file).unpack())
            #expect(try contents(of: place) == [name, result.lastPathComponent].sorted())
            for item in try [""] + FileManager.default.subpathsOfDirectory(atPath: result.path(percentEncoded: false)) {
                #expect(mark(of: item.isEmpty ? result : result.appending(path: item)) == mark, "\(item) should be marked")
            }
            return result
        } catch {
            #expect(try contents(of: place) == [name], "Nothing half-finished should stay")
            #expect(try succeeds("! /bin/ls -lde . | grep -qE '^ +[0-9]+: ' && ! /usr/bin/xattr . | grep -q note", in: place))
            throw error
        }
    }

    /// What the Finder would store about an item that nobody may delete or change.
    private func lock(in folder: URL) throws -> Data {
        try shell("""
            touch locked
            /usr/bin/xattr -w org.example.note hello locked
            /bin/chmod +a "everyone deny delete,write,writeattr,writeextattr" locked
            /usr/bin/ditto -c -k --sequesterRsrc locked locked.zip
            /usr/bin/unzip -p locked.zip __MACOSX/._locked >lock
            /bin/chmod -N locked
            """, in: folder)
        return try Data(contentsOf: folder.appending(path: "lock"))
    }

    @Test func neverTouchesWhatALinkLeadsTo() async throws {
        try await withTemporaryFolder { folder in
            let lock = try lock(in: folder)
            // Someone's documents, two folders above the place where the archive is unpacked.
            try shell("""
                mkdir -p precious/deep
                echo one >precious/a
                echo two >precious/deep/b
                chmod 640 precious/a
                chmod +a "everyone deny delete" precious
                """, in: folder)
            // Or the folder of the test could not be deleted, either.
            defer { try? shell("chmod -N precious", in: folder) }
            let state = "ls -lde precious precious/* precious/deep/*; cat precious/a precious/deep/b; xattr -r precious"
            try shell("(\(state)) >before", in: folder)

            let target = "../../precious", absolute = folder.appending(path: "precious").path(percentEncoded: false)
            let locks = ["__MACOSX/._a", "__MACOSX/a/._b", "__MACOSX/a/._link", "__MACOSX/._link"].map { Entry(Data($0.utf8), lock) }
            let deep = (1...30).map { String(repeating: "\(String(repeating: "d", count: 60))/", count: $0) + "file" }.map { Entry($0) }
            let archives: [[Entry]] = [
                [.link("link", to: target)],
                [Entry("a/b"), .link("a/link", to: "../\(target)"), .link("link", to: target), .link("other", to: absolute)],
                // Things that can't be deleted at first, together with links.
                [Entry("a/b"), .link("a/link", to: absolute), .link("link", to: absolute)] + locks,
                [Entry("a/b"), .link("a/link", to: absolute), .link("link", to: absolute)] + locks + deep,
                // These fail in the middle, so everything has to be cleaned up.
                [.link("link", to: absolute), Entry("link/evil")] + locks,
                [.link("link", to: target), Entry("a/b"), Entry("link/a", "evil"), Entry("link/deep/b", "evil")] + locks,
                [.link("link", to: absolute), Entry(Data("__MACOSX/link/._a".utf8), lock), Entry("c", size: 5)] + locks,
            ]
            for (number, archive) in archives.enumerated() {
                let result = try? await unpack(zip(archive), in: folder)
                try #require(try succeeds("(\(state)) | cmp - before", in: folder), "Archive \(number) has changed something")
                guard let result else { continue }
                // And someone who deletes the result doesn't lose anything else, either.
                try FileManager.default.removeItem(at: result)
                try #require(try succeeds("(\(state)) | cmp - before", in: folder), "Deleting \(number) has changed something")
            }
        }
    }

    @Test func behavesLikeTheFinder() async throws {
        try await withTemporaryFolder { folder in
            let clutter = [Entry(".DS_Store"), Entry(Data("__MACOSX/._a.txt".utf8), try lock(in: folder))]
            let one = try await unpack(zip([Entry("Folder/a.txt"), Entry("Folder/b/c.txt")] + clutter), in: folder)
            #expect(one.lastPathComponent == "Folder")
            #expect(try FileManager.default.subpathsOfDirectory(atPath: one.path).sorted() == ["a.txt", "b", "b/c.txt"])

            let several = try await unpack(zip([Entry("a.txt", "good"), Entry("b.txt")]), in: folder)
            #expect(several.lastPathComponent == "Things")
            #expect(try contents(of: several) == ["a.txt", "b.txt"])
            #expect(try String(contentsOf: several.appending(path: "a.txt"), encoding: .utf8) == "good")

            // Nothing that is there already is touched.
            let file = several.deletingLastPathComponent().appending(path: "Things.zip")
            #expect(try await Archive(file: file).unpack() == "Things 2")
            // A server could hide a file like this in someone's home folder.
            #expect(try await unpack(zip([Entry(".zshrc")]), in: folder).lastPathComponent == "zshrc")
        }
    }

    /// A signature covers the links in a framework. For a script, it is in the extended attributes.
    @Test func keepsSignedAppsIntact() async throws {
        try await withTemporaryFolder { folder in
            try shell("""
                A=Tiny.app/Contents
                F=$A/Frameworks/Fake.framework
                mkdir -p $A/MacOS $F/Versions/A/Resources
                cp /usr/bin/true $A/MacOS/Tiny
                cp /usr/bin/true $F/Versions/A/Fake
                ln -s A $F/Versions/Current
                ln -s Versions/Current/Fake $F/Fake
                ln -s Versions/Current/Resources $F/Resources
                for name in Tiny:$A Fake:$F/Versions/A/Resources; do
                  /usr/bin/plutil -create xml1 ${name#*:}/Info.plist
                  /usr/bin/plutil -insert CFBundleExecutable -string ${name%:*} ${name#*:}/Info.plist
                  /usr/bin/plutil -insert CFBundleIdentifier -string org.example.${name%:*} ${name#*:}/Info.plist
                done
                printf '#!/bin/sh\\n' >$A/MacOS/script
                /usr/bin/codesign -f -s - $F $A/MacOS/script
                /usr/bin/codesign -f -s - Tiny.app
                chmod 555 $A/MacOS/script
                # As if someone had already allowed it to open.
                /usr/bin/xattr -w com.apple.quarantine "00c3;6a4f5e00;Safari;" $A/MacOS/Tiny
                /usr/bin/ditto -c -k --sequesterRsrc --keepParent Tiny.app Tiny.zip
                """, in: folder)
            let app = try await unpack(Data(contentsOf: folder.appending(path: "Tiny.zip")), in: folder)
            #expect(app.lastPathComponent == "Tiny.app")
            #expect(try succeeds("/usr/bin/codesign --verify --deep --strict Tiny.app", in: app.deletingLastPathComponent()))
            #expect(try succeeds("test -x MacOS/script; test -h Frameworks/Fake.framework/Fake", in: app.appending(path: "Contents")))
        }
    }

    @Test func refusesWhatLeadsOutside() async throws {
        try await withTemporaryFolder { folder in
            let traps: [[Entry]] = [
                [Entry("a.txt"), Entry("../evil")],
                [Entry("a.txt"), Entry("\(folder.path)/evil")],
                [Entry("a.txt", otherName: "../evil")],
                [.link("link", to: ".."), Entry("link/evil")],
            ]
            for trap in traps {
                await #expect(throws: Archive.Problem.leadsOutside) { _ = try await unpack(zip(trap), in: folder) }
            }
            #expect(try !contents(of: folder).contains("evil"))

            let fine = [
                Entry("b/c.txt"), .link("a", to: "b/d"), .link("b/d", to: "../b/./c.txt"), .link("nowhere", to: "b/missing"),
            ]
            let result = try await unpack(zip(fine), in: folder)
            #expect(try contents(of: result) == ["a", "b", "nowhere"])
        }
    }

    /// Archives can forbid to delete or change what is in them, and even the folder around them.
    @Test func takesLocksAway() async throws {
        try await withTemporaryFolder { folder in
            let lock = try lock(in: folder)
            let locks = ["__MACOSX/._a", "__MACOSX/a/._b.txt"].map { Entry(Data($0.utf8), lock) }
            let result = try await unpack(zip([Entry("a/b.txt")] + locks), in: folder)
            try "changed".write(to: result.appending(path: "b.txt"), atomically: false, encoding: .utf8)
            try FileManager.default.removeItem(at: result)
            await #expect(throws: Archive.Problem.self) {
                _ = try await unpack(zip([Entry("a.txt"), Entry(Data("b.txt".utf8), lock, otherName: "._..")]), in: folder)
            }

            try shell("mkdir -p shut/in; touch shut/in/file; chmod 500 shut/in; ditto -c -k --keepParent shut shut.zip; chmod 700 shut/in", in: folder)
            let shut = try await unpack(Data(contentsOf: folder.appending(path: "shut.zip")), in: folder)
            try FileManager.default.removeItem(at: shut)
        }
    }

    @Test func saysWhatIsWrong() async throws {
        try await withTemporaryFolder { folder in
            func problem(with archive: Data) async throws -> Archive.Problem? {
                await #expect(throws: Archive.Problem.self) { _ = try await unpack(archive, in: folder) }
            }
            let good = zip([Entry("a.txt", "good"), Entry("b.txt")])
            var damaged = good
            damaged.replaceSubrange(try #require(good.range(of: Data("good".utf8))), with: Data("evil".utf8))
            #expect(try await problem(with: damaged) == .damaged)
            #expect(try await problem(with: good.dropLast(30)) == .damaged)
            #expect(try await problem(with: Data("<html>Not found</html>".utf8)) == .damaged)
            #expect(try await problem(with: zip([])) == .empty)
            #expect(try await problem(with: zip([Entry("README"), Entry("readme")])) == .sameNames)
            #expect(try await problem(with: zip([Entry("big", size: 1 << 60)])) == .noSpace(needed: 1 << 60))
            try shell("echo secret >a.txt; /usr/bin/zip -q -P test Secret.zip a.txt", in: folder)
            #expect(try await problem(with: Data(contentsOf: folder.appending(path: "Secret.zip"))) == .needsPassword)
        }
    }

    @Test func stopsWhatHoldsMoreThanItSays() async throws {
        try await withTemporaryFolder { folder in
            let zeros = Data(count: 3_000_000)
            await #expect(throws: Archive.Problem.holdsMore) {
                _ = try await unpack(zip([Entry(Data("bomb".utf8), zeros, size: 10)]), in: folder)
            }
            // bsdtar takes this for a tar archive, because of how it begins. So the list at the end says nothing about it.
            try zeros.write(to: folder.appending(path: "zeros"))
            try shell("""
                touch $'PK\\003\\004'
                /usr/bin/bsdtar -c --format ustar --no-mac-metadata --no-xattrs -f start.tar $'PK\\003\\004' zeros
                """, in: folder)
            let start = try Data(contentsOf: folder.appending(path: "start.tar"))
            await #expect(throws: Archive.Problem.holdsMore) {
                _ = try await unpack(zip([Entry("harmless.txt")], after: start), in: folder)
            }
        }
    }

    @Test func readsNamesInAnyAlphabet() async throws {
        try await withTemporaryFolder { folder in
            let names = [
                (Data([0x9A]) + Data("bung.txt".utf8), "Übung.txt"), (try #require("説明書.txt".data(using: .shiftJIS)), "説明書.txt"),
                (Data("大学 é.txt".utf8), "大学 é.txt"),
            ]
            for (name, text) in names {
                let result = try await unpack(zip([Entry(name, Data())]), in: folder)
                #expect(result.lastPathComponent == text)
            }
        }
    }

    /// Someone can be faster than the program.
    @Test(.timeLimit(.minutes(1))) func stopsAProgramThatHasJustStarted() async throws {
        try await withTemporaryFolder { folder in
            let task = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return try await run([["/bin/sleep", "30"]], in: folder)
            }
            let time = await ContinuousClock().measure {
                await #expect(throws: CancellationError.self) { _ = try await task.value }
            }
            #expect(time < .seconds(20))
        }
    }

    /// Until then, it can still write something into a folder that is about to be deleted.
    @Test(.timeLimit(.minutes(1))) func waitsForTheEndOfAProgram() async throws {
        try await withTemporaryFolder { folder in
            let script = "trap '/bin/sleep 1; : >done; exit' TERM; : >ready; repeat 300 { /bin/sleep 0.1 }"
            let task = Task { try await run([["/bin/zsh", "-fc", script]], in: folder) }
            try await wait(for: "it to begin") { try contents(of: folder) == ["ready"] }
            task.cancel()
            await #expect(throws: CancellationError.self) { _ = try await task.value }
            #expect(try contents(of: folder) == ["done", "ready"])
        }
    }

    @Test func leavesNothingWhenCancelled() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Many.zip")
            try zip((1...20_000).map { Entry("\($0)") }).write(to: file)
            let task = Task { try await Archive(file: file).unpack() }
            try await wait(for: "it to begin") { try contents(of: folder).count == 2 }
            try await Task.sleep(for: .milliseconds(200))
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(try contents(of: folder) == ["Many.zip"])
            try await wait(for: "bsdtar to stop") { try !succeeds("exec /usr/bin/pgrep -f '\(file.path)'", in: folder) }
        }
    }
}
