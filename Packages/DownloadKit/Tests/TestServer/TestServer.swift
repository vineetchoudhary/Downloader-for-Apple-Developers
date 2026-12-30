import Foundation
import Network
import Synchronization

/// A small website for tests. Its pages sign in and click the download link by themselves.
///
/// - `/get`: leads to a file that only signed-in visitors get. Others are sent to `/login`.
/// - `/private`: the same, but signing in leads straight to the file, as it does at Apple.
/// - `/public`: the same file for everyone.
/// - `/signed`: leads to a new link to the file each time.
/// - `/resolve`: leads to the public file, and says which checksum it has.
/// - `/elsewhere`: leads to the public file on another host.
/// - `/page`: a web page.
/// - `/once`: a page with a link that works a single time.
/// - `/form`: a page that sends a form to get the file.
/// - `/blob`: a page that makes a file by itself.
/// - `/popup`: a page with a button that opens a window to sign in, and then leads to the file.
/// - `/pub/…` and `/…/resolve/…`: the public file, whatever its name.
/// - Anything in `Behavior.pages`.
public final class TestServer: Sendable {
    public struct Request: Sendable {
        public let method: String
        public let path: String
        /// Names are in lower case.
        public let headers: [String: String]
    }

    public struct Behavior: Sendable {
        /// Slows down every connection.
        public var bytesPerSecond: Int?
        /// A sign-in or a signed link is good for this many bytes of the file.
        public var allowance: Int?
        public var supportsRanges = true
        /// Offers to send a part of the file, but then sends all of it.
        public var forgetsRanges = false
        /// How long it thinks about every request.
        public var delay: Duration?
        public var sendsLength = true
        public var sendsLengthOfPages = true
        /// Hangs up on everyone.
        public var isDown = false
        /// Answers every request with this, such as "503 Service Unavailable".
        public var outage: String?
        /// Marks the file with this instead of the number of its version.
        public var mark: String?
        /// What the site says about the file, whether it is true or not.
        public var checksum = ""
        /// How many connections of aria2 it puts up with at the same time.
        public var connectionLimit: Int?
        /// What the others get. Without it, the server hangs up.
        public var refusal: String?
        /// Small files, by their path. One can lead on to another, as in long lists.
        public var pages: [String: Page] = [:]
    }

    public struct Page: Sendable {
        let type: String
        let body: Data
        let next: String?

        public init(_ text: String, type: String = "text/plain", next: String? = nil) {
            self.init(Data(text.utf8), type: type, next: next)
        }

        public init(_ body: Data, type: String = "application/octet-stream", next: String? = nil) {
            self.body = body
            self.type = type
            self.next = next
        }
    }

    private struct State {
        var file: Data
        var version = 1
        var behavior = Behavior()
        var requests: [Request] = []
        var bytesSent = 0
        var lastPass = 0
        var openConnections = 0
        var mostConnections = 0
        var refusals = 0
        var usedTickets: Set<String> = []
        /// How much of the file each sign-in or signed link has had.
        var spent: [String: Int] = [:]
    }

    public static let fileName = "My Big File.zip"
    public let address: URL
    private let listener: NWListener
    private let state: Mutex<State>

    public var file: Data { state.withLock { $0.file } }
    public var requests: [Request] { state.withLock { $0.requests } }
    /// How much of the file went to aria2. Browsers and look-ups hang up, but some of it is on its way by then.
    public var bytesSent: Int { state.withLock { $0.bytesSent } }
    /// How many connections aria2 had at the same time, at the most.
    public var mostConnections: Int { state.withLock { $0.mostConnections } }
    public var refusals: Int { state.withLock { $0.refusals } }

    /// - Parameter file: Something random of that size, if nothing else is given.
    public init(fileSize: Int = 8 << 20, file: Data? = nil) async throws {
        state = Mutex(State(file: file ?? randomData(fileSize)))
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        let (connections, feed) = AsyncStream.makeStream(of: NWConnection.self)
        listener.newConnectionHandler = { feed.yield($0) }
        let (ready, signal) = AsyncStream.makeStream(of: Void.self)
        listener.stateUpdateHandler = { if $0 == .ready { signal.finish() } }
        listener.start(queue: .global())
        for await _ in ready {}
        address = URL(string: "http://127.0.0.1:\(listener.port!.rawValue)")!
        Task { [weak self] in
            for await connection in connections {
                guard let self else { return connection.cancel() }
                Task { await self.serve(connection) }
            }
        }
    }

    deinit { listener.cancel() }

    public func change(_ change: @Sendable (inout Behavior) -> Void) {
        state.withLock { change(&$0.behavior) }
    }

    /// Puts another version of the file in its place.
    public func replaceFile() {
        state.withLock {
            $0.file = randomData($0.file.count)
            $0.version += 1
        }
    }

    private struct Response {
        var status = "200 OK"
        var headers: [(String, String)] = [("Content-Type", "text/html; charset=utf-8")]
        var body = Data()
        /// For the file only: whose sign-in or signed link this counts towards.
        var pass: String?
        var isFile = false

