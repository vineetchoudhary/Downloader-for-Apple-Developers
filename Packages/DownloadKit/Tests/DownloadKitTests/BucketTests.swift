import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Sites

@Suite struct BucketLinkTests {
    @Test(arguments: [
        // Amazon, in all the ways it has had over the years.
        ("https://noaa-goes16.s3.amazonaws.com/", .amazon(region: nil), "noaa-goes16", "", true),
        ("https://noaa-goes16.s3.amazonaws.com", .amazon(region: nil), "noaa-goes16", "", true),
        ("https://1000genomes.s3.amazonaws.com/release/20130502/", .amazon(region: nil), "1000genomes", "release/20130502/", true),
        ("https://1000genomes.s3.amazonaws.com/release/20130502", .amazon(region: nil), "1000genomes", "release/20130502", false),
        ("https://sentinel-cogs.s3.us-west-2.amazonaws.com/a/b.tif", .amazon(region: "us-west-2"), "sentinel-cogs", "a/b.tif", false),
        ("https://sentinel-cogs.s3-us-west-2.amazonaws.com/a/b.tif", .amazon(region: "us-west-2"), "sentinel-cogs", "a/b.tif", false),
        ("https://a-bucket.s3.dualstack.eu-west-1.amazonaws.com/a.zip", .amazon(region: "eu-west-1"), "a-bucket", "a.zip", false),
        ("https://s3.amazonaws.com/openneuro.org/ds000001/", .amazon(region: nil), "openneuro.org", "ds000001/", true),
        ("https://s3.af-south-1.amazonaws.com/deafrica-landsat", .amazon(region: "af-south-1"), "deafrica-landsat", "", true),
        ("https://openneuro.org.s3.amazonaws.com/ds000001/a%20b.txt", .amazon(region: nil), "openneuro.org", "ds000001/a b.txt", false),
        // Pages to look around in a bucket.
        ("https://noaa-goes16.s3.amazonaws.com/index.html", .amazon(region: nil), "noaa-goes16", "", true),
        ("https://noaa-goes16.s3.amazonaws.com/index.html#ABI-L1b-RadC/2023/", .amazon(region: nil), "noaa-goes16", "ABI-L1b-RadC/2023/", true),
        ("https://noaa-goes16.s3.amazonaws.com/index.html#/ABI-L1b-RadC%2F2023", .amazon(region: nil), "noaa-goes16", "ABI-L1b-RadC/2023", true),
        ("https://commondatastorage.googleapis.com/chromium-browser-snapshots/index.html?prefix=Mac_Arm/", .google, "chromium-browser-snapshots", "Mac_Arm/", true),
        ("https://a-bucket.s3.amazonaws.com/?prefix=a/b/&delimiter=/", .amazon(region: nil), "a-bucket", "a/b/", true),
        // Google.
        ("https://storage.googleapis.com/gcp-public-data-landsat/LC08/01/", .google, "gcp-public-data-landsat", "LC08/01/", true),
        ("https://flutter_infra_release.storage.googleapis.com/a.zip", .google, "flutter_infra_release", "a.zip", false),
        ("https://storage.cloud.google.com/a-bucket/a.zip", .google, "a-bucket", "a.zip", false),
        ("https://console.cloud.google.com/storage/browser/gcp-public-data-landsat", .google, "gcp-public-data-landsat", "", true),
        ("https://console.cloud.google.com/storage/browser/gcp-public-data-landsat/LC08/01;tab=objects?prefix=&forceOnObjectsSortingFiltering=false", .google, "gcp-public-data-landsat", "LC08/01", true),
        ("https://console.cloud.google.com/storage/browser/_details/a-bucket/a/b.zip;tab=live_object", .google, "a-bucket", "a/b.zip", false),
    ] as [(String, BucketLink.Service, String, String, Bool)])
    func understands(link: String, service: BucketLink.Service, bucket: String, key: String, isFolder: Bool) throws {
        let address = try #require(URL(string: link))
        let place = try #require(BucketLink(address))
        #expect(place.service == service)
        #expect(place.bucket == bucket)
        #expect(place.key == key)
        #expect(place.isFolder == isFolder)
    }

