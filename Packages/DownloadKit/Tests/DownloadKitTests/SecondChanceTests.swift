import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Engine
@testable import Sites

@Suite struct ListsOnDiskTests {
    @Test func bringsBackAList() async throws {
        try await withTemporaryFolder { folder in
            let lists = SavedLists(in: folder.appending(path: "Lists")), day = Date(timeIntervalSince1970: 1_766_000_000)
            #expect(lists.list("Xcode", of: AppleVersion.self) == nil)
            let version = AppleVersion(
                name: "macOS Tahoe 26.7.5", build: "25G450", date: day, stage: .final, neededMacOS: nil, isSigned: nil, macs: .alsoIntel,
                file: FileList.File(path: "a.pkg", link: URL(string: "https://swcdn.apple.com/a.pkg")!, size: 18_400_000_000)
            )
            lists.save([version], as: "Xcode", at: day)
            let saved = try #require(lists.list("Xcode", of: AppleVersion.self))
            #expect(saved.entries == [version] && saved.date == day)
            // Something else must not be taken for it.
            #expect(lists.list("Xcode", of: AppleDevice.self) == nil)
            #expect(lists.list("iPhone18,1", of: AppleVersion.self) == nil)
        }
    }

    @Test func staysInItsFolder() async throws {
        try await withTemporaryFolder { folder in
            let lists = SavedLists(in: folder.appending(path: "Lists"))
            lists.save(["a"], as: "../../elsewhere")
            let found = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            #expect(found == ["Lists"])
        }
    }
}
