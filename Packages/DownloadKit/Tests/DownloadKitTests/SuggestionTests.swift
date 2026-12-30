import Foundation
import Testing
@testable import Downloads
@testable import Sites

/// When the app suggests a setting, and when it had better keep quiet.
@MainActor @Suite struct SuggestionTests {
    private let site = UUID()

    private func download(_ name: String, from site: UUID? = nil, in batch: Download.Batch? = nil, isSorted: Bool = true) -> Download {
        var download = Download(link: URL(string: "https://example.com/file")!, siteID: site, folder: URL(filePath: "/Downloads"))
        download.fileName = name
        download.batch = batch
        download.isSorted = isSorted && batch == nil
        return download
    }

    private func batch() -> Download.Batch { Download.Batch(id: UUID(), name: "Several", folder: URL(filePath: "/Downloads")) }

    /// What the app would suggest for the first of these.
    private func suggestions(
        for downloads: [Download], unpacksArchives: Bool = false, sortsByKind: Bool = false, canHaveFolder: Bool = true
    ) -> [Suggestion] {
        Suggestion.fitting(
            downloads[0], among: downloads, unpacksArchives: unpacksArchives, sortsByKind: sortsByKind, canHaveFolder: canHaveFolder
        )
    }

    // MARK: Unpacking

    @Test(arguments: [
        ("photos.zip", true), ("tool-1.0.tar.gz", true), ("backup.7z", true), ("movie.mp4", false),
        // Apple's archives have a setting of their own, and macOS can't open the last one by itself.
        ("Xcode_27.3.xip", false), ("app.dmg", false), ("data.zst", false),
    ])
    func offersToUnpackArchives(name: String, expected: Bool) {
        #expect(suggestions(for: [download(name)]) == (expected ? [.unpacking] : []))
        #expect(suggestions(for: [download(name)], unpacksArchives: true).isEmpty)
    }

    /// These stay packed, whatever the setting says.
    @Test func leavesFilesThatWereChosenTogetherAlone() {
        #expect(suggestions(for: [download("photos.zip", in: batch())]).isEmpty)
    }

    // MARK: Folders

    @Test func offersAFolderTheThirdTime() {
        let files = ["a.bin", "b.bin", "c.bin"].map { download($0, from: site) }
        #expect(suggestions(for: Array(files.prefix(2))).isEmpty)
        #expect(suggestions(for: files) == [.siteFolder])
        #expect(suggestions(for: files, canHaveFolder: false).isEmpty)
        // They have found their order already.
        #expect(suggestions(for: files, sortsByKind: true).isEmpty)
        // Two from here, and one from somewhere else.
        #expect(suggestions(for: Array(files.prefix(2)) + [download("d.bin", from: UUID())]).isEmpty)
        #expect(suggestions(for: ["a.bin", "b.bin", "c.bin"].map { download($0) }).isEmpty, "These aren't from any site")
    }

    @Test func aModelWithManyFilesCountsOnce() {
        let models: [Download] = [batch(), batch()].flatMap { batch in ["a.bin", "b.bin", "c.bin"].map { download($0, from: site, in: batch) } }
        #expect(suggestions(for: models).isEmpty)
        #expect(suggestions(for: models + [download("d.bin", from: site)]) == [.siteFolder])
    }

    @Test func offersToSortWhenThereAreThreeKinds() {
        let files = ["movie.mp4", "slides.pdf", "app.dmg"].map { download($0) }
        #expect(suggestions(for: files) == [.sorting])
        #expect(suggestions(for: files, sortsByKind: true).isEmpty)
        #expect(suggestions(for: files.dropLast() + [download("other.mp4")]).isEmpty, "Two kinds aren't many")
        #expect(suggestions(for: [download("model.bin")] + files).isEmpty, "Nobody could sort this one")
        #expect(suggestions(for: files.dropLast() + [download("app.dmg", isSorted: false)]).isEmpty, "The last one has another folder")
    }

    @Test func theMostHelpfulOneComesFirst() {
        let files = ["photos.zip", "slides.pdf", "app.dmg"].map { download($0, from: site) }
        #expect(suggestions(for: files) == [.unpacking, .siteFolder, .sorting])
    }