    @Test(arguments: [
        // These are good for one file only, and only the way they are.
        "https://a-bucket.s3.amazonaws.com/a.zip?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Signature=1234",
        "https://a-bucket.s3.amazonaws.com/a.zip?AWSAccessKeyId=A&Expires=1&Signature=x%2By",
        "https://storage.googleapis.com/a-bucket/a.zip?X-Goog-Algorithm=GOOG4&X-Goog-Signature=1234",
        "https://a-bucket.s3.amazonaws.com/a.zip?versionId=1234",
        "https://storage.googleapis.com/storage/v1/b/a-bucket/o/a.zip?alt=media",
        "https://storage.googleapis.com/download/storage/v1/b/a-bucket/o/a.zip?alt=media",
        // Something else.
        "https://a-bucket.s3-website-us-east-1.amazonaws.com/", "https://s3.amazonaws.com/", "https://storage.googleapis.com/",
        "https://aws.amazon.com/s3/", "https://console.cloud.google.com/storage/overview", "https://cloud.google.com/storage",
        "https://s3.amazonaws.com.example.com/a-bucket/", "https://example.com/s3.amazonaws.com/a.zip", "ftp://a-bucket.s3.amazonaws.com/a.zip",
        "https://firebasestorage.googleapis.com/v0/b/a-bucket/o/a.zip?alt=media",
    ])
    func leavesOtherLinksAlone(link: String) throws {
        let address = try #require(URL(string: link))
        #expect(BucketLink(address) == nil)
    }

    /// Whatever works stays as it was pasted.
    @Test(arguments: [
        ("https://a-bucket.s3.amazonaws.com/a+b%20c.zip", nil, false),
        ("https://s3.amazonaws.com/a-bucket/a+b.zip", nil, false),
        ("https://s3.amazonaws.com/with.dots/a.zip", nil, false),
        ("https://a-bucket.s3-us-west-2.amazonaws.com/a.zip", nil, false),
        ("https://a_bucket.storage.googleapis.com/a.zip", nil, false),
        ("https://storage.googleapis.com/a-bucket/a+b.zip", nil, false),
        // No certificate fits this one.
        ("https://with.dots.s3.us-west-2.amazonaws.com/a.zip", "https://s3.us-west-2.amazonaws.com/with.dots/a.zip", false),
        // These want everyone to sign in, even for public files.
        ("https://storage.cloud.google.com/a-bucket/a%2Bb.zip", "https://storage.googleapis.com/a-bucket/a%2Bb.zip", true),
        ("https://console.cloud.google.com/storage/browser/_details/a-bucket/a/b.zip;tab=live_object", "https://storage.googleapis.com/a-bucket/a/b.zip", true),
    ] as [(String, String?, Bool)])
    func asksForAFileAtTheRightAddress(link: String, address: String?, isGooglesPage: Bool) throws {
        let link = try #require(URL(string: link)), place = try #require(BucketLink(link))
        #expect(place.address(for: link).absoluteString == address ?? link.absoluteString)
        #expect(link.isGoogleCloudPage == isGooglesPage)
    }

