import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Sites

@MainActor @Suite struct MacInstallerTests {
    @Test func readsApplesList() throws {
        func product(_ name: String, _ package: String, _ description: String = "https://swdist.apple.com/a/%.dist") -> String {
            """
            <key>\(name)</key><dict><key>PostDate</key><date>2026-12-21T18:01:02Z</date>
              <key>Packages</key><array>
                <dict><key>Size</key><integer>5</integer><key>URL</key><string>https://swcdn.apple.com/a/MajorOSInfo.pkg</string></dict>
                <dict><key>Size</key><integer>18009605666</integer><key>URL</key><string>\(package)</string></dict></array>
              <key>Distributions</key><dict><key>English</key><string>\(description.replacing("%", with: name))</string></dict></dict>
            """
        }
        let offers = try macOffers(in: Data("""
            <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Products</key><dict>
            \(product("1", "https://swcdn.apple.com/content/1/InstallAssistant.pkg"))
            \(product("2", "http://swcdn.apple.com/content/2/InstallAssistant.pkg", "http://swdist.apple.com/a/%.dist"))
            \(product("3", "https://swcdn.apple.com/content/3/Safari.pkg"))
            \(product("4", "https://example.com/InstallAssistant.pkg"))
            \(product("5", "https://swcdn.apple.com/content/5/InstallAssistant.pkg", "https://example.com/%.dist"))
            <key>6</key><dict><key>PostDate</key><date>2026-12-21T18:01:02Z</date></dict>
            </dict></dict></plist>
            """.utf8)).sorted { $0.link.path() < $1.link.path() }
        #expect(offers.map(\.link.absoluteString)
            == ["https://swcdn.apple.com/content/1/InstallAssistant.pkg", "https://swcdn.apple.com/content/2/InstallAssistant.pkg"])
        #expect(offers.map(\.description.absoluteString) == ["https://swdist.apple.com/a/1.dist", "https://swdist.apple.com/a/2.dist"])
        #expect(offers.map(\.size) == [18_009_605_666, 18_009_605_666])
        let date = try Date("2026-12-21T18:01:02Z", strategy: .iso8601)
        #expect(offers.map(\.date) == [date, date])
    }

    private func version(_ title: String, _ number: String, _ build: String, intel: Int, silicon: Int) -> SoftwareVersion? {
        func names(_ count: Int) -> String { (0..<count).map { "'J\($0)AP'" }.joined(separator: ", ") }
        let offer = MacOffer(link: URL(string: "https://swcdn.apple.com/InstallAssistant.pkg")!, size: 7, date: nil, description: URL(string: "/")!)
        return offer.version(describedBy: """
            <installer-gui-script><title>\(title)</title><auxinfo><dict><key>BUILD</key>
                <string>\(build)</string><key>VERSION</key>
                <string>\(number)</string></dict></auxinfo><script>
            var supportedBoardIDs = [\(names(intel))];
            var supportedDeviceIDs = [\(names(silicon))];</script></installer-gui-script>
            """)
    }

    @Test func knowsWhatAnInstallerIsCalled() throws {
        let tahoe = try #require(version("macOS Tahoe", "26.7.5", "25G450", intel: 7, silicon: 66))
        #expect(tahoe.name == "macOS Tahoe 26.7.5")
        #expect(tahoe.file.path == "macOS Tahoe 26.7.5 (25G450).pkg")
        #expect(tahoe.stage == .final && tahoe.macs == .alsoIntel && tahoe.isSigned == nil)
        let beta = try #require(version("macOS 27 Golden Gate Beta", "27.4", "26D5036l", intel: 0, silicon: 66))
        #expect(beta.name == "macOS Golden Gate 27.4 beta")
        #expect(beta.stage == .beta && beta.macs == .appleSilicon)
        let new = try #require(version("macOS 27 Golden Gate", "27.2.1", "26B8132", intel: 0, silicon: 4))
        #expect(new.name == "macOS Golden Gate 27.2.1" && new.macs == .fewNew)
        #expect(version("macOS", "27", "", intel: 0, silicon: 1) == nil)
    }

    /// Each one is described in a file of its own, and some of these may not arrive.
    @Test func knowsMostOfThemFromTheLastTime() async throws {
        try await withSetup { it in
            let good = "<title>macOS Tahoe</title><key>VERSION</key><string>26.7.5</string><key>BUILD</key><string>25G450</string>"
            it.server.change {
                $0.pages["/1.dist"] = .init(good)
                $0.pages["/4.dist"] = .init("Something else")
            }
            let offers = (1...4).map { number in
                MacOffer(link: URL(string: "https://swcdn.apple.com/\(number)/InstallAssistant.pkg")!, size: 7, date: nil, description: it.link("\(number).dist"))
            }
            var old = try #require(version("macOS Sequoia", "15.8", "24H1", intel: 0, silicon: 60))
            old = SoftwareVersion(
                name: old.name, build: old.build, date: nil, stage: .final, neededMacOS: nil, isSigned: nil,
                file: FileList.File(path: old.file.path, link: offers[1].link)
            )
            let session = URLSession(cookies: nil, timeout: 5)
            let (found, missing) = await versions(of: offers, known: [old], in: session)
            #expect(Set(found.map(\.name)) == ["macOS Tahoe 26.7.5", "macOS Sequoia 15.8"])
            #expect(missing == 1, "The third one is new, and nobody knows what it is")
        }
    }

    @Test func putsTheNewestFirst() throws {
        let all = [
            ("macOS Sequoia", "15.10", "24K1", 60), ("macOS Sequoia", "15.9", "24J1", 60), ("macOS 27 Golden Gate", "27.2.1", "26B8132", 4),
            ("macOS 27 Golden Gate", "27.2.1", "26B131", 60), ("macOS 27 Golden Gate Beta", "27.4", "26D1a", 60),
            ("macOS 27 Golden Gate", "27.2", "26B123", 60), ("macOS 27 Golden Gate", "27.2.1", "26B7131", 2), ("macOS Big Sur", "11.7.11", "20G1", 60),
        ].compactMap { version($0.0, $0.1, $0.2, intel: 0, silicon: $0.3) }
        #expect(sorted(all).map(\.build) == ["26D1a", "26B131", "26B8132", "26B7131", "26B123", "24K1", "24J1", "20G1"])
    }

    @Test func asksForTheNewestListFirst() {
        func names(_ system: Int) -> [String] {
            catalogs(for: system).map { $0.lastPathComponent.components(separatedBy: "-15-")[0] }
        }
        #expect(names(26) == ["index-27seed-27-26", "index-27-26"])
        #expect(names(27) == names(26))
        #expect(names(28) == ["index-28seed-28-27-26", "index-28-27-26", "index-27seed-27-26", "index-27-26"])
    }

    /// The same form as Apple's: https://swcdn.apple.com/…/InstallAssistant.pkg.integrityDataV1
    private func list(of file: Data, pieceSize: Int = 3_000_000) -> Data {
        func bytes(_ number: some FixedWidthInteger) -> Data { withUnsafeBytes(of: number.littleEndian) { Data($0) } }
        let pieces = stride(from: 0, to: file.count, by: pieceSize).map { file[$0..<min($0 + pieceSize, file.count)] }
        var list = Data("CNKL".utf8) + bytes(UInt32(36)) + Data([1, 1, 2, 0])
        list += bytes(UInt64(pieces.count)) + bytes(UInt64(36)) + bytes(UInt64(36 + 36 * pieces.count))
        for piece in pieces { list += bytes(UInt32(piece.count)) + Data(SHA256.hash(data: piece)) }
        return list + Data(count: 32)
    }

    @Test(arguments: [true, false, nil]) func comparesAnInstallerWithItsPieces(isRight: Bool?) async throws {
        try await withSetup(checksums: .inPieces) { it in
            let file = isRight == false ? Data(count: it.server.file.count) : it.server.file
            let pieces = isRight.map { _ in TestServer.Page(list(of: file)) }
            it.server.change { $0.pages["/pub/InstallAssistant.pkg.integrityDataV1"] = pieces }
            it.list.add(it.link("pub/InstallAssistant.pkg"), to: it.folder)
            if isRight == false {
                #expect(try await it.waitForFailure().contains("arrived damaged"))
                #expect(it.files.isEmpty)
                #expect(try it.download.bytesDone == 0)
            } else {
                try await it.expectFile(isVerified: isRight == true)
                let remark = isRight == true ? nil : "Couldn't be compared with Apple's checksums"
                #expect(try it.download.remark == remark)
            }
        }
    }

    @Test func readsOnlyListsThatMakeSense() throws {
        let file = Data((0..<10_000).map { UInt8(truncatingIfNeeded: $0) })
        let good = list(of: file, pieceSize: 4000)
        #expect(PieceList(good)?.pieces.map(\.size) == [4000, 4000, 2000])
        #expect(PieceList(Data()) == nil)
        #expect(PieceList(good.prefix(100)) == nil)
        #expect(PieceList(Data("<html>".utf8) + good) == nil)
        for place in 12..<28 {
            var bad = good
            bad[place] = 255
            #expect(PieceList(bad) == nil, "Byte \(place)")
        }
    }

    @Test func noticesMissingAndExtraBytes() async throws {
        try await withTemporaryFolder { folder in
            let data = Data((0..<10_000).map { UInt8(truncatingIfNeeded: $0) })
            let list = try #require(PieceList(list(of: data, pieceSize: 4000)))
            for (content, isRight) in [(data, true), (data.dropLast(), false), (data + [0], false), (data.prefix(8000), false)] {
                let file = folder.appending(path: UUID().uuidString)
                try Data(content).write(to: file)
                #expect(try await list.match(file) == isRight)
            }
        }
    }

    @Test func aFileBeingComparedIsCompleteAfterARestart() async throws {
        try await withTemporaryFolder { folder in
            var download = Download(link: URL(string: "https://swcdn.apple.com/a/InstallAssistant.pkg")!, siteID: Site.macOS.id, folder: folder)
            download.fileName = "macOS.pkg"
            download.state = .comparing
            let file = folder.appending(path: "Downloads.json")
            try JSONEncoder().encode([download]).write(to: file)
            let list = DownloadList(engine: .init(program: aria2), sites: SiteList(savedAt: nil), savedAt: file)
            #expect(list.downloads.map(\.state) == [.finished(isVerified: false)])
        }
    }
}
