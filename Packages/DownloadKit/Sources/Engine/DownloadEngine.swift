import Foundation

/// Downloads files with the aria2 program that ships inside the app.
///
/// Everything that knows about aria2 stays in this module, so another engine could
/// take its place without changes elsewhere.
public actor DownloadEngine {
    private let program: URL
    private var process: Process?
    private var connection: Connection?
    private var output: Task<Void, Never>?
    private var listening: CheckedContinuation<Void, any Error>?
    /// What aria2 said first. If it doesn't start, this says why.
    private var firstLines: [String] = []

    public init(program: URL) {
        self.program = program
    }

    var processID: Int32? { process?.processIdentifier }

    /// Starts aria2 and returns its version once it answers.
    public func start() async throws -> String {
        // When several programs look for /dev/stdin at the same moment, macOS now and then tells
        // one of them that it isn't there. It happened to 1 in 4000, and never to a program on its own.
        // Another program can also take the port just before aria2 does.
        let passing = ["/dev/stdin is not found", "failed to bind TCP port"]
        for _ in 0..<3 {
            do {
                return try await launch()
            } catch EngineError.didNotStart(let reason) where passing.contains(where: reason.contains) {}
        }
        return try await launch()
    }

    private func launch() async throws -> String {
        if let connection {
            // Another download may have started it just now.
            guard await connection.isClosed else { return try await version(from: connection) }
            // After a crash, the last one may not be cleared away yet.
            await stop()
        }
        guard process == nil else { throw EngineError.alreadyRunning }
        let port = try unusedPort()
        let secret = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()

        let process = Process()
        process.executableURL = program
        // Any program can read another one's arguments, so the secret goes in through
        // a file that no longer has a name by the time it is written.
        process.arguments = ["--conf-path=/dev/stdin"]
        let settingsFile = try unlinkedFile(containing: settings(port: port, secret: secret))
        defer { try? settingsFile.close() }
        process.standardInput = settingsFile
        process.environment = [:]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            throw EngineError.didNotStart(error.localizedDescription)
        }
        self.process = process
        firstLines = []
        let printed = chunks(from: pipe.fileHandleForReading)
        output = Task { await follow(printed) }

        let deadline = Task {
            try await Task.sleep(for: .seconds(10))
            self.process?.terminate()
        }
        defer { deadline.cancel() }
        do {
            try await withCheckedThrowingContinuation { listening = $0 }
            let connection = Connection(port: port, secret: secret)
            self.connection = connection
            await connection.open()
            return try await version(from: connection)
        } catch {
            await stop()
            throw error
        }
    }

    private func version(from connection: Connection) async throws -> String {
        struct Version: Decodable { let version: String }
        let answer: Version = try await connection.call("getVersion")
        return answer.version
    }

    /// Stops aria2. It saves the progress of unfinished downloads first.
    public func stop() async {
        guard let process else { return }
        process.interrupt()
        // Without a question, it can take a second until it notices.
        if let connection { Task { try? await version(from: connection) } }
        await output?.wait(atMost: .seconds(3))
        if self.process == nil { return }
        process.terminate()
        await output?.wait(atMost: .seconds(2))
        if self.process == nil { return }
        // While a disk doesn't answer, not even this helps. Someone may be waiting to quit.
        kill(process.processIdentifier, SIGKILL)
        await output?.wait(atMost: .seconds(1))
    }

    /// Limits the speed of all downloads together, at once.
    ///
    /// - Parameter bytesPerSecond: Nil for no limit.
    public func setSpeedLimit(_ bytesPerSecond: Int64?) async throws {
        let _: String = try await call("changeGlobalOption", .options([
            "max-overall-download-limit": .text("\(bytesPerSecond ?? 0)")
        ]))
    }

    /// Reads options in aria2's own words, one per line, and asks aria2 whether it accepts them.
    public func options(from text: String) async throws -> EngineOptions {
        let options = try EngineOptions(parsing: text)
        if options.values.isEmpty { return options }
        // aria2 only looks at options together with a download, so it gets one that never starts.
        let trial: Transfer.ID
        do {
            trial = try await call("addUri", .list(["http://127.0.0.1/"]), .options(
                options.values.mapValues { .text($0) }.merging(["pause": .text("true")]) { $1 }
            ))
        } catch EngineError.refused(let message) {
            // The message ends with the name, as in '--split'.
            let name = message.split(separator: "'").last { $0.hasPrefix("--") }?.dropFirst(2)
            throw EngineOptionProblem.refused(name.map(String.init) ?? message)
        }
        let accepted: [String: String] = try await call("getOption", .text(trial))
        try await remove(trial)
        // It says nothing about options it doesn't know.
        if let name = options.values.keys.sorted().first(where: { accepted[$0] == nil }) {
            throw EngineOptionProblem.unknown(name)
        }
        return options
    }

    /// Starts a download, or continues it if the folder holds an unfinished one with this name.
    ///
    /// - Parameters:
    ///   - sha256: If given, the download only finishes when the file matches it.
    ///   - connections: How many to use for this file, from 1 to 16.
    ///   - options: These win over the number of connections.
    ///   - connectionLimit: How many the site allows. This wins over both.
    public func add(
        _ link: URL, named name: String, in folder: URL, headers: [String: String] = [:], sha256: String? = nil,
        connections: Int = 16, options: EngineOptions = EngineOptions(), connectionLimit: Int? = nil
    ) async throws -> Transfer.ID {
        var all: [String: Parameter] = [
            "split": .text("\(connections)"),
            "max-connection-per-server": .text("\(connections)"),
        ]
        for (name, value) in options.values { all[name] = .text(value) }
        if let connectionLimit {
            for name in ["split", "max-connection-per-server"] {
                let wanted = options.values[name].flatMap { Int($0) } ?? connections
                all[name] = .text("\(min(wanted, connectionLimit))")
            }
        }
        all["dir"] = .text(folder.path(percentEncoded: false))
        all["out"] = .text(name)
        all["header"] = .list(headers.map { "\($0): \($1)" })
        if let sha256 { all["checksum"] = .text("sha-256=" + sha256) }
        return try await call("addUri", .list([link.absoluteString]), .options(all))
    }

    public func status(of id: Transfer.ID) async throws -> Transfer {
        do {
            return try await call("tellStatus", .text(id), .list(Transfer.keys))
        } catch EngineError.refused {
            // After a crash, the new aria2 doesn't know the downloads of the old one.
            throw EngineError.stopped
        }
    }

    /// Stops a download and waits until aria2 has let go of its files. An unfinished one can be continued later.
    public func remove(_ id: Transfer.ID) async throws {
        let _: String = try await call("forceRemove", .text(id))
        // One that never started is forgotten right away.
        while let transfer = try? await status(of: id), transfer.state.isRunning {
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    private func call<Reply: Decodable & Sendable>(
        _ method: String, _ parameters: Parameter...
    ) async throws -> Reply {
        guard let connection else { throw EngineError.stopped }
        return try await connection.call(method, parameters)
    }

    /// Reads what aria2 prints, until it ends.
    private func follow(_ chunks: AsyncStream<Data>) async {
        var text = Data()
        for await chunk in chunks {
            text.append(chunk)
            while let newline = text.firstIndex(of: UInt8(ascii: "\n")) {
                let line = String(decoding: text[..<newline], as: UTF8.self)
                text = Data(text[text.index(after: newline)...])
                if firstLines.count < 5, !line.isEmpty { firstLines.append(line) }
                if line.contains("IPv4 RPC: listening") {
                    listening?.resume()
                    listening = nil
                } else if line.contains("IPv4 RPC: failed to bind") {
                    // aria2 would carry on with IPv6 only, while something else answers on our port.
                    process?.terminate()
                }
            }
        }
        await connection?.close()
        connection = nil
        process = nil
        listening?.resume(throwing: EngineError.didNotStart(firstLines.joined(separator: "\n")))
        listening = nil
    }

    /// Reserving the space for a file first, or turning off the 16 MB cache, makes aria2 several times slower
    /// than a fast connection. Neither is needed: aria2 writes everything to disk before it saves its progress.
    /// With "trunc", a file has its full size from the start, but takes up only as much room as what is in it. Without
    /// that, macOS fills the gaps between the connections with zeros.
    ///
    /// With a retry-wait, a connection that a busy server turns away tries again. Leave always-resume on:
    /// without it, aria2 1.37 starts files over by itself when a server can't continue them, and then crashes.
    ///
    /// Whose turn it is gets decided outside, so aria2 never has to make a download wait.
    private func settings(port: UInt16, secret: String) -> String {
        """
        enable-rpc=true
        rpc-listen-port=\(port)
        rpc-secret=\(secret)
        stop-with-process=\(ProcessInfo.processInfo.processIdentifier)
        max-concurrent-downloads=100
        min-split-size=1M
        file-allocation=trunc
        auto-save-interval=10
        retry-wait=2
        auto-file-renaming=false
        no-netrc=true
        show-console-readout=false
        summary-interval=0
        enable-color=false

        """
    }
}

extension Task<Void, Never> {
    /// Waits for the end of it, but not longer than this. A task group can't do that, because it always waits for all of
    /// its tasks.
    package func wait(atMost limit: Duration) async {
        let (ends, end) = AsyncStream.makeStream(of: Void.self)
        Task {
            await value
            end.finish()
        }
        let deadline = Task {
            try? await Task<Never, Never>.sleep(for: limit)
            end.finish()
        }
        for await _ in ends {}
        deadline.cancel()
    }
}

public enum EngineError: LocalizedError, Equatable {
    case alreadyRunning
    case didNotStart(String)
    case stopped
    case refused(String)

    public var errorDescription: String? {
        switch self {
        case .alreadyRunning: "The download engine is already running."
        case .didNotStart(let reason): "The download engine didn't start. \(reason)"
        case .stopped: "The download engine stopped."
        case .refused(let message): message
        }
    }
}

/// What a program writes into a pipe, until it ends. Reading waits, so it gets a thread of its own.
private func chunks(from pipe: FileHandle) -> AsyncStream<Data> {
    let (chunks, feed) = AsyncStream.makeStream(of: Data.self)
    Thread.detachNewThread {
        while case let data = pipe.availableData, !data.isEmpty { feed.yield(data) }
        try? pipe.close()
        feed.finish()
    }
    return chunks
}

/// A port on this Mac that nothing is using.
private func unusedPort() throws -> UInt16 {
    let descriptor = socket(AF_INET, SOCK_STREAM, 0)
    defer { close(descriptor) }
    var address = sockaddr_in()
    address.sin_family = sa_family_t(AF_INET)
    address.sin_addr.s_addr = INADDR_LOOPBACK.bigEndian
    var length = socklen_t(MemoryLayout<sockaddr_in>.size)
    let found = withUnsafeMutablePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            bind(descriptor, $0, length) == 0 && getsockname(descriptor, $0, &length) == 0
        }
    }
    guard found else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EADDRNOTAVAIL) }
    return UInt16(bigEndian: address.sin_port)
}

/// A file that only whoever holds the handle can read, because it has no name on disk.
private func unlinkedFile(containing text: String) throws -> FileHandle {
    let path = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        .path(percentEncoded: false)
    let descriptor = open(path, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
    guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    unlink(path)
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    try handle.write(contentsOf: Data(text.utf8))
    try handle.seek(toOffset: 0)
    return handle
}
