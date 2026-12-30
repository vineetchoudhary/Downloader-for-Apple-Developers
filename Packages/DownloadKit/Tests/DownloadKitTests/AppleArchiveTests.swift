import Foundation
import Security
import Testing
import TestServer
@testable import Downloads
@testable import Sites

/// Archives like the ones that Xcode comes in, made with a certificate authority of their own.
private struct Forge {
    let folder: URL
    let root: SecCertificate

    init(in folder: URL, organization: String = "Apple Inc.") throws {
        self.folder = folder
        try Data("""
            [req]
            distinguished_name=dn
            [dn]
            [ca]
            basicConstraints=critical,CA:TRUE
            [leaf]
            basicConstraints=critical,CA:FALSE
            """.utf8).write(to: folder.appending(path: "ca.cnf"))
        try shell("""
            O=/usr/bin/openssl
            for name in root middle signer stranger; do
              # openssl leaves out a zero at the start of a key. That is 1 in 256, and Apple's tool can't read those.
              until [ "$($O ec -in $name.key -outform der | wc -c)" -eq 121 ]; do
                $O ecparam -name prime256v1 -genkey -noout -out $name.key
              done
            done
            $O req -x509 -new -key root.key -sha256 -days 30 -subj "/O=Test/CN=Root" -config ca.cnf -extensions ca -out root.pem
            $O req -new -key middle.key -subj "/O=Test/CN=Signing CA" -config ca.cnf |
              $O x509 -req -CA root.pem -CAkey root.key -CAcreateserial -sha256 -days 30 -extfile ca.cnf -extensions ca -out middle.pem
            $O req -new -key signer.key -subj "/O=\(organization)/CN=Signer" -config ca.cnf |
              $O x509 -req -CA middle.pem -CAkey middle.key -CAcreateserial -sha256 -days 30 -extfile ca.cnf -extensions leaf -out signer.pem
            cat signer.pem middle.pem root.pem >chain.pem
            $O x509 -in root.pem -outform der -out root.der
            mkdir -p content/Xcode.app/Contents
            echo "It works" >content/Xcode.app/Contents/note.txt
            head -c 9000000 /dev/urandom >content/Xcode.app/Contents/big
            /usr/bin/aa archive -d content -o content.aar
            """, in: folder)
        root = try #require(SecCertificateCreateWithData(nil, Data(contentsOf: folder.appending(path: "root.der")) as CFData))
    }

    func archive(named name: String = "Xcode.aea", signedWith key: String = "signer") throws -> URL {
        try shell("""
            /usr/bin/aea encrypt -profile 0 -i content.aar -o \(name) -sign-priv \(key).key \
              --auth-data-key com.apple.ias.signature.certificate-chain --auth-data chain.pem
            """, in: folder)
        return folder.appending(path: name)
    }
}

private func shell(_ script: String, in folder: URL) throws {
    let process = Process()
    process.executableURL = URL(filePath: "/bin/bash")
    process.arguments = ["-ec", script]
    process.currentDirectoryURL = folder
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    try #require(process.terminationStatus == 0)
}

@MainActor @Suite struct AppleArchiveTests {
    /// Unpacks a copy of the archive in an empty folder, and says what that folder holds in the end.
    private func unpack(_ archive: URL, trusting root: SecCertificate?, in folder: URL) async -> Result<[String], AppleArchive.Problem> {
        do {
            let place = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            let file = place.appending(path: archive.lastPathComponent)
            try FileManager.default.copyItem(at: archive, to: file)
            do {
                _ = try await AppleArchive(file: file, testRoot: root).unpack()
                return .success(try contents(of: place))
            } catch let problem as AppleArchive.Problem {
                let left = try contents(of: place)
                #expect(left == [archive.lastPathComponent], "Nothing half-finished should stay")
                return .failure(problem)
            }
        } catch {
            Issue.record(error)
            return .success([])
        }
    }

    @Test func unpacksOnlyWhatAppleSigned() async throws {
        try await withTemporaryFolder { folder in
            let forge = try Forge(in: folder)
            let good = try forge.archive()
            #expect(await unpack(good, trusting: forge.root, in: folder) == .success(["Xcode.aea", "Xcode.app"]))
            // The very same archive, but now it has to lead to one of Apple's own certificates.
            #expect(await unpack(good, trusting: nil, in: folder) == .failure(.notFromApple))
            // Someone took Apple's certificates, but doesn't have the key.
            let stolen = try forge.archive(named: "Stolen.aea", signedWith: "stranger")
            #expect(await unpack(stolen, trusting: forge.root, in: folder) == .failure(.notFromApple))

            var damaged = try Data(contentsOf: good)
            damaged[damaged.count / 2] ^= 1
            let bad = folder.appending(path: "Damaged.aea")
            try damaged.write(to: bad)
            #expect(await unpack(bad, trusting: forge.root, in: folder) == .failure(.notFromApple))
            try damaged.prefix(100).write(to: bad)
            #expect(await unpack(bad, trusting: forge.root, in: folder) == .failure(.notFromApple))
            try Data("Not an archive".utf8).write(to: bad)
            #expect(await unpack(bad, trusting: forge.root, in: folder) == .failure(.notFromApple))
        }
    }

