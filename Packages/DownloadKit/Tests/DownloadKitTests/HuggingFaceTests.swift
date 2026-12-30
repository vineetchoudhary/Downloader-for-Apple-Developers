import Foundation
import Testing
import TestServer
@testable import Downloads
@testable import Sites

@MainActor @Suite struct HuggingFaceTests {
    /// A browser shows the address of the page about a file. Only the link to the file itself knows the checksum.
    @Test func asksTheFileForItsChecksumAndNotThePage() async throws {
        try await withSetup(collections: .models) { it in
            it.list.add(it.link("owner/a-model/blob/main/model.safetensors"), to: it.folder)
            try await it.expectFile()
            #expect(it.server.requests.filter { $0.method == "HEAD" }.map(\.path) == ["/owner/a-model/resolve/main/model.safetensors"])
        }
    }

    /// The old name of a model leads to the new one, and only there is the checksum.
    @Test func findsTheChecksumOfAModelThatHasMoved() async throws {
        try await withSetup { it in
            let sum = sha256Text(of: it.server.file)
            it.server.change { $0.checksum = sum }
            it.list.add(it.link("moved"), to: it.folder)
            try await it.expectFile(isVerified: true)
        }
    }

    /// The file is in a new place each time, and that one is only good for a while.
    @Test func theCommandHasTheLinkThatLasts() async throws {
        try await withSetup(collections: .models) { it in
            let command = try await it.sites.curlCommand(for: it.link("owner/a-model/blob/main/a.bin"), named: "a.bin", as: it.site)
            #expect(command.text == "curl -fL -C - -o 'a.bin' '\(it.link("owner/a-model/resolve/main/a.bin").absoluteString)'")
        }
    }
}
