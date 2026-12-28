import Foundation
import Testing
@testable import Engine

@Suite struct EngineTests {
    @Test func startsAndStops() async throws {
        let engine = DownloadEngine(program: aria2)
        #expect(try await engine.start() == "1.37.0")
        let id = try #require(await engine.processID)
        await engine.stop()
        try await wait(for: "aria2 to end") { kill(id, 0) == -1 }
    }

    @Test func hidesItsSecretFromOtherPrograms() async throws {
        let engine = DownloadEngine(program: aria2)
        _ = try await engine.start()
        let id = try #require(await engine.processID)
        let ps = Process()
        ps.executableURL = URL(filePath: "/bin/ps")
        ps.arguments = ["-ww", "-E", "-o", "command=", "-p", "\(id)"]
        let pipe = Pipe()
        ps.standardOutput = pipe
        try ps.run()
        let shown = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(shown.trimmingCharacters(in: .whitespacesAndNewlines)
            == "\(aria2.path(percentEncoded: false)) --conf-path=/dev/stdin")
        await engine.stop()
    }

    @Test func recoversFromACrash() async throws {
        let engine = DownloadEngine(program: aria2)
        _ = try await engine.start()
        kill(try #require(await engine.processID), SIGKILL)
        await #expect(throws: EngineError.stopped) {
            while true { _ = try await engine.status(of: "0000000000000000") }
        }
        #expect(try await engine.start() == "1.37.0")
        await engine.stop()
    }

    /// Stands in for aria2 failing right after it says it is ready.
    @Test func canStartAgainAfterAFailedStart() async throws {
        try await withTemporaryFolder { folder in
            let program = folder.appending(path: "aria2c")
            try Data("#!/bin/sh\necho 'IPv4 RPC: listening on TCP port 1'\nsleep 60\n".utf8).write(to: program)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path(percentEncoded: false))
            let engine = DownloadEngine(program: program)
            await #expect(throws: EngineError.stopped) { _ = try await engine.start() }

            try FileManager.default.removeItem(at: program)
            try FileManager.default.createSymbolicLink(at: program, withDestinationURL: aria2)
            let version = try await engine.start()
            #expect(version == "1.37.0")
            await engine.stop()
        }
    }

    /// Stands in for a rare problem in macOS, where aria2 can't find its settings, and for a port that is just taken.
    @Test(arguments: [
        "Configuration file /dev/stdin is not found.", "12/28 15:59:12 [ERROR] IPv4 RPC: failed to bind TCP port 53207",
    ])
    func triesAgainAfterAPassingProblem(message: String) async throws {
        try await withTemporaryFolder { folder in
            let program = folder.appending(path: "aria2c")
            try Data("""
                #!/bin/sh
                if mkdir "$0.tried" 2>/dev/null; then echo "\(message)"; exit 1; fi
                exec "\(aria2.path(percentEncoded: false))" "$@"

                """.utf8).write(to: program)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path(percentEncoded: false))
            let engine = DownloadEngine(program: program)
            let version = try await engine.start()
            #expect(version == "1.37.0")
            await engine.stop()
        }
    }

    @Test(arguments: ["/usr/bin/false", "/nowhere/aria2c"])
    func saysWhenItCannotStart(program: String) async throws {
        let engine = DownloadEngine(program: URL(filePath: program))
        let error = await #expect(throws: EngineError.self) { _ = try await engine.start() }
        guard case .didNotStart = error else {
            Issue.record("Unexpected error: \(String(describing: error))")
            return
        }
    }
}
