import Foundation
import Testing
@testable import Sites

@MainActor @Suite struct SiteTests {
    @Test(arguments: [
        ("https://download.developer.apple.com/Developer_Tools/Xcode/Xcode.xip", "Apple Developer"),
        ("https://developer.apple.com/services-account/download?path=/a.dmg", "Apple Developer"),
        ("https://updates.cdn-apple.com/a.ipsw", nil),
        ("https://www.github.com/a/b/releases/download/1/c.zip", "GitHub"),
        ("https://codeload.github.com/a/b/zip/main", "GitHub"),
        ("https://notgithub.com/a.zip", nil),
        ("https://github.com.example.com/a.zip", nil),
        ("https://huggingface.co/a/b/resolve/main/c", "Hugging Face"),
    ])
    func knowsWhoseLinkItIs(link: String, site: String?) throws {
        #expect(SiteList(savedAt: nil).site(for: try #require(URL(string: link)))?.name == site)
    }

    @Test func savesTheSitesThatWereAdded() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json")
            let site = Site(name: "Example", homePage: URL(string: "https://www.example.com/files")!)
            let sites = SiteList(savedAt: file)
            sites.add(site)
            #expect(SiteList(savedAt: file).all == Site.builtIn + [site])
            #expect(sites.site(for: URL(string: "https://cdn.example.com/a.zip")!) == site)
            await sites.remove(site)
            #expect(SiteList(savedAt: file).all == Site.builtIn)
        }
    }

    @Test func readsTheListOfVersion300() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json")
            let site = Site(name: "Example", homePage: URL(string: "https://example.com/files")!)
            try JSONEncoder().encode([site]).write(to: file)
            #expect(SiteList(savedAt: file).inSidebar == Site.builtIn + [site])
        }
    }

    @Test func changesASiteThatWasAdded() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json")
            let sites = SiteList(savedAt: file)
            let site = sites.add(Site(name: "Example", homePage: URL(string: "https://example.com/files")!))
            sites.change(site, name: " Work ", homePage: URL(string: "https://files.example.org/new")!)
            for list in [sites, SiteList(savedAt: file)] {
                let changed = try #require(list.site(withID: site.id))
                #expect(changed.name == "Work")
                #expect(changed.homePage.absoluteString == "https://files.example.org/new")
                #expect(list.site(for: URL(string: "https://files.example.org/a.zip")!) == changed)
                #expect(list.site(for: URL(string: "https://example.com/a.zip")!) == nil)
            }
            sites.change(site, name: "", homePage: site.homePage)
            #expect(sites.site(withID: site.id)?.name == "example.com")
        }
    }

    @Test func changesOnlyTheNameOfABuiltInSite() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json")
            let sites = SiteList(savedAt: file)
            sites.change(.gitHub, name: "Code", homePage: URL(string: "https://example.com")!)
            let changed = try #require(SiteList(savedAt: file).site(withID: Site.gitHub.id))
            #expect(changed.name == "Code")
            #expect(changed.homePage == Site.gitHub.homePage)
            #expect(sites.isBuiltIn(changed))
            sites.change(changed, name: " ", homePage: changed.homePage)
            #expect(SiteList(savedAt: file).all == Site.builtIn)
        }
    }

    @Test(arguments: ["https://github.com", "https://www.github.com/", "https://github.com/search"])
    func builtInSitesCanGoAndComeBack(address: String) async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json")
            let sites = SiteList(savedAt: file)
            await sites.remove(.gitHub)
            for list in [sites, SiteList(savedAt: file)] {
                #expect(!list.inSidebar.contains(.gitHub))
                #expect(list.removed == [.gitHub])
                // Its links still work as before.
                #expect(list.site(for: URL(string: "https://github.com/a/b/releases")!) == .gitHub)
            }
            #expect(sites.add(Site(name: "Mine", homePage: URL(string: address)!)) == .gitHub)
            #expect(SiteList(savedAt: file).inSidebar == Site.builtIn)
        }
    }

    @Test func aPageOfABuiltInSiteCanBeASiteOfItsOwn() {
        let sites = SiteList(savedAt: nil)
        let videos = Site(name: "WWDC", homePage: URL(string: "https://developer.apple.com/videos")!)
        #expect(sites.add(videos) == videos)
        #expect(sites.add(Site(name: "Again", homePage: videos.homePage)) == videos)
        #expect(sites.inSidebar == Site.builtIn + [videos])
    }

    @Test(arguments: [
        ("https://github.com/aria2/aria2/releases/download/release-1.37.0/aria2-1.37.0.tar.xz",
         "https://api.github.com/repos/aria2/aria2/releases/tags/release-1.37.0"),
        ("https://github.com/a/b/releases/latest/download/c.zip", "https://api.github.com/repos/a/b/releases/latest"),
        ("https://github.com/a/b/releases/download/v1/2/c.zip", "https://api.github.com/repos/a/b/releases/tags/v1/2"),
        ("https://github.com/a/b/archive/refs/tags/1.zip", nil),
        ("https://github.com/a/b", nil),
        ("https://example.com/a/b/releases/download/1/c.zip", nil),
    ])
    func findsTheReleaseOfAGitHubFile(link: String, address: String?) throws {
        #expect(GitHubRelease(try #require(URL(string: link)))?.address.absoluteString == address)
    }

    @Test func readsTheChecksumOfAGitHubFile() throws {
        let hash = String(repeating: "a1", count: 32)
        let answer = Data("""
            {"tag_name": "1", "assets": [
              {"name": "b c.zip", "digest": "sha256:\(hash)", "size": 1},
              {"name": "old.zip", "digest": null, "size": 1},
              {"name": "odd.zip", "digest": "md5:abc", "size": 1}
            ]}
            """.utf8)
        func checksum(of file: String) throws -> String? {
            try #require(GitHubRelease(URL(string: "https://github.com/a/b/releases/download/1/\(file)")!)).sha256(in: answer)
        }
        #expect(try checksum(of: "b%20c.zip") == hash)
        #expect(try checksum(of: "old.zip") == nil)
        #expect(try checksum(of: "odd.zip") == nil)
        #expect(try checksum(of: "missing.zip") == nil)
    }

    @Test(arguments: [
        ("https://example.com/a.zip", ["https://example.com/a.zip"]),
        ("  example.com/a.zip\n", ["https://example.com/a.zip"]),
        ("http://example.com/a.zip", ["http://example.com/a.zip"]),
        ("https://a.com/1.zip\nhttps://b.com/2.zip\nhttps://a.com/1.zip", ["https://a.com/1.zip", "https://b.com/2.zip"]),
        ("Get it at https://example.com/a.zip.", ["https://example.com/a.zip"]),
        ("https://example.com/a.zip?key=1&x=%20y", ["https://example.com/a.zip?key=1&x=%20y"]),
        ("someone@example.com", []),
        ("ftp://example.com/a.zip", []),
        ("just some words", []),
        ("", []),
    ])
    func findsLinksInText(text: String, links: [String]) {
        #expect(webLinks(in: text).map(\.absoluteString) == links)
    }
}