        static func page(_ html: String, status: String = "200 OK") -> Response {
            Response(status: status, body: Data(html.utf8))
        }
        static func redirect(_ path: String, headers: [(String, String)] = []) -> Response {
            Response(status: "302 Found", headers: [("Location", path)] + headers)
        }
    }

    private func respond(to request: Request) -> Response {
        let session = request.headers["cookie"]?.split(separator: "; ").first { $0.hasPrefix("session=") }.map(String.init)
        let isSignedIn = session.map(isGood) ?? false
        let path = String(request.path.split(separator: "?")[0])
        if let outage = state.withLock({ $0.behavior.outage }) { return .page("Come back later", status: outage) }
        if let page = state.withLock({ $0.behavior.pages[request.path] ?? $0.behavior.pages[path] }) {
            var response = Response(headers: [("Content-Type", page.type)], body: page.body)
            if let next = page.next { response.headers.append(("Link", "<\(address.absoluteString)\(next)>; rel=\"next\"")) }
            return response
        }
        switch (request.method, path) {
        case ("GET", "/login"):
            // The address can say what comes after it.
            return .page("<form method=post action='\(request.path)'></form><script>document.forms[0].submit()</script>")
        case ("POST", "/login"):
            let next = URLComponents(string: request.path)?.queryItems?.first { $0.name == "next" }?.value
            return .redirect(next ?? "/home", headers: [
                ("Set-Cookie", "session=\(newPass()); Path=/; HttpOnly"), ("Set-Cookie", "profile=private; Path=/"),
            ])
        case ("GET", "/home"):
            return isSignedIn
                ? .page("<a id=file href='/get?id=42'>Download</a><script>document.links[0].click()</script>")
                : .redirect("/login")
        case ("GET", "/get"):
            return .redirect(isSignedIn ? "/files/42" : "/login")
        case ("GET", "/private"):
            return .redirect(isSignedIn ? "/files/42" : "/login?next=/private")
        case (_, "/files/42"):
            return isSignedIn ? fileResponse(to: request, pass: session) : .redirect("/login")
        case (_, "/public"):
            return fileResponse(to: request)
        case (_, "/signed"):
            return .redirect("/signed/\(newPass())")
        case (_, _) where path.hasPrefix("/signed/"):
            return isGood(path) ? fileResponse(to: request, pass: path)
                : Response(status: "403 Forbidden", headers: [("Content-Type", "application/xml")], body: Data("<Expired/>".utf8))
        case (_, "/resolve"):
            return .redirect("/public", headers: [("X-Linked-Etag", state.withLock { $0.behavior.checksum })])
        case (_, "/moved"):
            return .redirect("/resolve")
        case (_, "/elsewhere"):
            return .redirect("http://localhost:\(address.port!)/public")
        case ("GET", "/page"):
            return .page("<h1>Downloads</h1><a href=/public>File</a>")
        case ("GET", "/once"):
            return .page("<a href=/ticket/\(newPass())>Download</a><script>document.links[0].click()</script>")
        case (_, _) where path.hasPrefix("/ticket/"):
            return state.withLock({ $0.usedTickets.insert(path).inserted }) ? fileResponse(to: request)
                : .page("Used", status: "410 Gone")
        case ("GET", "/form"):
            return .page("<form method=post action=/generate></form><script>document.forms[0].submit()</script>")
        case ("POST", "/generate"):
            return fileResponse(to: request)
        case ("GET", "/blob"):
            return .page("""
                <a download="made here.bin">Save</a><script>
                document.links; const link = document.querySelector("a")
                link.href = URL.createObjectURL(new Blob(["x".repeat(300000)], {type: "application/octet-stream"}))
                link.click()</script>
                """)
        case ("GET", "/popup"):
            return .page("""
                <button onclick="open('/popup/login', 'signin', 'width=400,height=500')">Sign in</button>
                <script>onmessage = event => { location = "/get?id=42" }</script>
                """)
        case ("GET", "/popup/login"):
            return .page("<h1>Account</h1><form method=post action=/popup/login></form>")
        case ("POST", "/popup/login"):
            var response = Response.page("<script>opener.postMessage('done', '*'); close()</script>")
            response.headers.append(("Set-Cookie", "session=\(newPass()); Path=/; HttpOnly"))
            return response
        case (_, _) where path.hasPrefix("/pub/") || path.contains("/resolve/"):
            return fileResponse(to: request)
        default:
            return .page("Not here", status: "404 Not Found")
        }
    }

    private func newPass() -> Int {
        state.withLock {
            $0.lastPass += 1
            return $0.lastPass
        }
    }

    private func isGood(_ pass: String) -> Bool {
        state.withLock { state in state.behavior.allowance.map { state.spent[pass, default: 0] < $0 } ?? true }
    }

