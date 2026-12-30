import CryptoKit
import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Sites

@MainActor @Suite struct CollectionTests {
    /// Two pages of answers, the way Hugging Face splits long lists.
    private func addModel(to it: Setup) {
        let hash = SHA256.hash(data: it.server.file).hex
        let size = it.server.file.count
        it.server.change {
            $0.pages["/api/models/owner/a-model/tree/main?recursive=true"] = .init("""
                [{"type": "directory", "oid": "1", "size": 0, "path": "onnx"},
                 {"type": "file", "oid": "2", "size": 12, "path": "config.json"},
                 {"type": "file", "oid": "3", "size": \(size), "path": "model.safetensors",
                  "lfs": {"oid": "\(hash)", "size": \(size), "pointerSize": 135}}]
                """, type: "application/json", next: "/api/models/owner/a-model/tree/main?cursor=2")
            $0.pages["/api/models/owner/a-model/tree/main?cursor=2"] = .init("""
                [{"type": "file", "oid": "4", "size": \(size), "path": "onnx/model.onnx",
                  "lfs": {"oid": "\(hash)", "size": \(size), "pointerSize": 135}},
                 {"type": "file", "oid": "5", "size": \(size), "path": "onnx/../../../outside",
                  "lfs": {"oid": "\(hash)", "size": \(size), "pointerSize": 135}}]
                """, type: "application/json")
        }
    }

