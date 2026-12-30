import Foundation
import Testing
@testable import Sites

@Suite struct LinuxVersionTests {
    /// Above the list, someone can choose between them.
    @Test func knowsWhichSystemsAreInAList() throws {
        let link = try #require(URL(string: "https://example.com/a.iso"))
        let versions = ["Ubuntu", nil, "Debian", "Ubuntu", "Kali", "Debian"].map { family in
            SoftwareVersion(
                name: "", build: "", date: nil, stage: .final, neededMacOS: nil, isSigned: nil, family: family,
                file: FileList.File(path: "a.iso", link: link)
            )
        }
        #expect(versions.families == ["Ubuntu", "Debian", "Kali"])
        #expect([SoftwareVersion]().families.isEmpty)
    }

    private func hash(_ digit: Character) -> String { String(repeating: digit, count: 64) }

    // MARK: Ubuntu

    @Test func findsTheNewestUbuntu() {
        let list = """
            Dist: resolute
            Name: Resolute Raccoon
            Version: 26.04.1 LTS
            Date: Thu, 23 April 2026 00:26:04 UTC
            Supported: 1
            Description: This is the 26.04.1 LTS release

            Dist: stonking
            Name: Stonking Stingray
            Version: 26.10
            Date: Thu, 15 October 2026 00:26:10 UTC
            Supported: 1

            Dist: future
            Name: Not Yet
            Version: 27.04
            Supported: 0

            """
        #expect(newestUbuntu(in: list) == "26.10")
        #expect(newestUbuntu(in: String(list.prefix { $0 != "k" })) == "26.04")
        #expect(newestUbuntu(in: "<html>Sign in to the Wi-Fi</html>") == nil)
    }

    @Test func picksTheRightFilesOfUbuntu() {
        // The older ones stay in the list when a new one comes out.
        let longTerm = """
            \(hash("1")) *ubuntu-26.04-desktop-arm64.iso
            \(hash("2")) *ubuntu-26.04-live-server-arm64+largemem.iso
            \(hash("3")) *ubuntu-26.04-live-server-arm64.iso
            \(hash("4")) *ubuntu-26.04.10-desktop-arm64.iso
            \(hash("5")) *ubuntu-26.04.2-desktop-arm64.iso
            \(hash("6")) *ubuntu-26.04.10-live-server-arm64.iso
            \(hash("7")) *ubuntu-26.04.10-preinstalled-desktop-arm64+raspi.img.xz
            """
        let newest = "\(hash("a")) *ubuntu-26.10-desktop-arm64.iso\n\(hash("b")) *ubuntu-26.10-live-server-arm64.iso\n"
        let found = ubuntuInstallers(in: [("26.10", newest), ("26.04", longTerm)], longTerm: "26.04")
        #expect(found.map(\.name) == ["Ubuntu 26.10", "Ubuntu 26.04.10 LTS", "Ubuntu Server 26.10", "Ubuntu Server 26.04.10 LTS"])
        #expect(found.map(\.sha256) == ["a", "4", "b", "6"].map { hash($0) })
        #expect(found.map(\.remark) == [nil, nil, "Without a desktop", "Without a desktop"])
        #expect(found[1].link.absoluteString == "https://cdimage.ubuntu.com/ubuntu/releases/26.04/release/ubuntu-26.04.10-desktop-arm64.iso")
        // In a year such as 2028, the newest one also has updates for a long time.
        #expect(ubuntuInstallers(in: [("26.04", longTerm)], longTerm: "26.04").count == 2)
    }

    /// Nobody should count on updates that never come.
    @Test func callsNoneLongTermIfThatListIsUnreadable() {
        let list = "Dist: a\nVersion: 26.10\nSupported: 1\n\n", longTerm = "Dist: b\nVersion: 26.04.1 LTS\nSupported: 1\n\n"
        #expect(ubuntuSeries(all: list, longTerm: longTerm) == (["26.10", "26.04"], "26.04"))
        #expect(ubuntuSeries(all: list, longTerm: "<html>") == (["26.10"], nil))
        let found = ubuntuInstallers(in: [("26.10", "\(hash("a")) *ubuntu-26.10-desktop-arm64.iso")], longTerm: nil)
        #expect(found.map(\.name) == ["Ubuntu 26.10"])
    }

    // MARK: Debian

