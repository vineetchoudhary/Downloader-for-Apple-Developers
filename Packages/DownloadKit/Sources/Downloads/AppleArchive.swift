import CryptoKit
import Foundation
import Security

/// The archive that Xcode comes in. Apple signs it, so nobody has to list a checksum for it.
struct AppleArchive {
    enum Problem: LocalizedError, Equatable {
        /// Or damaged. A signature can't tell the difference.
        case notFromApple
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .notFromApple: "This archive isn't the way Apple signed it, so it was moved to the Trash."
            case .failed(let reason) where reason.contains("No space left"): "There isn't enough free space on the disk."
            case .failed(let reason): reason
            }
        }
    }

    /// The SHA-256 of Apple's root certificates: https://www.apple.com/certificateauthority/
    static let roots: Set = [
        "b0b1730ecbc7ff4505142c49f1295e6eda6bcaed7e2c68c5be91b5a11001f024",
        "c2b9b042dd57830e7d117dac55ac8ae19407d38e41d88f3215bc3a890444a050",
        "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179",
    ]

    let file: URL
    /// Tests bring a certificate of their own, because nobody else can sign like Apple.
    var testRoot: SecCertificate?
    /// What the hidden folder is called that it is unpacked in.
    var workshopName = ".\(UUID().uuidString)"

    /// The older kind is a XIP archive, the newer one an encrypted Apple Archive. Xcode's isn't really encrypted.
    static func isArchive(_ name: String) -> Bool {
        ["xip", "aea"].contains((name as NSString).pathExtension.lowercased())
    }

    /// Checks the signature, and puts everything that is inside into the folder of the archive.
    ///
    /// - Returns: What it is called there.
    func unpack() async throws -> [String] {
        let folder = file.deletingLastPathComponent()
        await Workshop.clear(leftBehindAs: workshopName, in: folder)
        // Nothing appears in the folder before it is complete.
        let workshop = try Workshop(named: workshopName, in: folder)
        do {
            try await expand(into: workshop.folder)
            let names = try takeOut(of: workshop.folder, to: folder)
            await workshop.clear()
            return names
        } catch {
            await workshop.clear()
            throw error
        }
    }

    private func expand(into workshop: URL) async throws {
        let path = file.path(percentEncoded: false)
        if file.pathExtension.lowercased() == "aea" {
            let key = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try Data(signersKey().utf8).write(to: key)
            defer { try? FileManager.default.removeItem(at: key) }
            // The first one only lets through what the signature covers. The second one puts it on the disk.
            let (statuses, messages) = try await run([
                ["/usr/bin/aea", "decrypt", "-i", path, "-sign-pub", key.path(percentEncoded: false)],
                ["/usr/bin/aa", "extract", "-d", workshop.path(percentEncoded: false)],
            ], in: workshop)
            if statuses[0] != 0 { throw Problem.notFromApple }
            if statuses[1] != 0 { throw Problem.failed(messages) }
        } else {
            let check = try await run([["/usr/sbin/pkgutil", "--check-signature", path]], in: workshop)
            if check.statuses != [0] { throw Problem.notFromApple }
            // This accepts archives from Apple alone.
            let (statuses, messages) = try await run([["/usr/bin/xip", "--expand", path]], in: workshop)
            if statuses != [0] { throw Problem.failed(messages.replacing("xip: error: ", with: "")) }
        }
    }

    private func takeOut(of workshop: URL, to folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(at: workshop, includingPropertiesForKeys: nil).map { item in
            let name = unusedFileName(item.lastPathComponent, in: folder)
            try FileManager.default.moveItem(at: item, to: folder.appending(path: name))
            return name
        }
    }

    /// The public key of whoever signed the archive, if that was Apple.
    private func signersKey() throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        // "AEA1", three bytes for the kind, one that doesn't matter here, and the size of what follows. Kind 0 is
        // signed, but not encrypted.
        guard let head = try handle.read(upToCount: 12), head.count == 12, head.prefix(4) == Data("AEA1".utf8),
              head[4..<7].allSatisfy({ $0 == 0 })
        else { throw Problem.notFromApple }
        let size = head[8..<12].reversed().reduce(0) { $0 << 8 | Int($1) }
        guard size < 1 << 20, let extra = try handle.read(upToCount: size), extra.count == size
        else { throw Problem.notFromApple }

        // The signer's certificate comes first, followed by those that vouch for it.
        let certificates = String(decoding: extra, as: UTF8.self)
            .matches(of: /-----BEGIN CERTIFICATE-----([A-Za-z0-9+\/=\s]+)-----END CERTIFICATE-----/)
            .compactMap { Data(base64Encoded: String($0.1), options: .ignoreUnknownCharacters) }
            .compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
        var trust: SecTrust?
        guard let signer = certificates.first,
              SecTrustCreateWithCertificates(certificates as CFArray, SecPolicyCreateBasicX509(), &trust) == errSecSuccess,
              let trust
        else { throw Problem.notFromApple }
        SecTrustSetNetworkFetchAllowed(trust, false)
        // An archive stays good after the certificate has run out.
        if let start = SecCertificateCopyNotValidBeforeDate(signer) {
            SecTrustSetVerifyDate(trust, (start as Date).addingTimeInterval(3600) as CFDate)
        }
        if let testRoot { SecTrustSetAnchorCertificates(trust, [testRoot] as CFArray) }
        guard SecTrustEvaluateWithError(trust, nil),
              let root = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.last,
              testRoot != nil || Self.roots.contains(SHA256.hash(data: SecCertificateCopyData(root) as Data).hex),
              // Apple vouches for other developers as well, but their certificates say who they are.
              organization(of: signer) == "Apple Inc.",
              let key = SecTrustCopyKey(trust), let bytes = SecKeyCopyExternalRepresentation(key, nil) as Data?
        else { throw Problem.notFromApple }
        return try P256.Signing.PublicKey(x963Representation: bytes).pemRepresentation
    }

    private func organization(of certificate: SecCertificate) -> String? {
        let values = SecCertificateCopyValues(certificate, [kSecOIDX509V1SubjectName] as CFArray, nil) as? [CFString: Any]
        let subject = (values?[kSecOIDX509V1SubjectName] as? [CFString: Any])?[kSecPropertyKeyValue] as? [[CFString: Any]]
        return subject?.first { $0[kSecPropertyKeyLabel] as? String == kSecOIDOrganizationName as String }?[kSecPropertyKeyValue]
            as? String
    }
}