    @Test func aModelOffersItsFiles() async throws {
        try await withSetup(collections: .models) { it in
            addModel(to: it)
            it.list.add(it.link("owner/a-model"), to: it.folder)
            #expect(try await it.waitForEnd() == .hasFiles)
            let id = try it.download.id
            let list = try #require(it.list.fileLists[id])
            #expect(list.title == "owner/a-model")
            #expect(list.folder == "a-model")
            #expect(list.files.map(\.path) == ["config.json", "model.safetensors", "onnx/model.onnx", "onnx/../../../outside"])
            #expect(list.files[2].link.path() == "/owner/a-model/resolve/main/onnx/model.onnx")

            let folder = it.folder.appending(path: "a-model", directoryHint: .isDirectory)
            it.list.add(Array(list.files.dropFirst()), from: list, to: folder, for: id)
            #expect(it.list.downloads.map(\.name) == ["model.safetensors", "model.onnx", "outside"])
            #expect(Set(it.list.downloads.map(\.batch)).count == 1)
            #expect(it.list.downloads.first?.batch?.name == "owner/a-model")
            #expect(it.list.fileLists.isEmpty)
            try await wait(for: "all to finish") { it.list.downloads.allSatisfy(\.isFinished) }
            #expect(it.list.downloads.allSatisfy { $0.state == .finished(isVerified: true) })
            // Whatever a site calls its files, they stay inside the folder.
            let names = FileManager.default.subpaths(atPath: it.folder.path())?.sorted()
            #expect(names == [
                "a-model", "a-model/model.safetensors", "a-model/onnx", "a-model/onnx/Download",
                "a-model/onnx/Download/Download", "a-model/onnx/Download/Download/Download",
                "a-model/onnx/Download/Download/Download/outside", "a-model/onnx/model.onnx",
            ])
        }
    }

    @Test func cancellingAModelLeavesNothingBehind() async throws {
        try await withSetup(collections: .models) { it in
            addModel(to: it)
            it.server.change { $0.bytesPerSecond = 64 << 10 }
            it.list.add(it.link("owner/a-model"), to: it.folder)
            _ = try await it.waitForEnd()
            let id = try it.download.id
            let list = try #require(it.list.fileLists[id])
            it.list.add(Array(list.files[1...2]), from: list, to: it.folder.appending(path: "a-model", directoryHint: .isDirectory), for: id)
            try await wait(for: "both to start") { it.list.downloads.allSatisfy { $0.bytesDone > 0 } }
            #expect(it.files == ["a-model"])
            for download in it.list.downloads { it.list.remove(download.id) }
            try await wait(for: "the folder to go") { it.files.isEmpty }
        }
    }

    /// When it is its turn, there may be nobody to choose.
    @Test func asksRightAwayEvenIfOthersGoFirst() async throws {
        try await withSetup(collections: .models) { it in
            addModel(to: it)
            it.server.change { $0.bytesPerSecond = 64 << 10 }
            it.list.settings.downloadsAtOnce = 1
            it.list.add(it.link("public"), to: it.folder)
            try await it.waitForProgress(1)
            it.list.add(it.link("owner/a-model"), to: it.folder)
            it.list.add(it.link("get"), to: it.folder)
            it.list.add(it.link("signed"), to: it.folder)
            try await wait(for: "all to be settled") { !it.list.downloads.contains { $0.state == .connecting } }
            #expect(it.list.downloads.map(\.state) == [.queued, .needsSignIn, .hasFiles, .downloading])
            #expect(it.list.downloads[0].name == TestServer.fileName)
            #expect(it.list.downloads[0].bytesTotal == Int64(it.server.file.count))
        }
    }

    @Test func aLostConnectionDoesNotUseUpTheFilesThatWait() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 256 << 10 }
            it.list.settings.downloadsAtOnce = 2
            let files = (1...10).map { FileList.File(path: "part-\($0).bin", link: it.link("pub/part-\($0).bin")) }
            it.list.add(files, from: FileList(title: "Parts", files: files), to: it.folder)
            try await wait(for: "two to start") { it.list.downloads.count { $0.state == .downloading } == 2 }
            it.server.change { $0.isDown = true }
            try await wait(for: "them to notice") { it.list.downloads.contains { $0.state == .offline } }
            try await Task.sleep(for: .seconds(1))
            #expect(it.list.active.count == 10, "None should give up")
            let waiting = it.list.downloads.filter { $0.state == .queued }
            #expect(waiting.count >= 8)

            it.server.change {
                $0.isDown = false
                $0.bytesPerSecond = nil
            }
            try await wait(for: "all to finish") { it.list.downloads.allSatisfy(\.isFinished) }
            #expect(it.files.count == 10)
        }
    }

    @Test func thousandsOfFilesAreNoTrouble() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 16 << 10 }
            let files = (1...5000).map { FileList.File(path: "\($0 % 50)/part-\($0).bin", link: it.link("pub/part-\($0).bin")) }
            let time = try await ContinuousClock().measure {
                it.list.add(files, from: FileList(title: "Parts", files: files), to: it.folder)
                try await wait(for: "some to start") { it.list.downloads.count { $0.state == .downloading } == 5 }
                it.list.pauseAll()
                it.list.resumeAll()
                it.list.remove(it.list.downloads.map(\.id))
            }
            #expect(time < .seconds(10), "It took \(time)")
            #expect(it.list.downloads.isEmpty)
        }
    }

    @Test func oneFileOfManyStandsAlone() async throws {
        try await withSetup(collections: .models) { it in
            addModel(to: it)
            it.list.add(it.link("owner/a-model"), to: it.folder)
            _ = try await it.waitForEnd()
            let id = try it.download.id
            let list = try #require(it.list.fileLists[id])
            it.list.add([list.files[1]], from: list, to: it.folder, for: id)
            #expect(try it.download.batch == nil)
            try await it.expectFile(named: "model.safetensors", isVerified: true)
        }
    }

    @Test func aPageAboutAFileLeadsToTheFile() async throws {
        try await withSetup(collections: .models) { it in
            it.list.add(it.link("owner/a-model/blob/main/model.safetensors"), to: it.folder)
            try await it.expectFile()
            #expect(it.server.requests.contains { $0.path == "/owner/a-model/resolve/main/model.safetensors" })
        }
    }

    /// Large models would otherwise get a hundred signed links at once, and most run out before their turn.
    @Test func filesAskForTheirLinkOnlyWhenItIsTheirTurn() async throws {
        try await withSetup { it in
            it.server.change { $0.bytesPerSecond = 128 << 10 }
            it.list.settings.downloadsAtOnce = 2
            let files = (1...12).map { FileList.File(path: "part-\($0).bin", link: it.link("pub/part-\($0).bin")) }
            it.list.add(files, from: FileList(title: "Parts", files: files), to: it.folder)
            try await wait(for: "two to start") { it.list.active.filter { $0.state == .downloading }.count == 2 }
            try await Task.sleep(for: .milliseconds(300))
            #expect(it.list.downloads.map(\.state) == [.downloading, .downloading] + Array(repeating: .queued, count: 10))
            #expect(Set(it.server.requests.map(\.path)) == ["/pub/part-1.bin", "/pub/part-2.bin"])

            it.server.change { $0.bytesPerSecond = nil }
            it.list.settings.downloadsAtOnce = 5
            try await wait(for: "all to finish") { it.list.downloads.allSatisfy(\.isFinished) }
            #expect(it.files.count == 12)
        }
    }

    @Test(arguments: [
        ("https://huggingface.co/openai/whisper", "models openai/whisper main "),
        ("https://huggingface.co/openai/whisper/tree/main", "models openai/whisper main "),
        ("https://huggingface.co/openai/whisper/tree/v2/onnx/small", "models openai/whisper v2 onnx/small"),
        ("https://huggingface.co/datasets/a/b", "datasets a/b main "),
        ("https://huggingface.co/openai/whisper/discussions", nil),
        ("https://huggingface.co/openai/whisper/resolve/main/config.json", nil),
        ("https://huggingface.co/models", nil),
    ])
    func readsModelLinks(link: String, expected: String?) throws {
        let page = ModelPage(try #require(URL(string: link)))
        #expect(page.map { "\($0.kind) \($0.name) \($0.revision) \($0.folder)" } == expected)
    }

    @Test func asksForTheRightModel() throws {
        let page = try #require(ModelPage(URL(string: "https://huggingface.co/datasets/a/b/tree/main/my%20folder?x=1")!))
        #expect(page.address.absoluteString == "https://huggingface.co/api/datasets/a/b/tree/main/my%20folder?recursive=true")
        #expect(page.link(to: "my folder/c#1.bin").absoluteString == "https://huggingface.co/datasets/a/b/resolve/main/my%20folder/c%231.bin")
    }

    @Test(arguments: [
        ("https://github.com/aria2/aria2", "https://api.github.com/repos/aria2/aria2/releases/latest"),
        ("https://github.com/aria2/aria2.git", "https://api.github.com/repos/aria2/aria2/releases/latest"),
        ("https://github.com/aria2/aria2/releases/", "https://api.github.com/repos/aria2/aria2/releases/latest"),
        ("https://github.com/a/b/releases/tag/v1/2", "https://api.github.com/repos/a/b/releases/tags/v1/2"),
        ("https://github.com/a/b/releases/download/1/c.zip", nil),
        ("https://github.com/a/b/issues", nil),
        ("https://github.com/a", nil),
    ])
    func readsReleaseLinks(link: String, address: String?) throws {
        let page = ReleasePage(try #require(URL(string: link)))
        #expect(page?.address(at: URL(string: "https://api.github.com")!).absoluteString == address)
    }

    @Test func listsTheFilesOfARelease() throws {
        let hash = String(repeating: "a1", count: 32)
        let page = try #require(ReleasePage(URL(string: "https://github.com/owner/app")!))
        let list = try #require(page.fileList(in: Data("""
            {"tag_name": "v1.0", "assets": [
              {"name": "App.zip", "size": 10, "digest": "sha256:\(hash)", "browser_download_url": "https://github.com/owner/app/releases/download/v1.0/App.zip"},
              {"name": "Old.zip", "size": 20, "digest": null, "browser_download_url": "https://github.com/owner/app/releases/download/v1.0/Old.zip"}]}
            """.utf8)))
        #expect(list.title == "owner/app")
        #expect(list.version == "v1.0")
        #expect(list.folder == nil)
        #expect(list.files.map(\.path) == ["App.zip", "Old.zip", "app-v1.0 source code.zip", "app-v1.0 source code.tar.gz"])
        #expect(list.files.map(\.sha256) == [hash, nil, nil, nil])
        #expect(list.files[2].link.absoluteString == "https://github.com/owner/app/archive/refs/tags/v1.0.zip")
        #expect(page.fileList(in: Data(#"{"message": "Not Found"}"#.utf8)) == nil)
    }

    @Test func findsTheFilesOnAPage() {
        let links: [(String, Bool)] = [
            ("https://a.com/disk.iso", false), ("https://a.com/disk.iso#top", false), ("https://a.com/my%20app.dmg?x=1", false),
            ("https://a.com/", false), ("https://a.com/index.html", false), ("https://a.com/download.php?id=1", false),
            ("https://a.com/v1.0", false), ("https://a.com/get?id=1", true), ("mailto:a@b.zip", false),
            ("https://a.com/list.sha256", false),
        ]
        let found = files(among: links.map { (URL(string: $0.0)!, $0.1) })
        #expect(found.map(\.path) == ["disk.iso", "my app.dmg", "get", "list.sha256"])
    }

    @Test func aSiteThatIsBuiltInByNowAppearsOnce() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json")
            let old = SiteList(builtIn: [.gitHub], savedAt: file)
            old.add(Site(name: "ipsw", homePage: URL(string: "https://www.ipsw.me")!))
            let videos = Site(name: "WWDC", homePage: URL(string: "https://developer.apple.com/videos")!)
            old.add(videos)
            #expect(SiteList(savedAt: file).all == Site.builtIn + [videos])
        }
    }
}

@Suite struct AppleVersionTests {
    /// Others keep these lists, and could make a mistake in one of thousands of entries.
    @Test func oneOddEntryIsOnlyLeftOut() throws {
        let link = "https://download.developer.apple.com/Developer_Tools/Xcode_27.3/Xcode_27.3.xip"
        let xcode = "{\"name\": \"Xcode\", \"version\": {\"number\": \"27.3\", \"release\": {\"release\": true}}, \"links\": {\"download\": {\"url\": \"\(link)\"}}}"
        #expect(try xcodeVersions(in: Data("[{\"name\": 7}, \(xcode), null, \"odd\"]".utf8)).map(\.name) == ["Xcode 27.3"])
        let phone = "{\"name\": \"iPhone 18\", \"identifier\": \"iPhone19,1\"}"
        #expect(try appleDevices(in: Data("[\(phone), {\"name\": \"iPhone\"}]".utf8)).map(\.identifier) == ["iPhone19,1"])
        // If nothing fits any more, that isn't the same as an empty list.
        let device = try #require(AppleDevice(name: "", identifier: "iPhone19,1"))
        #expect(try systemVersions(for: device, in: Data("{\"firmwares\": []}".utf8)).isEmpty)
        #expect(throws: (any Error).self) { try systemVersions(for: device, in: Data("{\"firmwares\": [{\"version\": 27}]}".utf8)) }
    }

    /// Above the list, someone can choose between them.
    @Test(arguments: [
        ([SoftwareVersion.Stage.canary, .final, .candidate, .canary, .beta, .final], [SoftwareVersion.Stage.final, .candidate, .beta, .canary]),
        ([.beta, .final, .beta], [.final, .beta]), ([.final, .final], [.final]), ([], []),
    ])
    func knowsWhichStagesAreInAList(stages: [SoftwareVersion.Stage], expected: [SoftwareVersion.Stage]) throws {
        let link = try #require(URL(string: "https://example.com/a.dmg"))
        let versions = stages.map {
            SoftwareVersion(name: "", build: "", date: nil, stage: $0, neededMacOS: nil, isSigned: nil, file: FileList.File(path: "a.dmg", link: link))
        }
        #expect(versions.stages == expected)
    }

    @Test func readsTheXcodeList() throws {
        let versions = try xcodeVersions(in: Data("""
            [{"name": "Xcode", "version": {"number": "27.3", "build": "27C47", "release": {"release": true}},
              "date": {"year": 2026, "month": 12, "day": 14}, "requires": "26.6", "checksums": {"sha1": "1"},
              "links": {"download": {"url": "https://download.developer.apple.com/Developer_Tools/Xcode_27.3/Xcode_27.3.xip", "size": 5, "architectures": ["arm64"]}}},
             {"name": "Xcode", "version": {"number": "27.3", "build": "27C47", "release": {"rc": 1}},
              "links": {"download": {"url": "https://download.developer.apple.com/a/Xcode_27.3_RC.xip"}}},
             {"name": "Xcode", "version": {"number": "27.3", "build": "27C5035i", "release": {"beta": 2}},
              "links": {"download": {"url": "https://download.developer.apple.com/a/Xcode_27.3_beta_2.xip"}}},
             {"name": "Xcode", "version": {"number": "27.2", "build": "27B48", "release": {"rc": 1}},
              "links": {"download": {"url": "https://download.developer.apple.com/a/Xcode_27.2_RC.xip"}}},
             {"name": "Xcode (Apple Silicon)", "version": {"number": "26.0", "build": "17A1", "release": {"beta": 1}},
              "links": {"download": {"url": "https://download.developer.apple.com/a/b.xip"}}},
             {"name": "Xcode", "version": {"number": "1.0", "build": null, "release": {"release": true}}, "links": null},
             {"name": "Xcode", "version": {"number": "9.9", "build": "1", "release": {"release": true}},
              "links": {"download": {"url": "https://example.com/Xcode.xip"}}}]
            """.utf8))
        #expect(versions.map(\.name)
            == ["Xcode 27.3", "Xcode 27.3 beta 2", "Xcode 27.2 Release Candidate", "Xcode 26.0 beta (Apple Silicon)"])
        #expect(versions.map(\.stage) == [.final, .beta, .candidate, .beta])
        let first = try #require(versions.first)
        #expect(first.neededMacOS == "26.6")
        #expect(first.file.path == "Xcode_27.3.xip")
        #expect(first.file.link.absoluteString
            == "https://developer.apple.com/services-account/download?path=/Developer_Tools/Xcode_27.3/Xcode_27.3.xip")
        #expect(first.date.map { Calendar(identifier: .gregorian).component(.day, from: $0) } == 14)
    }

    @Test func listsAllDevicesWithSystemFiles() throws {
        let names = ["iPhone1,1", "iPhone19,7", "iPhone9,1", "iPad17,4", "Watch5,4", "MacBookPro17,1", "Mac18,5", "Mac9,9",
                     "VirtualMac2,1", "AppleTV5,3", "iPod9,1", "AudioAccessory5,1", "RealityDevice17,1", "iBridge2,1",
                     "iBridge2,22", "Something1,1"]
        let entries = names.map { #"{"name": "The \#($0)", "identifier": "\#($0)", "boards": []}"# }.joined(separator: ",")
        let devices = try appleDevices(in: Data("[\(entries)]".utf8))
        func identifiers(_ kind: AppleDevice.Kind) -> [String] { devices.filter { $0.kind == kind }.map(\.identifier) }
        #expect(identifiers(.iPhone) == ["iPhone19,7", "iPhone9,1", "iPhone1,1"])
        #expect(identifiers(.iPad) == ["iPad17,4"])
        #expect(identifiers(.mac) == ["VirtualMac2,1", "Mac18,5", "Mac9,9", "MacBookPro17,1"])
        #expect(identifiers(.appleTV) == ["AppleTV5,3"])
        #expect(identifiers(.other) == ["RealityDevice17,1", "AudioAccessory5,1", "iPod9,1", "iBridge2,1", "Something1,1"])
        #expect(devices.first { $0.identifier == "VirtualMac2,1" }?.name == "Virtual Machines")
        #expect(devices.first { $0.identifier == "iBridge2,1" }?.name == "Macs with a T2 Chip")
    }

    @Test(arguments: [
        ("iPhone19,7", "27.3.1", "iOS 27.3.1"), ("iPod9,1", "15.8.8", "iOS 15.8.8"), ("iPad11,1", "12.2", "iOS 12.2"),
        ("iPad11,1", "13.1", "iPadOS 13.1"), ("Mac18,5", "27.0", "macOS 27.0"), ("VirtualMac2,1", "12.4", "macOS 12.4"),
        ("AppleTV5,3", "18.0", "tvOS 18.0"), ("AppleTV3,2", "8.4.7", "Apple TV Software 8.4.7"),
        ("RealityDevice17,1", "26.0", "visionOS 26.0"), ("iBridge2,1", "9.0", "bridgeOS 9.0"), ("New1,1", "1.0", "Version 1.0"),
    ])
    func knowsWhatASystemIsCalled(device: String, version: String, name: String) throws {
        #expect(try #require(AppleDevice(name: "", identifier: device)).system(version) == name)
    }

    @Test func readsTheListForADevice() throws {
        let hash = String(repeating: "AB", count: 32)
        let versions = try systemVersions(for: #require(AppleDevice(name: "", identifier: "VirtualMac2,1")), in: Data("""
            {"name": "Apple Virtual Machine 1", "firmwares": [
              {"version": "27.9", "buildid": "26J1", "url": "https://updates.cdn-apple.com/UniversalMac_27.9_26J1_Restore.ipsw", "filesize": 7, "signed": false, "sha256sum": "", "releasedate": "2026-09-14T17:00:00Z"},
              {"version": "27.10", "buildid": "26K1", "url": "https://updates.cdn-apple.com/UniversalMac_27.10_26K1_Restore.ipsw", "filesize": 8, "signed": true, "sha256sum": "\(hash)", "releasedate": "2026-12-21T19:05:19Z"},
              {"version": "1", "buildid": "1", "url": "https://example.com/a.ipsw", "signed": true},
              {"version": "2", "buildid": "2", "url": "https://not-cdn-apple.com/a.ipsw", "signed": true},
              {"version": "3", "buildid": "3", "url": "http://updates.cdn-apple.com/a.ipsw", "signed": true}]}
            """.utf8))
        #expect(versions.map(\.name) == ["macOS 27.10", "macOS 27.9"])
        #expect(versions.map(\.isSigned) == [true, false])
        #expect(versions.map(\.file.sha256) == [hash.lowercased(), nil])
        #expect(versions[0].date != nil)
    }

    @Test func findsOldFilesAtASecureAddress() throws {
        let phone = try #require(AppleDevice(name: "", identifier: "iPhone5,1"))
        let versions = try systemVersions(for: phone, in: Data("""
            {"firmwares": [
              {"version": "9.3.5", "buildid": "13G36", "url": "http://appldnld.apple.com/a/iPhone5,1_9.3.5%2013G36.ipsw", "signed": false},
              {"version": "10.3.3", "buildid": "14G60", "url": "http://appldnld.apple.com/ios/b.ipsw", "signed": true},
              {"version": "9.3.5", "buildid": "13G5", "url": "https://secure-appldnld.apple.com/c.ipsw", "signed": false}]}
            """.utf8))
        #expect(versions.map(\.build) == ["14G60", "13G36", "13G5"])
        #expect(versions.map(\.file.link.absoluteString) == [
            "https://secure-appldnld.apple.com/ios/b.ipsw", "https://secure-appldnld.apple.com/a/iPhone5,1_9.3.5%2013G36.ipsw",
            "https://secure-appldnld.apple.com/c.ipsw",
        ])
    }

    @Test(arguments: [#"{"name": "HomePod"}"#, #"{"name": "HomePod", "firmwares": null}"#, #"{"firmwares": []}"#])
    func acceptsDevicesWithoutFiles(answer: String) throws {
        #expect(try systemVersions(for: #require(AppleDevice(name: "", identifier: "AudioAccessory1,1")), in: Data(answer.utf8)).isEmpty)
    }

    /// They install every version. Whether Apple signs it only matters since the iPhone 3GS.
    @Test(arguments: [("iPhone1,1", nil), ("iPod2,1", nil), ("iPhone2,1", false), ("iPod3,1", false)])
    func knowsWhichDevicesDontAskApple(device: String, isSigned: Bool?) throws {
        let versions = try systemVersions(for: #require(AppleDevice(name: "", identifier: device)), in: Data("""
            {"firmwares": [
              {"version": "4.1", "buildid": "8B117", "url": "https://secure-appldnld.apple.com/a.ipsw", "signed": true},
              {"version": "3.1.3", "buildid": "7E18", "url": "https://secure-appldnld.apple.com/b.ipsw", "signed": false}]}
            """.utf8))
        #expect(versions.map(\.isSigned) == [true, isSigned])
    }

    @Test(arguments: [
        ("UniversalMac_27.3.1_26C91_Restore.ipsw", "VirtualMac2,1/26C91"),
        ("iPhone17,1_27.3_24C69_Restore.ipsw", "iPhone17,1/24C69"),
        ("iPhone16,1,iPhone16,2_27.3_24C69_Restore.ipsw", "iPhone16,1/24C69"),
        ("iPad_Pro_M4_27.3_24C69_Restore.ipsw", nil),
        ("Xcode.xip", nil),
    ])
    func knowsWhichDeviceAFileIsFor(name: String, place: String?) {
        let address = Firmware.address(for: URL(string: "https://updates.cdn-apple.com/x/\(name)")!, at: URL(string: "https://api.ipsw.me/v4")!)
        #expect(address?.absoluteString == place.map { "https://api.ipsw.me/v4/ipsw/" + $0 })
    }
}

/// The site's own page can stand in for a list that isn't available, but only if it is there.
@MainActor @Suite struct MissingListTests {
    @Test(arguments: [
        ("200 OK", true), ("401 Unauthorized", true), ("403 Forbidden", true), ("404 Not Found", false),
        ("500 Internal Server Error", false), ("503 Service Unavailable", false),
    ])
    func looksWhetherAPageIsThere(answer: String, isThere: Bool) async throws {
        let server = try await TestServer()
        server.change { $0.outage = answer }
        #expect(await SiteList(builtIn: [], savedAt: nil).canOpen(server.address) == isThere)
    }

    @Test func noticesThatNobodyAnswers() async throws {
        let server = try await TestServer()
        server.change { $0.isDown = true }
        let sites = SiteList(builtIn: [], savedAt: nil)
        #expect(await sites.canOpen(server.address) == false)
        #expect(await sites.canOpen(URL(string: "http://no-such-host.invalid/")!) == false)
    }

    @Test func anEmptyListIsNotTheRightOne() throws {
        #expect(throws: URLError.self) { try full(xcodeVersions(in: Data("[]".utf8))) }
        #expect(throws: URLError.self) { try full(appleDevices(in: Data("[]".utf8))) }
        #expect(try full([1]) == [1])
    }
}
