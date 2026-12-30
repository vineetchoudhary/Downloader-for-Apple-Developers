import SwiftUI

struct DownloaderApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Downloader for Mac", id: "main") {
            MainView()
                .environment(delegate.model)
        }
        .defaultSize(width: 980, height: 640)
        .commands { DownloadCommands(app: delegate.model, updater: delegate.updater) }

        MenuBarExtra(isInserted: showsMenuBarIcon) {
            MenuBarPanel()
                .environment(delegate.model)
        } label: {
            MenuBarIcon(progress: delegate.model.progress)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(delegate.model)
                .environment(delegate.updater)
                .environment(delegate.model.loginItem)
        }
    }

    /// Someone can also drag the icon out of the menu bar.
    private var showsMenuBarIcon: Binding<Bool> {
        let model = delegate.model
        return Binding { model.showsMenuBarIcon } set: { isWanted in
            if !isWanted, model.showsMenuBarIcon { model.preferences.menuBarIcon = .never }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    let updater = Updater()
    private var dockProgress: DockProgress?
    private var isAskingToQuit = false
    /// Whether someone has opened the app again while it was quitting.
    private var opensAgain = false

    override init() {
        super.init()
        AppModel.current = model
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        dockProgress = DockProgress(model.progress)
        if LoginItem.hasOpenedApp { NSApp.hide(nil) }
        NSApp.servicesProvider = self
        leaveDeletingToTexts()
        Task {
            await model.downloads.startEngine()
            model.didOpen()
            #if DEBUG
            // Runs the action for Shortcuts the way it is run from there: -testAction https://example.com/file.zip
            if let link = UserDefaults.standard.string(forKey: "testAction").flatMap(URL.init) {
                let action = DownloadLink()
                action.link = link
                _ = try? await action.perform()
            }
            #endif
        }
    }

    /// While someone types, ⌘⌫ deletes everything up to the beginning of the line. The menu would get the key first, and move the
    /// selected files to the Trash.
    private func leaveDeletingToTexts() {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.specialKey == .delete, event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
                  let text = (event.window ?? NSApp.keyWindow)?.firstResponder as? NSText
            else { return event }
            text.deleteToBeginningOfLine(nil)
            return nil
        }
    }

    /// For files with a link in them, from the Finder or dropped on the icon in the Dock.
    func application(_ app: NSApplication, open files: [URL]) { model.download(files) }

    /// The service for links in other apps. The Dock uses it, too, when someone drops one on the icon.
    @objc func downloadLinks(
        _ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        let links = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        if !model.download(links), !model.download(pasteboard.string(forType: .string) ?? "") {
            error.pointee = "There is no web link in this."
        }
    }

    /// Downloads carry on when the window is closed.
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        if isAskingToQuit { return .terminateCancel }
        if !isSessionEnding,
           let question = QuitQuestion(about: model.downloads.active, startsAgain: updater.isStartingAgain) {
            isAskingToQuit = true
            defer { isAskingToQuit = false }
            guard question.isAnsweredWithQuit() else {
                updater.isStartingAgain = false
                return .terminateCancel
            }
        }
        Start.noteQuitting()
        // If someone opens the app again now, macOS only tells this one, and doesn't start another.
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(openAgain), forEventClass: AEEventClass(kCoreEventClass), andEventID: AEEventID(kAEReopenApplication)
        )
        Task {
            await model.downloads.stopEngine()
            // After an update, the new version opens by itself.
            if opensAgain, !updater.isStartingAgain { Start.openAgain() }
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    @objc private func openAgain(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) { opensAgain = true }

    /// Whether the Mac shuts down or restarts, or someone logs out. That shouldn't have to wait for an answer.
    private var isSessionEnding: Bool {
        let reason = AEKeyword(0x7768_793F) // "why?", which only macOS itself sends along
        return NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword: reason) != nil
    }
}

private struct DownloadCommands: Commands {
    let app: AppModel
    let updater: Updater
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        // For a click on a notification, which has no window to begin with.
        let _ = app.openWindow = openWindow.main
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { updater.check() }
                .disabled(!updater.canCheck)
        }
        CommandGroup(after: .textEditing) {
            Button("Search") {
                // Whatever the window shows, its search field is in the toolbar, if it has one.
                NSApp.keyWindow?.toolbar?.items.compactMap { $0 as? NSSearchToolbarItem }.first?.beginSearchInteraction()
            }
            .keyboardShortcut("f")
        }
        SidebarCommands()
        CommandGroup(after: .sidebar) {
            SiteOrderPicker(app: app)
            Divider()
        }
        CommandMenu("Downloads") {
            SelectionCommands(chosen: app.chosen)
            Divider()
            Button("Pause All") { app.downloads.pauseAll() }
                .disabled(app.downloads.active.isEmpty)
            Button("Resume All") { app.downloads.resumeAll() }
                .disabled(!app.canResume)
            Button("Clear Finished") { app.downloads.removeFinished() }
                .disabled(!app.downloads.downloads.contains(where: \.isFinished))
            Divider()
            WhenDonePicker(app: app, isInMenu: true)
            Divider()
            Button("Open Downloads Folder") { app.openFolder() }
                .keyboardShortcut("l", modifiers: [.option, .command])
            Button("Check a File…") {
                guard let file = askForFileToCheck() else { return }
                openWindow.main()
                app.check = .init(file: file)
            }
        }
    }
}

/// What can be done with the selected downloads. In the menu bar, everything stays in its place.
private struct SelectionCommands: View {
    let chosen: Chosen

    var body: some View {
        Button("Open", action: chosen.open)
            .keyboardShortcut("o")
            .disabled(!chosen.canOpen)
        Button("Quick Look", action: chosen.preview)
            .keyboardShortcut("y")
            .disabled(!chosen.hasFiles)
        Button("Show in Finder", action: chosen.showInFinder)
            .keyboardShortcut("r", modifiers: [.shift, .command])
            .disabled(!chosen.hasFiles)
        Divider()
        Button("Pause", action: chosen.pause)
            .disabled(!chosen.canPause)
        Button("Resume", action: chosen.resume)
            .disabled(!chosen.canResume)
        Button("Try Again", action: chosen.tryAgain)
            .disabled(!chosen.canTryAgain)
        Button("Download Next", action: chosen.startNext)
            .disabled(!chosen.canStartNext)
        Button("Use New Link…", action: chosen.renew)
            .disabled(!chosen.canRenew)
        Divider()
        Button("Copy as curl Command", action: chosen.copyCommand)
            .disabled(!chosen.canCopyCommand)
        Button("Compare with Checksum…", action: chosen.check)
            .disabled(!chosen.canCheck)
        Divider()
        Button("Move to Trash", action: chosen.moveToTrash)
            .keyboardShortcut(.delete)
            .disabled(!chosen.hasFiles)
        Button(chosen.removeTitle, action: chosen.remove)
            .disabled(chosen.isEmpty)
    }
}