    /// Developers have certificates from Apple too. Those name the developer.
    @Test func refusesOtherDevelopers() async throws {
        try await withTemporaryFolder { folder in
            let forge = try Forge(in: folder, organization: "Someone Else")
            #expect(await unpack(try forge.archive(), trusting: forge.root, in: folder) == .failure(.notFromApple))
        }
    }

    @Test func refusesAnUnsignedXIP() async throws {
        try await withTemporaryFolder { folder in
            _ = try Forge(in: folder)
            try shell("cd content && /usr/bin/xar -cf ../Xcode.xip Xcode.app", in: folder)
            #expect(await unpack(folder.appending(path: "Xcode.xip"), trusting: nil, in: folder) == .failure(.notFromApple))
        }
    }

    @Test func knowsApplesCertificates() throws {
        let roots = try Set(SystemRoots.all.filter { $0.name.hasPrefix("Apple Root CA") }.map(\.hash))
        #expect(roots == AppleArchive.roots)
    }

    @Test func unpacksXcodeAfterTheDownload() async throws {
        try await withTemporaryFolder { folder in
            let forge = try Forge(in: folder)
            try await withSetup(file: try Data(contentsOf: forge.archive()), checksums: .signedInstead) { it in
                it.list.testRoot = forge.root
                it.server.change { $0.pages["/pub/Xcode.aea.sha256"] = .init(String(repeating: "0", count: 64)) }
                var stops: [Download.State] = []
                it.list.didStop = { stops.append($0.state) }
                it.list.add([FileList.File(path: "Xcode.aea", link: it.link("pub/Xcode.aea"))], from: FileList(title: "Xcode", files: []), to: it.folder)
                #expect(try await it.waitForEnd() == .finished(isVerified: false))
                #expect(try it.download.isSignedByApple == true)
                #expect(it.files == ["Xcode.aea", "Xcode.app"])
                let app = try #require(try it.download.unpackedItem)
                #expect(try String(contentsOf: app.appending(path: "Contents/note.txt"), encoding: .utf8) == "It works\n")
                #expect(stops == [.finished(isVerified: false)], "It should be announced once, at the very end")

                // Another one gets a name of its own, and with the setting off it stays an archive.
                it.list.settings.unpacksXcode = false
                it.list.add(it.link("pub/Xcode.aea"), to: it.folder)
                try await wait(for: "the second to finish") { it.list.downloads.allSatisfy(\.isFinished) }
                #expect(it.list.downloads[0].unpackedItem == nil)
            }
        }
    }

    @Test func warnsOfAFakeXcodeThatStays() async throws {
        try await withSetup(checksums: .signedInstead) { it in
            it.list.discard = { _ in throw CocoaError(.featureUnsupported) }
            it.list.add([FileList.File(path: "Xcode.xip", link: it.link("pub/Xcode.xip"))], from: FileList(title: "Xcode", files: []), to: it.folder)
            let reason = try await it.waitForFailure()
            #expect(reason == "This archive isn't the way Apple signed it. Don't open it, and delete it.")
            #expect(it.files == ["Xcode.xip"])
        }
    }

    @Test func throwsAwayAFakeXcode() async throws {
        try await withSetup(checksums: .signedInstead) { it in
            var discarded: [String] = []
            it.list.discard = {
                discarded.append($0.lastPathComponent)
                try? FileManager.default.removeItem(at: $0)
            }
            it.list.add([FileList.File(path: "Xcode.xip", link: it.link("pub/Xcode.xip"))], from: FileList(title: "Xcode", files: []), to: it.folder)
            let reason = try await it.waitForFailure()
            #expect(reason.contains("isn't the way Apple signed it"))
            #expect(discarded == ["Xcode.xip"])
            #expect(it.files.isEmpty)
        }
    }
}

/// The certificates that macOS trusts by itself.
private enum SystemRoots {
    static var all: [(name: String, hash: String)] {
        get throws {
            var anchors: CFArray?
            try #require(SecTrustCopyAnchorCertificates(&anchors) == errSecSuccess)
            return try #require(anchors as? [SecCertificate]).map {
                (SecCertificateCopySubjectSummary($0) as String? ?? "", sha256Text(of: SecCertificateCopyData($0) as Data))
            }
        }
    }
}

@MainActor @Suite struct QuittingTests {
    @Test func aHalfUnpackedXcodeDoesNotStayBehind() async throws {
        try await withTemporaryFolder { folder in
            let forge = try Forge(in: folder)
            try shell("head -c 900000000 /dev/urandom >content/Xcode.app/Contents/big; /usr/bin/aa archive -d content -o content.aar", in: folder)
            let place = folder.appending(path: "place", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            let file = place.appending(path: "Xcode.aea")
            try FileManager.default.moveItem(at: try forge.archive(), to: file)
            let root = forge.root
            let task = Task { try await AppleArchive(file: file, testRoot: root).unpack() }
            try await wait(for: "it to begin") { try contents(of: place).count == 2 }
            try await Task.sleep(for: .milliseconds(50))
            task.cancel()
            await #expect(throws: (any Error).self) { try await task.value }
            #expect(try contents(of: place) == ["Xcode.aea"])
        }
    }
}