extension SHA256.Digest {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}

/// Runs programs side by side, each reading what the one before it writes. All of them stop when the task is cancelled.
///
/// - Returns: How each of them ended, where 0 is good, and what they had to say.
func run(_ commands: [[String]], in folder: URL) async throws -> (statuses: [Int32], messages: String) {
    let log = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    FileManager.default.createFile(atPath: log.path(percentEncoded: false), contents: nil)
    defer { try? FileManager.default.removeItem(at: log) }
    let messages = try FileHandle(forWritingTo: log)
    defer { try? messages.close() }

    var programs: [Program] = []
    var input = FileHandle.nullDevice
    for (index, command) in commands.enumerated() {
        let process = Process()
        process.executableURL = URL(filePath: command[0])
        process.arguments = Array(command.dropFirst())
        process.currentDirectoryURL = folder
        process.environment = [:]
        process.standardInput = input
        process.standardError = messages
        let isLast = index == commands.count - 1
        let pipe = isLast ? nil : Pipe()
        process.standardOutput = pipe ?? FileHandle.nullDevice
        if let pipe { input = pipe.fileHandleForReading }
        programs.append(Program(process))
    }
    let started = programs
    return try await withTaskCancellationHandler {
        for program in started { try program.start() }
        // Until now, there was nothing to stop.
        if Task.isCancelled { for program in started { program.stop() } }
        var statuses: [Int32] = []
        for program in started { statuses.append(await program.status()) }
        try Task.checkCancellation()
        let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
        return (statuses, text.trimmingCharacters(in: .whitespacesAndNewlines))
    } onCancel: {
        for program in started { program.stop() }
    }
}

/// A program that can be stopped from anywhere.
private final class Program: @unchecked Sendable {
    private let process: Process
    private let ends: AsyncStream<Int32>

    init(_ process: Process) {
        self.process = process
        let (ends, end) = AsyncStream.makeStream(of: Int32.self)
        self.ends = ends
        process.terminationHandler = {
            end.yield($0.terminationStatus)
            end.finish()
        }
    }

    func start() throws { try process.run() }
    func stop() { if process.isRunning { process.terminate() } }
    /// Also waits after a cancellation, because until the end, it can still write something.
    func status() async -> Int32 {
        await Task {
            for await status in ends { return status }
            return -1
        }.value
    }
}
