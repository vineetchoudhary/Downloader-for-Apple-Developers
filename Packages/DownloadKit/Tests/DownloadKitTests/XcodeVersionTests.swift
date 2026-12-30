import Foundation
import Testing
@testable import Sites

@Suite struct XcodeVersionTests {
    /// Someone else keeps the list. Because of one entry like that, the app would have crashed whenever it opened the list.
    @Test func anEntryCanHaveNoName() throws {
        func entry(_ name: String, _ number: String) -> String {
            """
            {"name": "\(name)", "version": {"number": "\(number)", "build": "1", "release": {"release": true}},
             "links": {"download": {"url": "https://download.developer.apple.com/a/Xcode_\(number).xip"}}}
            """
        }
        let list = [entry("", "27.3"), entry("Xcode", "27.3"), entry(" (", "27.2"), entry("Xcode", "27.1")].joined(separator: ",")
        #expect(try xcodeVersions(in: Data("[\(list)]".utf8)).map(\.name) == ["Xcode 27.3", "27.2", "Xcode 27.1"])
    }
}
