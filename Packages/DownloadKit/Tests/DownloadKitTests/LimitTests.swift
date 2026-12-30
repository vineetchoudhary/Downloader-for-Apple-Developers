import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Sites

@MainActor @Suite struct ConnectionLimitTests {
    /// Some servers say why they turn away a connection. Others just hang up.
    @Test(arguments: ["429 Too Many Requests", "503 Service Unavailable", "403 Forbidden", nil])
    func getsByWithFewerConnections(refusal: String?) async throws {
        try await withSetup(fileSize: 24 << 20) { it in
            it.server.change {
                $0.connectionLimit = 3
                $0.refusal = refusal
                $0.bytesPerSecond = 4 << 20
            }
            it.list.add(it.link("public"), to: it.folder)
            try await it.expectFile()
            #expect(it.server.bytesSent < it.server.file.count * 5 / 4, "It should not start over")
        }
    }

    @Test func neverUsesMoreThanASiteAllows() async throws {
        try await withSetup(fileSize: 12 << 20) { it in
            it.server.change {
                $0.connectionLimit = 3
                $0.bytesPerSecond = 4 << 20
            }
            it.list.publishedLimit = { $0 == "127.0.0.1" ? 3 : nil }
            it.list.settings.engineOptions = "split=8"
            for name in ["a", "b", "c"] { it.list.add(it.link("pub/\(name).zip"), to: it.folder) }
            try await wait(for: "all to finish") { it.list.downloads.allSatisfy(\.isFinished) }
            #expect(it.server.mostConnections == 3)
            #expect(it.server.refusals == 0, "The limit is for all files together")
        }
    }

    @Test func saysWhenASiteIsTooBusy() async throws {
        try await withSetup { it in
            it.server.change {
                $0.connectionLimit = 0
                $0.refusal = "429 Too Many Requests"
            }
            it.list.add(it.link("public"), to: it.folder)
            let reason = try await it.waitForFailure()
            #expect(reason.contains("too much to do"))
        }
    }

    @Test func knowsWikimediasLimit() {
        #expect(publishedConnectionLimit(of: "dumps.wikimedia.org") == 3)
        #expect(publishedConnectionLimit(of: "example.com") == nil)
    }
}

@MainActor @Suite struct NeighborChecksumTests {
    private func checksum(_ it: Setup) -> String { SHA256.hash(data: it.server.file).hex }

    @Test(arguments: ["disk.iso.sha256", "SHA256SUMS"])
    func usesTheListNextToAFile(name: String) async throws {
        try await withSetup(checksums: nil) { it in
            let text = "\(String(repeating: "1", count: 64))  other.iso\n\(checksum(it)) *disk.iso\n"
            it.server.change { $0.pages["/pub/\(name)"] = .init(text) }
            it.list.add(it.link("pub/disk.iso"), to: it.folder)
            try await it.expectFile(isVerified: true)
        }
    }

    @Test func keepsAFileThatDoesNotMatchAnOldList() async throws {
        try await withSetup(checksums: nil) { it in
            it.server.change { $0.pages["/pub/disk.iso.sha256"] = .init(String(repeating: "0", count: 64)) }
            it.list.add(it.link("pub/disk.iso"), to: it.folder)
            #expect(try await it.waitForFailure().contains("doesn't match the checksum next to it"))
            #expect(it.files == ["My Big File.zip.part"])
            #expect(try it.download.canKeepAnyway)

            it.list.keepAnyway(try it.download.id)
            try await it.expectFile()
            #expect(try it.download.remark == "Doesn't match its checksum")
        }
    }

    @Test func triesAgainFromTheStartIfTheFileDoesNotMatch() async throws {
        try await withSetup(checksums: nil) { it in
            it.server.change { $0.pages["/pub/disk.iso.sha256"] = .init(String(repeating: "0", count: 64)) }
            it.list.add(it.link("pub/disk.iso"), to: it.folder)
            _ = try await it.waitForFailure()
            let text = checksum(it)
            it.server.change { $0.pages["/pub/disk.iso.sha256"] = .init(text) }
            it.list.resume(try it.download.id)
            try await it.expectFile(isVerified: true)
        }
    }

    @Test func looksOnlyWhereItMakesSense() {
        func places(_ links: String...) -> [String] {
            checksumPlaces(for: links.map { URL(string: $0)! }).map(\.address.absoluteString)
        }
        #expect(places("https://a.com/x/b.iso") == ["https://a.com/x/b.iso.sha256", "https://a.com/x/SHA256SUMS"])
        #expect(places("https://a.com/x/b.iso", "https://a.com/x/b.iso").count == 2)
        #expect(places("https://a.com/x/b.iso", "https://mirror.org/b.iso").count == 4)
        #expect(places("https://a.com/b.iso?signature=1", "https://a.com/latest", "https://a.com/").isEmpty)
    }

