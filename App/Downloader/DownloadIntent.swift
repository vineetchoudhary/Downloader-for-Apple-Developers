import AppIntents
import Foundation

/// The action for Shortcuts and Spotlight.
struct DownloadLink: AppIntent {
    static let title: LocalizedStringResource = "Download Link"
    static let description = IntentDescription("Downloads the file behind a link, even if the app's window is closed.")
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Link")
    var link: URL

    static var parameterSummary: some ParameterSummary { Summary("Download \(\.$link)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        // The action can open the app, and may be faster than that.
        for _ in 0..<50 where AppModel.current == nil { try await Task.sleep(for: .milliseconds(100)) }
        guard let app = AppModel.current else { throw Problem.notReady }
        // Without "https://", it only looks like a link.
        guard app.download([link]) || app.download(link.absoluteString) else { throw Problem.noWebLink }
        return .result(dialog: "The download has started.")
    }

    enum Problem: Error, CustomLocalizedStringResourceConvertible {
        case noWebLink, notReady

        var localizedStringResource: LocalizedStringResource {
            switch self {
            case .noWebLink: "That isn't a web link."
            case .notReady: "The app didn't open. Try again."
            }
        }
    }
}

struct DownloaderShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: DownloadLink(),
            phrases: ["Download a link with \(.applicationName)", "Download with \(.applicationName)"],
            shortTitle: "Download Link", systemImageName: "arrow.down.circle"
        )
    }
}
