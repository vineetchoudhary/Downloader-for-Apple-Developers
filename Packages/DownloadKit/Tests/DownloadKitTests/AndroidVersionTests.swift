import Foundation
import Testing
@testable import Sites

@Suite struct AndroidVersionTests {
    /// Shaped like the list that JetBrains keeps.
    private func list(_ entries: [(name: String, channel: String, links: [String])]) throws -> Data {
        let items = entries.map { entry in
            [
                "name": entry.name, "version": "2026.2.3.7", "build": "AI-262.10968.63.2623.17261753", "channel": entry.channel,
                "platformBuild": "262.10968.63", "platformVersion": "2026.2.3", "date": "December 7, 2026",
                "download": entry.links.map { ["size": "1.5 GB", "link": $0, "checksum": String(repeating: "a1", count: 32)] },
            ] as [String: Any]
        }
        return try JSONSerialization.data(withJSONObject: ["content": ["version": "429", "item": items]])
    }

    private let place = "https://edgedl.me.gvt1.com/android/studio/install/2026.2.3.7/android-studio-rabbit3-patch1"

    @Test func readsAVersion() throws {
        let answer = try list([("Android Studio Rabbit 3 | 2026.2.3 Patch 1", "Patch", [
            place + "-linux.tar.gz", place + "-mac.dmg", place + "-mac_arm.zip", place + "-mac_arm.dmg", place + "-windows.exe",
        ])])
        let version = try #require(androidStudioVersions(in: answer).first)
        #expect(version.name == "Android Studio Rabbit 3 | 2026.2.3 Patch 1")
        #expect(version.build == "2026.2.3.7")
        #expect(version.date.map { Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: $0) }
            == DateComponents(year: 2026, month: 12, day: 7))
        #expect(version.file.link.absoluteString == place + "-mac_arm.dmg")
        #expect(version.file.path == "android-studio-rabbit3-patch1-mac_arm.dmg")
        #expect(version.file.sha256 == String(repeating: "a1", count: 32))
        // It is rounded, and a download with another size would count as another file.
        #expect(version.file.size == nil)
        #expect(version.roughSize == "1.5 GB")
    }

    @Test(arguments: [
        ("Release", SoftwareVersion.Stage.final), ("Patch", .final), ("RC", .candidate), ("Beta", .beta), ("Canary", .canary), ("Preview", .canary),
    ])
    func knowsHowFinishedItIs(channel: String, stage: SoftwareVersion.Stage) throws {
        let versions = try androidStudioVersions(in: list([("Android Studio", channel, [place + "-mac_arm.dmg"])]))
        #expect(versions.map(\.stage) == [stage])
    }

    @Test func leavesOutWhatDoesNotFit() throws {
        let versions = try androidStudioVersions(in: list([
            ("Only for Intel", "Release", [place + "-mac.dmg", place + "-mac.zip"]),
            ("As a ZIP", "Canary", [place + "-mac_arm.zip"]),
            ("The same file again", "Canary", [place + "-mac_arm.zip"]),
            ("From elsewhere", "Release", ["https://example.com/android-studio-mac_arm.dmg"]),
            ("From a place that sounds like Google", "Release", ["https://dl.google.com.example.com/android-studio-mac_arm.dmg"]),
            ("Not secure", "Release", ["http://dl.google.com/android-studio-mac_arm.dmg"]),
            ("From the old place", "Release", ["https://dl.google.com/android-studio-mac_arm.dmg"]),
        ]))
        #expect(versions.map(\.name) == ["As a ZIP", "From the old place"])
    }

    /// Someone else keeps the list, and may change its form one day.
    @Test(arguments: ["name", "version", "channel", "date", "download"]) func oneOddEntryIsOnlyLeftOut(key: String) throws {
        let answer = try list([("Odd", "Release", [place + "-a-mac_arm.dmg"]), ("Good", "Release", [place + "-b-mac_arm.dmg"])])
        var all = try #require(JSONSerialization.jsonObject(with: answer) as? [String: [String: Any]])
        var items = try #require(all["content"]?["item"] as? [[String: Any]])
        items[0][key] = nil
        all["content"]?["item"] = items
        let versions = try androidStudioVersions(in: JSONSerialization.data(withJSONObject: all))
        // Without its date, a version is still good.
        #expect(versions.map(\.name) == (key == "date" ? ["Odd", "Good"] : ["Good"]))
    }

    @Test func somethingElseIsNoList() {
        #expect(throws: (any Error).self) { try androidStudioVersions(in: Data("<html>".utf8)) }
    }
}
