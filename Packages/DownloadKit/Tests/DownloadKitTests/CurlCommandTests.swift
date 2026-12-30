import Foundation
import Testing
@testable import Sites

@Suite struct CurlCommandTests {
    private func command(named name: String, headers: [String: String] = [:]) throws -> String {
        let link = try #require(URL(string: "https://example.com/get?a=%0A'"))
        let file = RemoteFile(source: link, link: link, name: "", headers: headers)
        return CurlCommand(for: file, named: name, followsLink: headers.isEmpty).text
    }

    /// A site can put them into the name of a file. In some terminals, the rest of the name would run as a command.
    @Test func hasNoControlCharacters() throws {
        let text = try command(
            named: "a\u{3}touch surprise\r\n\u{1B}[201~\u{202E}.zip", headers: ["Cookie": "a=\u{3}1\n2", "Referer": "https://example.com/\u{7F}\t"]
        )
        #expect(!text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains))
        #expect(text.hasPrefix("curl -f -C - -o 'a-touch surprise---[201~-.zip' -H 'Cookie: a=12' -H 'Referer: https://example.com/' "))
    }

    @Test(arguments: [
        ("a b.zip", "a b.zip"), ("../../.zshrc", "-..-.zshrc"), (".zshrc", "zshrc"), ("a/b:c.zip", "a-b-c.zip"), ("", "Download"), (" .. ", "Download"),
    ])
    func theNameCanBeSaved(name: String, saved: String) throws {
        #expect(try command(named: name).contains(" -o '\(saved)' "))
    }

    @Test(arguments: [String(repeating: "é", count: 300) + ".zip", String(repeating: "a", count: 300), "a." + String(repeating: "b", count: 300)])
    func theNameIsNotTooLong(name: String) throws {
        let saved = try #require(command(named: name).split(separator: "'").dropFirst().first)
        #expect((200...255).contains(saved.utf8.count))
        #expect(saved.hasSuffix(".zip") == name.hasSuffix(".zip"))
    }
}
