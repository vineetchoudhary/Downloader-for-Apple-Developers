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
        ("https://developer.android.com/studio/archive", "Android Studio"),
        ("https://swcdn.apple.com/a/InstallAssistant.pkg", "macOS Installers"),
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

    // MARK: Sorting

    /// The way versions up to 3.2.0 save their sites, without any dates.
    private struct OldFile: Codable {
        var added: [Site]
        var names: [Site.ID: String] = [:]
        var hidden: Set<Site.ID> = []
    }

    private func site(_ name: String) -> Site {
        Site(name: name, homePage: URL(string: "https://\(name.lowercased().replacing(" ", with: "-")).example.com/")!)
    }

    /// The dates in the file, by what each site is called.
    private func dates(in file: URL, _ sites: SiteList) throws -> [String: Date] {
        struct File: Decodable { let dates: [Site.ID: Date] }
        let dates = try JSONDecoder().decode(File.self, from: Data(contentsOf: file)).dates
        return Dictionary(uniqueKeysWithValues: dates.compactMap { id, date in sites.site(withID: id).map { ($0.name, date) } })
    }

    @Test(arguments: [true, false])
    func sitesFromOlderVersionsGetOneDate(isVersion300: Bool) async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json"), own = [site("Zebra"), site("Apple Pie")]
            let old = OldFile(added: own, names: [Site.gitHub.id: "Code"], hidden: [Site.ipsw.id])
            try (isVersion300 ? JSONEncoder().encode(own) : JSONEncoder().encode(old)).write(to: file)
            let start = Date.now, sites = SiteList(savedAt: file)
            // Nothing gets lost, and nothing changes its place.
            #expect(sites.all.map(\.id) == (Site.builtIn + own).map(\.id))
            #expect(sites.inSidebar(by: .oldestFirst) == sites.inSidebar)
            #expect(sites.inSidebar(by: .newestFirst) == sites.inSidebar)
            if !isVersion300 {
                #expect(sites.site(withID: Site.gitHub.id)?.name == "Code")
                #expect(sites.removed == [.ipsw])
            }
            let dates = try dates(in: file, sites)
            #expect(dates.count == sites.all.count && Set(dates.values).count == 1)
            #expect(dates.values.allSatisfy { (start...Date.now).contains($0) })
            // The next start is not another update.
            #expect(try self.dates(in: file, SiteList(savedAt: file)) == dates)
        }
    }

    @Test func sortsByNameAndByDate() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json")
            let sites = SiteList(builtIn: [.gitHub, .appleDeveloper], savedAt: file)
            for name in ["zoo", "Bakery", "Site 10", "Site 9"] { sites.add(site(name)) }
            sites.change(sites.all[2], name: "aquarium", homePage: sites.all[2].homePage)
            for list in [sites, SiteList(builtIn: [.gitHub, .appleDeveloper], savedAt: file)] {
                #expect(list.inSidebar(by: .name).map(\.name) == ["Apple Developer", "aquarium", "Bakery", "GitHub", "Site 9", "Site 10"])
                #expect(list.inSidebar(by: .oldestFirst).map(\.name) == ["GitHub", "Apple Developer", "aquarium", "Bakery", "Site 10", "Site 9"])
                // Those that came with the app have the same date, so they stay the way they are.
                #expect(list.inSidebar(by: .newestFirst).map(\.name) == ["Site 9", "Site 10", "Bakery", "aquarium", "GitHub", "Apple Developer"])
            }
        }
    }

    @Test func aSiteThatComesBackIsNew() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json"), sites = SiteList(builtIn: [.gitHub, .appleDeveloper], savedAt: file)
            await sites.remove(.gitHub)
            #expect(SiteList(builtIn: [.gitHub, .appleDeveloper], savedAt: file).inSidebar(by: .oldestFirst) == [.appleDeveloper])
            sites.add(Site(name: "Again", homePage: Site.gitHub.homePage))
            #expect(sites.inSidebar(by: .oldestFirst) == [.appleDeveloper, .gitHub])
            #expect(sites.inSidebar(by: .newestFirst) == [.gitHub, .appleDeveloper])
        }
    }

    /// An update can bring sites of its own.
    @Test func newSitesOfTheAppComeLast() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json"), own = site("Mine")
            SiteList(builtIn: [.gitHub], savedAt: file).add(own)
            let sites = SiteList(builtIn: [.linux, .gitHub], savedAt: file)
            #expect(sites.inSidebar(by: .oldestFirst) == [.gitHub, own, .linux])
        }
    }

    /// Going back to an older version must work, and so must the way forward again.
    @Test func olderVersionsCanReadTheFile() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json"), own = site("Mine")
            SiteList(savedAt: file).add(own)
            let old = try JSONDecoder().decode(OldFile.self, from: Data(contentsOf: file))
            #expect(old.added == [own])
            try JSONEncoder().encode(old).write(to: file)
            #expect(SiteList(savedAt: file).inSidebar(by: .oldestFirst) == Site.builtIn + [own])
        }
    }

    @Test func leavesAFileThatItCannotRead() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json"), text = Data("{\"from\": \"a version in ten years\"}".utf8)
            try text.write(to: file)
            #expect(SiteList(savedAt: file).inSidebar(by: .name).count == Site.builtIn.count)
            #expect(try Data(contentsOf: file) == text)
        }
    }

    // MARK: Changing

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

    /// Those hosts have much more than the page that came with the app.
    @Test(arguments: ["https://developer.android.com", "https://docs.getutm.app/", "https://support.apple.com"])
    func aHostWithManyPagesCanBeASiteOfItsOwn(address: String) throws {
        let sites = SiteList(savedAt: nil), own = Site(name: "Mine", homePage: try #require(URL(string: address)))
        #expect(sites.add(own) == own)
        #expect(sites.inSidebar == Site.builtIn + [own])
        // From now on, its links are for this one, and not for a list that came with the app.
        #expect(sites.site(for: own.homePage.appending(path: "a.zip")) == own)
    }

    @Test(arguments: [("developer.apple.com", Site.appleDeveloper), ("huggingface.co", .huggingFace), ("ipsw.me", .ipsw)])
    func theNameOfTheHostIsEnough(host: String, site: Site) throws {
        #expect(SiteList(savedAt: nil).add(Site(name: "Mine", homePage: try #require(URL(string: "https://\(host)")))) == site)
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
        // Phones like to begin with a capital letter.
        ("Https://example.com/a.zip", ["https://example.com/a.zip"]),
        ("HTTP://example.com/a.zip", ["http://example.com/a.zip"]),
        // Without its beginning, but with letters and percent signs.
        ("example.com/größe%20x.zip", ["https://example.com/gr%C3%B6%C3%9Fe%20x.zip"]),
        // The way links look in Markdown and in chats.
        ("`https://example.com/a.zip`, `https://example.com/b.zip`", ["https://example.com/a.zip", "https://example.com/b.zip"]),
        ("Run `wget https://example.com/a.zip` now", ["https://example.com/a.zip"]),
        ("- **https://example.com/a.zip**: 3 GB", ["https://example.com/a.zip"]),
        ("**`https://example.com/a.zip`**", ["https://example.com/a.zip"]),
        ("*https://example.com/a.zip.*", ["https://example.com/a.zip"]),
        ("_https://example.com/a_b.zip_", ["https://example.com/a_b.zip"]),
        ("__http://example.com/a.zip__", ["http://example.com/a.zip"]),
        ("~~example.com/a.zip~~", ["https://example.com/a.zip"]),
        ("|https://example.com/a.zip|3 GB|", ["https://example.com/a.zip"]),
        ("«https://example.com/a.zip»", ["https://example.com/a.zip"]),
        ("[Foo](https://example.com/Foo_(bar))", ["https://example.com/Foo_(bar)"]),
        // An address can end with the same signs.
        ("https://example.com/a?Signature=ab~-__", ["https://example.com/a?Signature=ab~-__"]),
        ("*https://example.com/a?Signature=ab~-__*", ["https://example.com/a?Signature=ab~-__"]),
        ("https://example.com/Foo_(bar)", ["https://example.com/Foo_(bar)"]),
        ("https://example.com/a*", ["https://example.com/a*"]),
    ])
    func findsLinksInText(text: String, links: [String]) {
        #expect(webLinks(in: text).map(\.absoluteString) == links)
    }

    // MARK: Hosts

    /// People type "müller.de", and browsers copy the other form.
    @Test(arguments: ["https://müller.de/a", "https://www.MÜLLER.de", "https://xn--mller-kva.de/a", "https://m%C3%BCller.de/a"])
    func aHostHasOneForm(link: String) throws {
        let link = try #require(URL(string: link))
        #expect(link.shortHost == "xn--mller-kva.de")
        #expect(link.readableHost == "müller.de")
    }

    /// "аpple.com" begins with a Cyrillic letter. In "аррӏе.com", all of them are, except for the ending.
    @Test(arguments: [
        ("https://www.Example.com:8080/a", "example.com"), ("https://xn--strae-oqa.de", "straße.de"), ("https://xn--r8jz45g.jp", "例え.jp"),
        ("https://xn--e1afmkfd.xn--p1ai", "пример.рф"), ("https://xn--pple-43d.com", "xn--pple-43d.com"),
        ("https://xn--80ak6aa92e.com", "xn--80ak6aa92e.com"), ("https://xn--zzzzzz.de", "xn--zzzzzz.de"),
        ("http://192.168.1.5:5000", "192.168.1.5"), ("http://[::1]/", "::1"), ("file:///a", ""),
    ])
    func noSiteCanPassForAnother(link: String, name: String) throws {
        #expect(try #require(URL(string: link)).readableHost == name)
    }

    @Test func aSiteWithOtherLettersKnowsItsLinks() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json"), sites = SiteList(savedAt: file)
            let page = try #require(webLinks(in: "müller.de/files").first), copied = try #require(URL(string: "https://cdn.xn--mller-kva.de/a.zip"))
            let site = sites.add(Site(name: page.shortHost, homePage: page))
            #expect(site.name == "müller.de")
            for list in [sites, SiteList(savedAt: file)] {
                #expect(list.site(for: copied) == site)
                #expect(list.add(Site(name: "Again", homePage: try #require(URL(string: "https://müller.de/files")))) == site)
            }
            sites.change(site, name: "", homePage: try #require(URL(string: "https://größe.de")))
            #expect(sites.site(withID: site.id)?.name == "größe.de")
        }
    }

    /// Up to 3.2.0, a site could have a host that not all of its links had, and that was its name, too.
    @Test func renewsTheHostsOfOldSites() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appending(path: "Sites.json"), page = try #require(URL(string: "https://xn--mller-kva.de/"))
            let old = ["m%c3%bcller.de", "50% off"].map { Site(id: UUID(), name: $0, homePage: page, hosts: ["m%c3%bcller.de"]) }
            try JSONEncoder().encode(old).write(to: file)
            let sites = SiteList(builtIn: [], savedAt: file)
            #expect(sites.all.map(\.name) == ["müller.de", "50% off"])
            #expect(sites.site(for: page)?.id == old[0].id)
        }
    }

    /// Someone's own site for a whole host leaves the links to those lists of the app that know the checksums.
    @Test func theLongestHostWins() throws {
        let sites = SiteList(savedAt: nil)
        func add(_ host: String) throws -> Site { sites.add(Site(name: host, homePage: try #require(URL(string: "https://\(host)/x")))) }
        func owner(_ link: String) throws -> Site? { sites.site(for: try #require(URL(string: link))) }
        let apple = try add("apple.com"), example = try add("example.com"), files = try add("files.example.com")
        _ = try add("swcdn.apple.com")
        #expect(try owner("https://www.apple.com/a.zip") == apple)
        #expect(try owner("https://swcdn.apple.com/a/InstallAssistant.pkg") == .macOS)
        #expect(try owner("https://download.developer.apple.com/a.xip") == .appleDeveloper)
        #expect(try owner("https://files.example.com/a.zip") == files)
        #expect(try owner("https://a.example.com/a.zip") == example)
    }

    // MARK: Pages for signing in

    @Test(arguments: [
        "https://example.com/login", "https://example.com/account/Login?next=/a", "https://example.com/signin", "https://example.com/users/sign_in",
        "https://example.com/sign-in", "https://example.com/LogIn", "https://example.com/log-on", "https://example.com/auth", "https://example.com/sso",
        "https://example.com/oauth2/v2.0/authorize", "https://example.com/idp/SSOService.php", "https://example.com/wp-login.php",
        "https://example.com/loginpage", "https://example.com/ssoredirect", "https://login.example.com/", "https://weblogin.example.edu/a",
        "https://example.auth0.com/a", "https://accounts.example.com/a", "https://idmsa.apple.com/IDMSWebAuth/signin",
        "https://developer.apple.com/unauthorized/",
    ])
    func knowsWherePeopleSignIn(link: String) throws {
        #expect(try #require(URL(string: link)).looksLikeSignIn)
    }

    /// A part of a word says nothing.
    @Test(arguments: [
        "https://example.com/lessons/5", "https://example.com/authors", "https://example.com/authentic", "https://example.com/crossover",
        "https://example.com/designing-interfaces", "https://example.com/code-signing", "https://example.com/bloginfo",
        "https://example.com/blog-in-german", "https://authors.example.com/", "https://example.com/accounts/settings",
        "https://example.com/download?next=/login", "https://example.com/logout",
    ])
    func doesNotTakeOtherPagesForThat(link: String) throws {
        #expect(try #require(URL(string: link)).looksLikeSignIn == false)
    }

    // MARK: Names and checksums

    /// Many servers say "plain text" about every kind of file that they don't know, and then the system adds ".txt".
    @Test(arguments: [
        ("https://example.com/config.yaml", nil, "config.yaml"), ("https://example.com/a%20b.tar.gz?x=1", nil, "a b.tar.gz"),
        ("https://example.com/LICENSE", nil, "LICENSE"), ("https://example.com/SHA256SUMS", nil, "SHA256SUMS"),
        ("https://example.com/.gitignore", nil, "gitignore"), ("https://example.com/config.yaml", "attachment", "config.yaml"),
        // Here it helps, or someone wants it.
        ("https://example.com/notes", nil, "notes.txt"), ("https://example.com/notes.txt", nil, "notes.txt"), ("https://example.com/", nil, "example.com.txt"),
        ("https://example.com/config.yaml", "attachment; filename=\"config.yaml.txt\"", "config.yaml.txt"),
    ])
    func addsNoEndingToAName(link: String, disposition: String?, name: String) throws {
        let link = try #require(URL(string: link))
        let headers = ["Content-Type": "text/plain; charset=utf-8", "Content-Disposition": disposition].compactMapValues(\.self)
        let response = try #require(HTTPURLResponse(url: link, statusCode: 200, httpVersion: nil, headerFields: headers))
        #expect(RemoteFile(response, at: link, from: link, headers: [:]).name == name)
        // The browser asks the system for a name, too, if the page has none.
        #expect(RemoteFile(response, at: link, from: link, named: response.suggestedFilename, headers: [:]).name == name)
        #expect(RemoteFile(response, at: link, from: link, named: "from the page.txt", headers: [:]).name == "from the page.txt")
    }

    /// 1 and 2 stand for two checksums.
    @Test(arguments: [
        ("1  arm64/boot.iso\n2  boot.iso", "2"), ("1 *arm64/boot.iso\n2 *./boot.iso", "2"), ("1\n2  boot.iso", "2"),
        ("1  arm64/boot.iso\n2  x86/boot.iso", nil), ("1  out/boot.iso", "1"), ("1  out/boot.iso\n1  copy/boot.iso", "1"),
    ])
    func aFileInAnotherFolderIsAnotherFile(list: String, checksum: String?) {
        func long(_ text: String) -> String {
            ["1", "2"].reduce(text) { $0.replacing($1, with: String(repeating: $1, count: 64)) }
        }
        #expect(sha256(of: "boot.iso", in: long(list)) == checksum.map(long))
    }
}