    @Test(arguments: [
        ("s3://1000genomes/release/20130502/", ["https://1000genomes.s3.amazonaws.com/release/20130502/"]),
        ("s3://1000genomes", ["https://1000genomes.s3.amazonaws.com/"]),
        ("  gs://gcp-public-data-landsat/LC08/\n", ["https://storage.googleapis.com/gcp-public-data-landsat/LC08/"]),
        // This name looks like a website, and its certificate wouldn't fit in front.
        ("s3://openneuro.org/ds000001/", ["https://s3.amazonaws.com/openneuro.org/ds000001/"]),
        // Any sign can be in a name.
        ("s3://a-bucket/a b+c#d?e&f%g=ü.zip", ["https://a-bucket.s3.amazonaws.com/a%20b%2Bc%23d%3Fe%26f%25g%3D%C3%BC.zip"]),
        // The way people have them in commands and texts.
        ("aws s3 cp s3://a-bucket/a.zip . --no-sign-request", ["https://a-bucket.s3.amazonaws.com/a.zip"]),
        ("aws s3 sync \"s3://a-bucket/my files/\" . --no-sign-request", ["https://a-bucket.s3.amazonaws.com/my%20files/"]),
        ("s3://a-bucket/a/ --no-sign-request", ["https://a-bucket.s3.amazonaws.com/a/"]),
        ("gsutil -m cp -r gs://a-bucket/a/* .", ["https://storage.googleapis.com/a-bucket/a/"]),
        ("gs://a-bucket/**", ["https://storage.googleapis.com/a-bucket/"]),
        ("s3://a-bucket/a*", ["https://a-bucket.s3.amazonaws.com/a%2A"]),
        ("S3://a-bucket/a.zip", ["https://a-bucket.s3.amazonaws.com/a.zip"]),
        ("s3a://a-bucket/a.parquet", ["https://a-bucket.s3.amazonaws.com/a.parquet"]),
        ("The data is in gs://a-bucket/a/, or s3://b-bucket/b.csv.", ["https://storage.googleapis.com/a-bucket/a/", "https://b-bucket.s3.amazonaws.com/b.csv"]),
        ("https://example.com/1.zip s3://a-bucket/2.zip https://example.com/3.zip",
         ["https://example.com/1.zip", "https://a-bucket.s3.amazonaws.com/2.zip", "https://example.com/3.zip"]),
        ("s3://a-bucket/1.zip\ns3://a-bucket/2.zip\ns3://a-bucket/1.zip", ["https://a-bucket.s3.amazonaws.com/1.zip", "https://a-bucket.s3.amazonaws.com/2.zip"]),
        ("s3://", []), ("s3://ab", []), ("logs://a-bucket/a", []),
        // What follows on the same line is mostly not a part of the name.
        ("s3://a-bucket/2026/01/ has everything", ["https://a-bucket.s3.amazonaws.com/2026/01/"]),
        ("s3://a-bucket/2026/01/.", ["https://a-bucket.s3.amazonaws.com/2026/01/"]),
        ("gs://a-bucket/model.zip (3 GB)", ["https://storage.googleapis.com/a-bucket/model.zip"]),
        ("s3://a-bucket/data is open to everyone.", ["https://a-bucket.s3.amazonaws.com/data"]),
        // But names can have spaces in them.
        ("s3://a-bucket/my file.zip, and more", ["https://a-bucket.s3.amazonaws.com/my%20file.zip"]),
        ("s3://a-bucket/my data/v1.2 final/", ["https://a-bucket.s3.amazonaws.com/my%20data/v1.2%20final/"]),
        ("s3://a-bucket/file (1).zip (3 GB)", ["https://a-bucket.s3.amazonaws.com/file%20%281%29.zip"]),
        ("cp 's3://a-bucket/what now?' .", ["https://a-bucket.s3.amazonaws.com/what%20now%3F"]),
        // A web address can have such a link in it.
        ("https://example.com/open?file=gs://a-bucket/a.tif", ["https://example.com/open?file=gs://a-bucket/a.tif"]),
        ("https://example.com/s3://a-bucket/a.zip s3://b-bucket/b.zip", ["https://example.com/s3://a-bucket/a.zip", "https://b-bucket.s3.amazonaws.com/b.zip"]),
        // What comes after a link in a text is no part of it.
        ("The data is in s3://1000genomes.", ["https://1000genomes.s3.amazonaws.com/"]),
        ("(s3://openneuro.org).", ["https://s3.amazonaws.com/openneuro.org/"]),
        ("数据在s3://a-bucket/a.zip、gs://b-bucket/b/。", ["https://a-bucket.s3.amazonaws.com/a.zip", "https://storage.googleapis.com/b-bucket/b/"]),
        ("s3://a-bucket/a.zip，谢谢", ["https://a-bucket.s3.amazonaws.com/a.zip"]),
        ("**s3://a-bucket/a.zip**", ["https://a-bucket.s3.amazonaws.com/a.zip"]),
        ("|s3://a-bucket/a.zip|3 GB|", ["https://a-bucket.s3.amazonaws.com/a.zip"]),
        // The same goes for what is right in front of it.
        ("URI:s3://a-bucket/a.zip", ["https://a-bucket.s3.amazonaws.com/a.zip"]),
        ("_s3://a-bucket/a.zip_", ["https://a-bucket.s3.amazonaws.com/a.zip"]),
        // Quotes look different in each language.
        ("“s3://a-bucket/my file.zip”", ["https://a-bucket.s3.amazonaws.com/my%20file.zip"]),
        ("„s3://a-bucket/my file.zip“", ["https://a-bucket.s3.amazonaws.com/my%20file.zip"]),
        ("‘s3://a-bucket/a b/’", ["https://a-bucket.s3.amazonaws.com/a%20b/"]),
        ("«s3://a-bucket/a b/» »gs://b-bucket/b/«", ["https://a-bucket.s3.amazonaws.com/a%20b/", "https://storage.googleapis.com/b-bucket/b/"]),
        ("‹s3://a-bucket/a/›", ["https://a-bucket.s3.amazonaws.com/a/"]),
        ("「s3://a-bucket/a b.zip」と『s3://a-bucket/c/』", ["https://a-bucket.s3.amazonaws.com/a%20b.zip", "https://a-bucket.s3.amazonaws.com/c/"]),
        ("‚s3://a-bucket/a b/‘ ”s3://a-bucket/c d/”", ["https://a-bucket.s3.amazonaws.com/a%20b/", "https://a-bucket.s3.amazonaws.com/c%20d/"]),
        ("《s3://a-bucket/a b.zip》", ["https://a-bucket.s3.amazonaws.com/a%20b.zip"]),
        ("`s3://a-bucket/a b/`", ["https://a-bucket.s3.amazonaws.com/a%20b/"]),
        ("s3://a-bucket/a.zip”", ["https://a-bucket.s3.amazonaws.com/a.zip"]),
        // Names can have the same signs in them.
        ("s3://a-bucket/Tom’s file.zip", ["https://a-bucket.s3.amazonaws.com/Tom%E2%80%99s%20file.zip"]),
        ("s3://a-bucket/報告（1）.pdf", ["https://a-bucket.s3.amazonaws.com/%E5%A0%B1%E5%91%8A%EF%BC%881%EF%BC%89.pdf"]),
        ("s3://a-bucket/backup(1)", ["https://a-bucket.s3.amazonaws.com/backup%281%29"]),
        // Not every dot is the one before the ending.
        ("s3://a-bucket/U.S. Census data.csv", ["https://a-bucket.s3.amazonaws.com/U.S.%20Census%20data.csv"]),
        ("s3://a-bucket/E.coli genome.fasta", ["https://a-bucket.s3.amazonaws.com/E.coli%20genome.fasta"]),
        ("s3://a-bucket/1.Introduction to it.pdf", ["https://a-bucket.s3.amazonaws.com/1.Introduction%20to%20it.pdf"]),
        ("s3://a-bucket/main.c has the code", ["https://a-bucket.s3.amazonaws.com/main.c"]),
        ("s3://a-bucket/a.parquet and b.csv", ["https://a-bucket.s3.amazonaws.com/a.parquet"]),
        ("s3://a-bucket/X.npy and labels.npy", ["https://a-bucket.s3.amazonaws.com/X.npy"]),
    ])
    func findsLinksInText(text: String, links: [String]) {
        #expect(webLinks(in: text).map(\.absoluteString) == links)
    }