    private func fileResponse(to request: Request, pass: String? = nil) -> Response {
        let (file, version, behavior) = state.withLock { ($0.file, $0.version, $0.behavior) }
        var response = Response(headers: [
            ("Content-Type", "application/octet-stream"), ("ETag", "\"\(behavior.mark ?? String(version))\""),
            ("Content-Disposition", "attachment; filename=\"\(Self.fileName)\""),
        ], pass: pass, isFile: true)
        var range = 0..<file.count
        if behavior.supportsRanges {
            response.headers.append(("Accept-Ranges", "bytes"))
            if !behavior.forgetsRanges, let bounds = request.headers["range"]?.dropFirst("bytes=".count).split(separator: "-"),
               let first = bounds.first.flatMap({ Int($0) }) {
                range = first..<(bounds.count > 1 ? Int(bounds[1])! + 1 : file.count)
                response.status = "206 Partial Content"
                response.headers.append(("Content-Range", "bytes \(first)-\(range.upperBound - 1)/\(file.count)"))
            }
        }
        if behavior.sendsLength { response.headers.append(("Content-Length", "\(range.count)")) }
        response.body = request.method == "HEAD" ? Data() : file[range]
        return response
    }

    private func serve(_ connection: NWConnection) async {
        connection.start(queue: .global())
        defer { connection.cancel() }
        guard let request = await read(from: connection), !state.withLock({ $0.behavior.isDown }) else { return }
        state.withLock { $0.requests.append(request) }
        let response = respond(to: request)
        // Only aria2 asks for this.
        let isDownload = response.isFile && request.headers["want-digest"] != nil
        if isDownload {
            let (isWelcome, refusal) = state.withLock { state in
                let isWelcome = state.behavior.connectionLimit.map { state.openConnections < $0 } ?? true
                if isWelcome {
                    state.openConnections += 1
                    state.mostConnections = max(state.mostConnections, state.openConnections)
                } else {
                    state.refusals += 1
                }
                return (isWelcome, state.behavior.refusal)
            }
            guard isWelcome else {
                if let refusal { _ = await send(Data("HTTP/1.1 \(refusal)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8), to: connection) }
                return
            }
        }
        let hasLeft = Mutex(!isDownload)
        @Sendable func leave() {
            let isFirst = hasLeft.withLock { hasLeft in
                defer { hasLeft = true }
                return !hasLeft
            }
            if isFirst { state.withLock { $0.openConnections -= 1 } }
        }
        defer { leave() }
        // aria2 also hangs up early, when another connection already has the rest. Sending would notice that too late.
        if isDownload {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1) { _, _, isAtEnd, error in
                if isAtEnd || error != nil { leave() }
            }
        }
        if let delay = state.withLock({ $0.behavior.delay }) { try? await Task.sleep(for: delay) }
        var head = "HTTP/1.1 \(response.status)\r\nConnection: close\r\n"
        if !response.isFile, state.withLock({ $0.behavior.sendsLengthOfPages }) { head += "Content-Length: \(response.body.count)\r\n" }
        for (name, value) in response.headers { head += "\(name): \(value)\r\n" }
        guard await send(Data((head + "\r\n").utf8), to: connection) else { return }

        var rest = response.body
        while !rest.isEmpty {
            let piece = rest.prefix(32 << 10)
            rest = rest.dropFirst(piece.count)
            let behavior = state.withLock { state in
                if isDownload { state.bytesSent += piece.count }
                if let pass = response.pass { state.spent[pass, default: 0] += piece.count }
                return state.behavior
            }
            if behavior.isDown { return }
            if let pass = response.pass, !isGood(pass) { return }
            // The other side may already be back while the last piece is on its way.
            if rest.isEmpty { leave() }
            guard await send(Data(piece), to: connection) else { return }
            if response.isFile, let speed = behavior.bytesPerSecond {
                try? await Task.sleep(for: .seconds(Double(piece.count) / Double(speed)))
            }
        }
        _ = await send(nil, to: connection)
    }

    private func read(from connection: NWConnection) async -> Request? {
        var data = Data()
        while true {
            if let end = data.firstRange(of: Data("\r\n\r\n".utf8)) {
                let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
                let start = lines[0].split(separator: " ")
                var headers: [String: String] = [:]
                for line in lines.dropFirst() {
                    let parts = line.split(separator: ":", maxSplits: 1)
                    headers[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces)
                }
                let length = Int(headers["content-length"] ?? "") ?? 0
                if data.count - end.upperBound >= length {
                    return Request(method: String(start[0]), path: String(start[1]), headers: headers)
                }
            }
            let more: Data? = await withCheckedContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 64 << 10) { data, _, _, _ in
                    continuation.resume(returning: data)
                }
            }
            guard let more, !more.isEmpty else { return nil }
            data.append(more)
        }
    }

    /// Sends data, or with nil ends the connection. Returns false if the other side has gone.
    private func send(_ data: Data?, to connection: NWConnection) async -> Bool {
        await withCheckedContinuation { continuation in
            connection.send(
                content: data, contentContext: data == nil ? .finalMessage : .defaultMessage,
                isComplete: data == nil, completion: .contentProcessed { continuation.resume(returning: $0 == nil) }
            )
        }
    }
}

private func randomData(_ size: Int) -> Data {
    var data = Data(count: size)
    data.withUnsafeMutableBytes { arc4random_buf($0.baseAddress!, $0.count) }
    return data
}
