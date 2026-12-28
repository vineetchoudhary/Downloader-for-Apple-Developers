import Foundation
import Testing

/// The aria2 that ships in the app. Build it with Tools/build-aria2.sh.
let aria2 = URL(filePath: #filePath).deletingLastPathComponent()
    .appending(path: "../../../../build/aria2/aria2c").standardizedFileURL

/// Runs a test in a new folder and deletes it afterwards.
func withTemporaryFolder<Result>(
    isolation: isolated (any Actor)? = #isolation, _ body: (URL) async throws -> Result
) async throws -> Result {
    let folder = FileManager.default.temporaryDirectory.appending(path: "DownloadKitTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    return try await body(folder)
}

func contents(of folder: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).sorted()
}

/// Waits until something is true, for at most 20 seconds.
func wait(
    for what: Comment, isolation: isolated (any Actor)? = #isolation, until isTrue: () throws -> Bool
) async throws {
    let deadline = ContinuousClock.now + .seconds(20)
    while try !isTrue() {
        try #require(ContinuousClock.now < deadline, "Gave up waiting for \(what)")
        try await Task.sleep(for: .milliseconds(50))
    }
}