    /// Someone can paste a whole book with a link in it. The app once read everything again for each word.
    @Test func aLongTextTakesNoTime() {
        let words = (1...16_000).map { "word\($0)" }.joined(separator: " ")
        let time = ContinuousClock().measure { #expect(webLinks(in: "s3://a-bucket/name " + words).count == 1) }
        #expect(time < .seconds(1), "It took \(time)")
    }

    /// Links that don't come as text are complete, and have percent signs where it takes them.
    @Test(arguments: [
        ("s3://a-bucket/my%20file.zip", "https://a-bucket.s3.amazonaws.com/my%20file.zip"),
        ("S3A://a-bucket/a/b", "https://a-bucket.s3.amazonaws.com/a/b"),
        ("s3n://with.dots/", "https://s3.amazonaws.com/with.dots/"),
        ("gs://a_bucket", "https://storage.googleapis.com/a_bucket/"),
        ("gs://a-bucket/a%23b%3Fc%25d+%C3%BC.", "https://storage.googleapis.com/a-bucket/a%23b%3Fc%25d%2B%C3%BC."),
        ("s3://a-bucket/a#b?c", "https://a-bucket.s3.amazonaws.com/a%23b%3Fc"),
        ("https://example.com/a%2Fb.?x=%20y#z)", "https://example.com/a%2Fb.?x=%20y#z)"),
        ("Https://Example.com/A.zip", "https://Example.com/A.zip"),
        ("s3://ab/a", nil), ("s3:///a", nil), ("ftp://example.com/a.zip", nil), ("file:///a.zip", nil), ("mailto:a@example.com", nil), ("https:///a", nil),
    ])
    func takesLinksThatAreNoText(link: String, address: String?) throws {
        #expect(webLink(from: try #require(URL(string: link)))?.absoluteString == address)
    }

    /// What someone has pasted comes back when the app asks about it later.
    @Test func webAddressesLeadBack() throws {
        for (service, bucket) in [(.amazon(region: nil), "a-bucket"), (.amazon(region: "af-south-1"), "with.dots"), (.google, "a_bucket")]
            as [(BucketLink.Service, String)] {
            for key in ["", "a/", "a/b.zip", "a b+c#d?e&f%20g=ü/ß.zip", "/starts/with/a slash/", "a//b"] {
                let place = BucketLink(service: service, bucket: bucket, key: key)
                #expect(BucketLink(place.link(to: key)) == place)
            }
        }
    }

    @Test func readsTheAnswers() throws {
        let amazon = try #require(BucketPage(Data("""
            <?xml version="1.0" encoding="UTF-8"?>
            <ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/"><Name>a-bucket</Name><Prefix>a/</Prefix>
            <NextContinuationToken>1x/+==</NextContinuationToken><KeyCount>5</KeyCount><MaxKeys>1000</MaxKeys><IsTruncated>true</IsTruncated>
            <Contents><Key>a/</Key><LastModified>2020-08-21T20:24:12.000Z</LastModified><Size>0</Size></Contents>
            <Contents><Key>a/Tom &amp; Jerry &lt;1&gt;.zip</Key><ETag>&quot;d41d&quot;</ETag><Size>12345678901</Size>
            <Owner><ID>7</ID></Owner><StorageClass>STANDARD</StorageClass></Contents>
            <Contents><Key>a/2020_$folder$</Key><Size>0</Size></Contents>
            <CommonPrefixes><Prefix>a/b c/</Prefix></CommonPrefixes><CommonPrefixes><Prefix>a/ü/</Prefix></CommonPrefixes>
            </ListBucketResult>
            """.utf8)))
        #expect(amazon.files == [.init(key: "a/Tom & Jerry <1>.zip", size: 12_345_678_901)])
        #expect(amazon.folders == ["a/b c/", "a/ü/"])
        #expect(amazon.next == "1x/+==")

        let google = try #require(BucketPage(Data("""
            <?xml version='1.0' encoding='UTF-8'?><ListBucketResult xmlns='http://doc.s3.amazonaws.com/2006-03-01'><Name>b</Name>\
            <Prefix></Prefix><KeyCount>1</KeyCount><IsTruncated>false</IsTruncated><Contents><Key>大学.pdf</Key><Generation>1</Generation>\
            <Size>7</Size></Contents></ListBucketResult>
            """.utf8)))
        #expect(google.files == [.init(key: "大学.pdf", size: 7)])
        #expect(google.next == nil)

        for other in ["", "<Error><Code>AccessDenied</Code></Error>", "<html><body>Hello</body></html>", "<ListBucketResult><Contents>"] {
            #expect(BucketPage(Data(other.utf8)) == nil)
        }
    }
}

/// The test server stands in for a bucket.
@MainActor @Suite struct BucketTests {
    /// Everything under /pub is a file there, whatever its name.
    private func pretend(_ it: Setup) {
        let address = it.link("pub/")
        it.sites.bucketLink = { link in
            guard link.path().hasPrefix("/pub") else { return nil }
            return BucketLink(service: .other(address), bucket: "a-bucket", key: String(link.path(percentEncoded: false).dropFirst(5)))
        }
    }

    /// The files behind a link, which has to be for a folder.
    private func fileList(behind path: String, _ it: Setup) async throws -> FileList {
        guard case .files(let list) = try await it.sites.lookUp(it.link(path)) else {
            Issue.record("It should be a folder")
            throw CancellationError()
        }
        return list
    }

    private func answer(files: [(String, Int)] = [], folders: [String] = [], next: String? = nil) -> TestServer.Page {
        .init("""
            <ListBucketResult><IsTruncated>\(next != nil)</IsTruncated>\(next.map { "<NextContinuationToken>\($0)</NextContinuationToken>" } ?? "")
            \(files.map { "<Contents><Key>\($0.0.replacing("&", with: "&amp;"))</Key><Size>\($0.1)</Size></Contents>" }.joined())
            \(folders.map { "<CommonPrefixes><Prefix>\($0)</Prefix></CommonPrefixes>" }.joined())</ListBucketResult>
            """, type: "application/xml")
    }

    private func address(_ prefix: String, isOneLevel: Bool = false, after next: String? = nil) -> String {
        "/pub/?list-type=2&max-keys=1000&prefix=\(prefix)" + (isOneLevel ? "&delimiter=%2F" : "") + (next.map { "&continuation-token=\($0)" } ?? "")
    }

    @Test func aFolderArrivesWithAllItsNames() async throws {
        try await withSetup { it in
            pretend(it)
            let size = it.server.file.count
            let pages = [address("my%20data%2F"): answer(files: [
                ("my data/", 0), ("my data/a b+c#d?e&f%g=ü.zip", size), ("my data/2026/01/x.zip", size), ("my data/2026/02/x.zip", size),
            ])]
            it.server.change { $0.pages = pages }
            it.list.add(it.link("pub/my data/"), to: it.folder)
            #expect(try await it.waitForEnd() == .hasFiles)
            let id = try it.download.id, list = try #require(it.list.fileLists[id])
            #expect(list.title == "a-bucket/my data")
            #expect(list.folder == "my data")
            #expect(list.files.map(\.path) == ["a b+c#d?e&f%g=ü.zip", "2026/01/x.zip", "2026/02/x.zip"])
            #expect(list.files.allSatisfy { $0.size == Int64(size) })
            #expect(list.folders.isEmpty && !list.hasMore)

            it.list.add(list.files, from: list, to: it.folder.appending(path: "my data", directoryHint: .isDirectory), for: id)
            try await wait(for: "all to finish") { it.list.downloads.allSatisfy(\.isFinished) }
            #expect(it.server.requests.contains { $0.path == "/pub/my%20data/a%20b%2Bc%23d%3Fe%26f%25g%3D%C3%BC.zip" })
            #expect(FileManager.default.subpaths(atPath: it.folder.path())?.sorted() == [
                "my data", "my data/2026", "my data/2026/01", "my data/2026/01/x.zip", "my data/2026/02", "my data/2026/02/x.zip",
                "my data/a b+c#d?e&f%g=ü.zip",
            ])
        }
    }

    @Test func opensABigBucketFolderByFolder() async throws {
        try await withSetup { it in
            pretend(it)
            let pages = [
                address(""): answer(files: [("2025/01/a.zip", 1)], next: "all"),
                address("", isOneLevel: true): answer(files: [("readme.txt", 5)], folders: ["2025/"], next: "1/+"),
                address("", isOneLevel: true, after: "1%2F%2B"): answer(files: [("zoo.txt", 6)], folders: ["2026/"]),
                address("2026%2F"): answer(files: [("2026/01/a.zip", 7), ("2026/b.zip", 8)]),
            ]
            it.server.change { $0.pages = pages }
            let list = try await fileList(behind: "pub/", it)
            #expect(list.title == "a-bucket" && list.folder == "a-bucket")
            #expect(list.files.map(\.path) == ["readme.txt", "zoo.txt"])
            #expect(list.folders.map(\.path) == ["2025", "2026"])
            #expect(!list.hasMore)

            // The names go on from where someone has begun, so that all files keep their place.
            let inside = try await it.sites.open(list.folders[1])
            #expect(inside.title == "a-bucket/2026")
            #expect(inside.files.map(\.path) == ["2026/01/a.zip", "2026/b.zip"])
            #expect(inside.files[0].link == it.link("pub/2026/01/a.zip"))
        }
    }

    /// Names can begin with a "/", or have two in a row.
    @Test func aFolderCanHaveNoName() async throws {
        try await withSetup { it in
            pretend(it)
            let pages = [
                address(""): answer(files: [("/data/a.zip", 1)], next: "all"),
                address("", isOneLevel: true): answer(folders: ["/", "b/"]),
                address("%2F"): answer(files: [("/data/a.zip", 1), ("/data//b.zip", 2)]),
            ]
            it.server.change { $0.pages = pages }
            let list = try await fileList(behind: "pub/", it)
            #expect(list.folders.map(\.path) == ["", "b"])
            let inside = try await it.sites.open(list.folders[0])
            #expect(inside.files.map(\.path) == ["data/a.zip", "data//b.zip"])
            #expect(inside.files.map { $0.link.path() } == ["/pub//data/a.zip", "/pub//data//b.zip"])
        }
    }

    @Test func stopsBeforeItGetsTooLong() async throws {
        try await withSetup { it in
            pretend(it)
            it.server.change { [page = answer(files: [("a.zip", 1)], next: "again")] in $0.pages["/pub/"] = page }
            let list = try await fileList(behind: "pub/", it)
            #expect(list.files.count == 10)
            #expect(list.hasMore)
        }
    }

    @Test func aFileStaysAFile() async throws {
        try await withSetup { it in
            pretend(it)
            it.list.add(it.link("pub/data"), to: it.folder)
            try await it.expectFile()
            #expect(!it.server.requests.contains { $0.path.contains("list-type") })
        }
    }

    /// Nobody can tell from "…/data" whether that is a file or a folder.
    @Test func looksForAFolderIfThereIsNoFile() async throws {
        try await withSetup { it in
            it.sites.bucketLink = { [address = it.link("nothing/")] in BucketLink(service: .other(address), bucket: "a-bucket", key: $0.lastPathComponent) }
            it.server.change { [page = answer(files: [("data/a.zip", 1)]), empty = answer()] in
                $0.pages["/nothing/?list-type=2&max-keys=1000&prefix=data%2F"] = page
                $0.pages["/nothing/?list-type=2&max-keys=1000&prefix=empty%2F"] = empty
            }
            let list = try await fileList(behind: "nothing/data", it)
            #expect(list.files.map(\.path) == ["a.zip"])
            await #expect(throws: LinkProblem.notFound) { _ = try await it.sites.lookUp(it.link("nothing/empty")) }
            await #expect(throws: LinkProblem.notFound) { _ = try await it.sites.lookUp(it.link("nothing/else")) }
        }
    }

    /// What comes after "index.html#" can be a folder, but also a place on that page.
    @Test func aPlaceOnAPageIsNoFolder() async throws {
        try await withSetup { it in
            it.sites.bucketLink = { [address = it.link("site/")] in
                BucketLink(service: .other(address), bucket: "a-bucket", key: ($0.fragment() ?? "") + "/")
            }
            it.server.change { [empty = answer(), list = answer(files: [("data/a.zip", 1)])] in
                $0.pages["/site/index.html"] = .init("<h1>Start</h1>", type: "text/html")
                $0.pages["/site/?list-type=2&max-keys=1000&prefix=start%2F"] = empty
                $0.pages["/site/?list-type=2&max-keys=1000&prefix=data%2F"] = list
            }
            func target(_ place: String) async throws -> LinkTarget {
                try await it.sites.lookUp(#require(URL(string: it.link("site/index.html").absoluteString + "#" + place)))
            }
            #expect(try await target("start") == .webPage)
            guard case .files(let list) = try await target("data") else {
                Issue.record("It should be a folder")
                return
            }
            #expect(list.files.map(\.path) == ["a.zip"])
        }
    }

    @Test func aBreakdownIsNoReasonToLookForAFolder() async throws {
        try await withSetup { it in
            pretend(it)
            it.server.change { $0.outage = "503 Service Unavailable" }
            await #expect(throws: LinkProblem.siteError(503)) { _ = try await it.sites.lookUp(it.link("pub/data")) }
            #expect(it.server.requests.count == 1)
        }
    }

    @Test func saysIfABucketKeepsItsFilesToItself() async throws {
        try await withSetup { it in
            pretend(it)
            it.server.change { $0.outage = "403 Forbidden" }
            it.list.add(it.link("pub/data/"), to: it.folder)
            let reason = try await it.waitForFailure()
            #expect(reason == LinkProblem.notListed.localizedDescription)
            // About a single file, there is nothing new to say. The page of the test server asks for a sign-in.
            let target = try await it.sites.lookUp(it.link("pub/data.zip"))
            #expect(target == .signIn)
        }
    }
}