    @Test(arguments: [
        ("#", "disk.iso", true), ("#  disk.iso", "disk.iso", true), ("# *disk.iso", "disk.iso", true),
        ("#  ./images/disk.iso", "disk.iso", true), ("SHA256 (disk.iso) = #", "disk.iso", true),
        ("#  my disk.iso", "my disk.iso", true), ("#  other-disk.iso", "disk.iso", false),
        ("#  disk.iso.xz", "disk.iso", false), ("SHA256 (disk.iso.xz) = #", "disk.iso", false),
        ("#0  disk.iso", "disk.iso", false), ("<html>Not found</html>", "disk.iso", false), ("", "disk.iso", false),
    ])
    func readsAllUsualForms(text: String, name: String, isFound: Bool) {
        let hash = String(repeating: "Ab", count: 32)
        #expect(sha256(of: name, in: text.replacing("#", with: hash)) == (isFound ? hash.lowercased() : nil))
    }
}

@MainActor @Suite struct QuietHoursTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        calendar.locale = Locale(identifier: "en_DE")
        return calendar
    }()

    /// December 2026: the 26th is a Saturday, the 28th a Monday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Self.calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    @Test func areOnDuringTheDay() {
        let hours = QuietHours(from: 8 * 60, to: 18 * 60, effect: .pause)
        #expect([7, 8, 12, 17, 18, 23].map { hours.contains(date(28, $0), in: Self.calendar) } == [false, true, true, true, false, false])
        #expect(hours.nextChange(after: date(28, 7), in: Self.calendar) == date(28, 8))
        #expect(hours.nextChange(after: date(28, 12, 30), in: Self.calendar) == date(28, 18))
        #expect(hours.nextChange(after: date(28, 18), in: Self.calendar) == date(29, 8))
    }

    @Test func goOnPastMidnight() {
        let hours = QuietHours(from: 22 * 60, to: 6 * 60 + 30, effect: .pause)
        #expect([21, 22, 0, 6, 7].map { hours.contains(date(28, $0), in: Self.calendar) } == [false, true, true, true, false])
        #expect(hours.nextChange(after: date(28, 23), in: Self.calendar) == date(29, 6, 30))
    }

    @Test func leaveOutTheWeekend() {
        let day = QuietHours(from: 8 * 60, to: 18 * 60, onlyOnWeekdays: true, effect: .pause)
        #expect(!day.contains(date(26, 12), in: Self.calendar))
        #expect(day.nextChange(after: date(26, 12), in: Self.calendar) == date(28, 8))
        // Friday night lasts until Saturday morning, and Sunday night doesn't count.
        let night = QuietHours(from: 22 * 60, to: 6 * 60, onlyOnWeekdays: true, effect: .pause)
        #expect(night.contains(date(26, 5), in: Self.calendar))
        #expect(!night.contains(date(27, 23), in: Self.calendar))
        #expect(!night.contains(date(28, 5), in: Self.calendar))
    }

    @Test func neverBeginIfTheyHaveNoLength() {
        let hours = QuietHours(from: 480, to: 480, effect: .pause)
        #expect(!hours.contains(date(28, 8), in: Self.calendar))
        #expect(hours.nextChange(after: date(28, 7), in: Self.calendar) == nil)
    }

    @MainActor private final class Clock { var time = Calendar.current.startOfDay(for: Date()).addingTimeInterval(12 * 3600) }

    @Test func holdDownloadsBackUntilTheyEnd() async throws {
        let clock = Clock()
        try await withSetup(fileSize: 24 << 20, now: { clock.time }) { it in
            it.server.change { $0.bytesPerSecond = 256 << 10 }
            it.list.settings.quietHours = QuietHours(from: 14 * 60, to: 18 * 60, effect: .pause)
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            #expect(it.list.quietUntil == nil)

            clock.time += 3 * 3600
            try await wait(for: "it to stop") { try it.download.state == .scheduled }
            #expect(it.list.quietUntil == Calendar.current.startOfDay(for: clock.time).addingTimeInterval(18 * 3600))
            it.list.add(it.link("signed"), to: it.folder)
            try await wait(for: "the second to wait") { it.list.downloads[0].state == .scheduled }
            try await Task.sleep(for: .milliseconds(500))
            #expect(it.list.downloads.map(\.state) == [.scheduled, .scheduled])

            // Someone is in a hurry with this one.
            it.server.change { $0.bytesPerSecond = realisticSpeed }
            it.list.startNow(it.list.downloads[0].id)
            try await wait(for: "it to finish") { it.list.downloads[0].isFinished }
            #expect(it.list.downloads[1].state == .scheduled)
            #expect(it.list.downloads[1].bytesDone > 0)

            clock.time += 4 * 3600
            try await wait(for: "the other to finish") { it.list.downloads[1].isFinished }
            #expect(it.server.bytesSent < it.server.file.count * 5 / 2, "Nothing should start over")
        }
    }

    /// The row says that it waits before aria2 has let go of the file.
    @Test func letSomeoneStartADownloadThatHasOnlyJustStopped() async throws {
        let clock = Clock()
        try await withSetup(fileSize: 24 << 20, now: { clock.time }) { it in
            it.server.change { $0.bytesPerSecond = 256 << 10 }
            it.list.settings.quietHours = QuietHours(from: 14 * 60, to: 18 * 60, effect: .pause)
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress()
            clock.time += 3 * 3600
            try await wait(for: "it to stop") { try it.download.state == .scheduled }
            #expect(try it.download.bytesPerSecond == 0)
            it.server.change { $0.bytesPerSecond = realisticSpeed }
            it.list.startNow(try it.download.id)
            try await it.expectFile()
            #expect(it.server.bytesSent < it.server.file.count * 3 / 2, "It should not start over")
        }
    }

    @Test func askRightAwayWhatSomeoneHasToDecide() async throws {
        let clock = Clock()
        try await withSetup(now: { clock.time }) { it in
            it.list.settings.quietHours = QuietHours(from: 8 * 60, to: 18 * 60, effect: .pause)
            for path in ["public", "get", "page"] { it.list.add(it.link(path), to: it.folder) }
            try await wait(for: "all to be settled") { !it.list.downloads.contains { $0.state == .connecting } }
            #expect(it.list.downloads.map(\.state) == [.needsChoice, .needsSignIn, .scheduled])
            #expect(it.list.downloads[2].name == TestServer.fileName)
            #expect(it.server.bytesSent == 0)
        }
    }

    /// The window shows it next to the status, but only during these hours.
    @Test func sayWhatTheyDoRightNow() async throws {
        let clock = Clock()
        try await withSetup(now: { clock.time }) { it in
            #expect(it.list.quietEffect == nil)
            it.list.settings.quietHours = QuietHours(from: 14 * 60, to: 18 * 60, effect: .slowDown(bytesPerSecond: 2_000_000))
            #expect(it.list.quietEffect == nil, "It isn't time yet")
            clock.time += 3 * 3600
            try await wait(for: "the hours to begin") { it.list.quietEffect == .slowDown(bytesPerSecond: 2_000_000) }
            it.list.settings.quietHours?.effect = .pause
            #expect(it.list.quietEffect == .pause)
            clock.time += 4 * 3600
            try await wait(for: "the hours to end") { it.list.quietEffect == nil }
            it.list.settings.quietHours = nil
            #expect(it.list.quietEffect == nil)
        }
    }

    @Test func slowDownloadsDown() async throws {
        let clock = Clock()
        try await withSetup(now: { clock.time }) { it in
            it.list.settings.quietHours = QuietHours(from: 8 * 60, to: 18 * 60, effect: .slowDown(bytesPerSecond: 2 << 20))
            try await Task.sleep(for: .milliseconds(200))
            it.list.add(it.link("public"), to: it.folder)
            let time = try await ContinuousClock().measure { try await it.expectFile() }
            #expect(time > .seconds(2.5), "8 MB at 2 MB/s should take about 4 seconds")
        }
    }

    @Test func aPausedDownloadStaysPaused() async throws {
        let clock = Clock()
        try await withSetup(now: { clock.time }) { it in
            it.list.settings.quietHours = QuietHours(from: 8 * 60, to: 18 * 60, effect: .pause)
            it.list.add(it.link("public"), to: it.folder)
            try await wait(for: "it to wait") { try it.download.state == .scheduled }
            it.list.pause(try it.download.id)
            it.list.settings.quietHours = nil
            try await Task.sleep(for: .milliseconds(500))
            #expect(try it.download.state == .paused)
            it.list.resume(try it.download.id)
            try await it.expectFile()
        }
    }
}