    @Test func picksTheFirstOfAllDebianDVDs() throws {
        let complete = [1, 10, 11, 2].map { "\(hash($0 == 1 ? "1" : "2"))  debian-13.8.0-arm64-DVD-\($0).iso" }.joined(separator: "\n")
        let found = debianInstallers(complete: complete, small: "\(hash("3"))  debian-13.8.0-arm64-netinst.iso\n")
        #expect(found.map(\.name) == ["Debian 13.8 DVD", "Debian 13.8 netinst"])
        #expect(found.map(\.sha256) == [hash("1"), hash("3")])
        #expect(found.map(\.link.absoluteString) == [
            "https://cdimage.debian.org/debian-cd/13.8.0/arm64/iso-dvd/debian-13.8.0-arm64-DVD-1.iso",
            "https://cdimage.debian.org/debian-cd/13.8.0/arm64/iso-cd/debian-13.8.0-arm64-netinst.iso",
        ])
        // One of the two is better than nothing.
        #expect(debianInstallers(complete: "", small: "\(hash("3"))  debian-13.8.0-arm64-netinst.iso").count == 1)
    }

    // MARK: Fedora

    @Test func readsTheTwoNewestFedoras() throws {
        func entry(_ version: String, _ kind: String, arch: String = "aarch64", file: String = "iso", host: String = "https://download.fedoraproject.org") -> [String: Any] {
            [
                "version": version, "arch": arch, "variant": kind, "subvariant": kind, "sha256": hash("f"), "size": "2987100160",
                "link": "\(host)/pub/fedora/linux/releases/\(version)/\(kind)/\(arch)/iso/Fedora-\(kind)-Live-\(version).\(arch).\(file)",
            ]
        }
        let answer = try JSONSerialization.data(withJSONObject: [
            entry("46 Beta", "Workstation"), entry("43", "Workstation"), entry("45", "KDE"), entry("45", "Workstation"),
            entry("45", "Workstation", arch: "x86_64"), entry("45", "Workstation", file: "raw.xz"), entry("45", "Server"),
            entry("44", "Workstation"), entry("44", "KDE", host: "https://example.com"), entry("44", "KDE", host: "http://download.fedoraproject.org"),
        ])
        let found = try fedoraVersions(in: answer)
        #expect(found.map(\.name) == ["Fedora Workstation 45", "Fedora KDE Plasma Desktop 45", "Fedora Workstation 44"])
        #expect(found.allSatisfy { $0.file.size == 2_987_100_160 && $0.file.sha256 == hash("f") && $0.family == "Fedora" })
        #expect(found[0].file.path == "Fedora-Workstation-Live-45.aarch64.iso")
        // One odd entry is no reason to do without all others.
        let odd = try JSONSerialization.data(withJSONObject: [["version": 46], entry("45", "KDE")])
        #expect(try fedoraVersions(in: odd).map(\.name) == ["Fedora KDE Plasma Desktop 45"])
        #expect(throws: (any Error).self) { try fedoraVersions(in: Data("<html>".utf8)) }
    }

    // MARK: Kali

    @Test(arguments: [("2026.4", "2026.4"), ("2025.1a", "2025.1a")])
    func findsKali(version: String, folder: String) throws {
        let list = """
            \(hash("1"))  kali-linux-\(version)-installer-amd64.iso
            \(hash("2"))  kali-linux-\(version)-installer-arm64.iso
            \(hash("3"))  kali-linux-\(version)-installer-arm64.iso.torrent
            \(hash("4"))  kali-linux-\(version)-installer-netinst-arm64.iso
            """
        let found = try #require(kaliInstaller(in: list))
        #expect(found.name == "Kali Linux \(version)" && found.sha256 == hash("2"))
        #expect(found.link.absoluteString == "https://cdimage.kali.org/kali-\(folder)/kali-linux-\(version)-installer-arm64.iso")
        #expect(kaliInstaller(in: "") == nil)
    }

    /// Whoever writes these lists must not be able to lead people elsewhere.
    @Test(arguments: ["../../evil/ubuntu-26.10-desktop-arm64.iso", "ubuntu-26.10-desktop-arm64.iso?x=1", "https://example.com/ubuntu-26.10-desktop-arm64.iso"])
    func takesOnlyPlainNames(name: String) {
        #expect(ubuntuInstallers(in: [("26.10", "\(hash("1")) *\(name)")], longTerm: nil).isEmpty)
    }

    // MARK: All of them

    private func version(_ family: String, _ name: String) -> SoftwareVersion {
        SoftwareVersion(
            name: name, build: "", date: nil, stage: .final, neededMacOS: nil, isSigned: nil, family: family,
            file: FileList.File(path: name, link: URL(string: "https://example.com/\(family)/\(name.replacing(" ", with: "-"))")!)
        )
    }

    @Test func keepsWhatIsKnownOfThoseThatDoNotAnswer() throws {
        let order = ["Ubuntu", "Debian", "Fedora"], down = URLError(.timedOut)
        let known = [version("Ubuntu", "Ubuntu 26.04"), version("Debian", "Debian 13.7")]
        let list = try combined(
            ["Ubuntu": .success([version("Ubuntu", "Ubuntu 26.10")]), "Debian": .failure(down), "Fedora": .failure(down)], in: order, known: known
        )
        #expect(list.versions.map(\.name) == ["Ubuntu 26.10", "Debian 13.7"])
        #expect(list.missing == ["Debian", "Fedora"])
        #expect(throws: URLError.self) {
            _ = try combined(["Ubuntu": .failure(down), "Debian": .failure(down), "Fedora": .failure(down)], in: order, known: known)
        }
    }
}