    // MARK: Time

    @Test(arguments: [
        (20, 3600.0, true), (23, 9000, true), (4, 9000, true), (19, 9000, false), (5, 9000, false), (12, 90000, false), (22, 3500, false),
    ])
    func offersSleepForTheNight(hour: Int, seconds: Double, expected: Bool) throws {
        let calendar = Calendar(identifier: .gregorian)
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: hour, minute: 30)))
        #expect(Suggestion.isForTheNight(timeLeft: seconds, at: date, in: calendar) == expected)
        #expect(!Suggestion.isForTheNight(timeLeft: nil, at: date, in: calendar))
    }

    /// In the morning, the question about sleeping goes away.
    @Test(arguments: [(19, false), (20, true), (23, true), (0, true), (4, true), (5, false), (12, false)])
    func knowsWhenTheNightIsOver(hour: Int, expected: Bool) throws {
        let calendar = Calendar(identifier: .gregorian)
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: hour, minute: 59)))
        #expect(Suggestion.isNight(at: date, in: calendar) == expected)
    }

    /// In minutes: when the app last saved its list, when someone logged in, and when the app was opened.
    @Test(arguments: [
        (0, 10, 60, true), (0, 10, 11, false), (20, 10, 60, false),
    ])
    func knowsWhenDownloadsHadToWait(saved: Double, login: Double, now: Double, expected: Bool) {
        func time(_ minutes: Double) -> Date { Date(timeIntervalSince1970: minutes * 60) }
        #expect(Suggestion.hasWaited(since: time(saved), login: time(login), now: time(now)) == expected)
        #expect(!Suggestion.hasWaited(since: nil, login: time(login), now: time(now)), "There was no list yet")
        #expect(!Suggestion.hasWaited(since: time(saved), login: nil, now: time(now)))
    }

    // MARK: Answers

    @Test func doesNotAskTwiceADay() {
        let start = Date.now, day = 86_400.0
        var answers = Suggestion.Answers()
        #expect(Suggestion.allCases.allSatisfy { answers.allow($0, at: start) })

        answers.note(.notNow, to: .unpacking, at: start)
        #expect(Suggestion.allCases.allSatisfy { !answers.allow($0, at: start + day / 2) })
        #expect(!answers.allow(.unpacking, at: start + 2 * day) && answers.allow(.sorting, at: start + 2 * day))
        #expect(answers.allow(.unpacking, at: start + 8 * day))

        answers.note(.never, to: .unpacking, at: start + 8 * day)
        #expect(!answers.allow(.unpacking, at: start + 5000 * day) && answers.allow(.sorting, at: start + 10 * day))
    }

    @Test func countsTheDayFromTheQuestion() {
        let start = Date.now, day = 86_400.0
        var answers = Suggestion.Answers()
        answers.noteSuggestion(at: start)
        #expect(Suggestion.allCases.allSatisfy { !answers.allow($0, at: start + day / 2) }, "Nobody has answered yet")
        #expect(Suggestion.allCases.allSatisfy { answers.allow($0, at: start + day) })

        // It has waited for three days. The next one shouldn't come right after the answer.
        answers.note(.never, to: .unpacking, at: start + 3 * day)
        #expect(!answers.allow(.sorting, at: start + 3.5 * day) && answers.allow(.sorting, at: start + 4 * day))
    }

    /// Whoever turns a setting off again after that has made up their mind.
    @Test(arguments: Suggestion.allCases) func aYesCountsForGood(suggestion: Suggestion) {
        let start = Date.now
        var answers = Suggestion.Answers()
        answers.note(.yes, to: suggestion, at: start)
        // Sleeping is only for the moment, and can be right another time.
        #expect(answers.allow(suggestion, at: start + 100 * 86_400) == (suggestion == .sleeping))
    }

    /// They are kept in the app's preferences.
    @Test func answersCanBeSaved() throws {
        var answers = Suggestion.Answers()
        answers.note(.never, to: .sorting)
        let data = try PropertyListSerialization.data(fromPropertyList: answers.dates, format: .binary, options: 0)
        let dates = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Date])
        #expect(Suggestion.Answers(dates: dates) == answers)
    }
}
