import SwiftUI

@main
struct DownloaderApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Downloader for Mac", id: "main") {
            MainView()
                .environment(delegate.model)
        }
        .defaultSize(width: 980, height: 640)
        .commands { DownloadCommands(app: delegate.model, updater: delegate.updater) }

        Settings {
            SettingsView()
                .environment(delegate.model)
                .environment(delegate.updater)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    let updater = Updater()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await model.downloads.startEngine() }
    }

    /// Downloads carry on when the window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await model.downloads.stopEngine()
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

private struct DownloadCommands: Commands {
    let app: AppModel
    let updater: Updater

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { updater.check() }
                .disabled(!updater.canCheck)
        }
        SidebarCommands()
        CommandMenu("Downloads") {
            Button("Pause All") { app.downloads.pauseAll() }
                .disabled(app.downloads.active.isEmpty)
            Button("Resume All") { app.downloads.resumeAll() }
                .disabled(!app.canResume)
            Divider()
            Button("Open Downloads Folder") { app.openFolder() }
                .keyboardShortcut("l", modifiers: [.option, .command])
            Button("Clear Finished") { app.downloads.removeFinished() }
                .disabled(!app.downloads.downloads.contains(where: \.isFinished))
        }
    }
}
