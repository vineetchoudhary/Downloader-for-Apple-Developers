import Downloads
import Sites
import SwiftUI

struct SettingsView: View {
    private enum Topic { case general, folders, schedule, engine }
    @State private var topic = Topic.general

    var body: some View {
        TabView(selection: $topic) {
            Tab("General", systemImage: "gearshape", value: .general) { GeneralSettings() }
            Tab("Folders", systemImage: "folder", value: .folders) { FolderSettings() }
            Tab("Schedule", systemImage: "clock", value: .schedule) { ScheduleSettings() }
            Tab("aria2", systemImage: "slider.horizontal.3", value: .engine) { EngineSettings() }
        }
        .frame(width: 480)
        // The next time, the window opens with the first one again.
        .onDisappear { topic = .general }
    }
}

/// Lets the window follow the size of what it shows, up to the size of the screen. After that, it scrolls.
private struct Page: ViewModifier {
    func body(content: Content) -> some View {
        ScrollView {
            content
                .formStyle(.grouped)
                .fixedSize(horizontal: false, vertical: true)
        }
        .scrollBounceBehavior(.basedOnSize)
        // Leaves room for the title and the tabs.
        .frame(maxHeight: (NSScreen.main?.visibleFrame.height ?? 800) - 100)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var app
    @Environment(Updater.self) private var updater
    @Environment(LoginItem.self) private var loginItem

    var body: some View {
        @Bindable var app = app
        @Bindable var updater = updater
        Form {
            Section {
                LabeledContent("Save files in") {
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: folder))
                            .resizable()
                            .frame(width: 16, height: 16)
                            .accessibilityHidden(true)
                        Text(FileManager.default.displayName(atPath: folder))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("Choose…", action: chooseFolder)
                    }
                    .help(folder)
                }
                Toggle("Keep the Mac awake while downloading", isOn: $app.preferences.keepsMacAwake)
                Toggle("Tell me when a download is done or needs me", isOn: $app.preferences.notifies)
                    .help("As a notification, while the app is in the background")
                Toggle("Try failed downloads again", isOn: $app.preferences.triesAgain)
                    .help("After 1, 5 and 15 minutes, and then every half hour, for about four hours")
                Toggle("Unpack Xcode", isOn: $app.preferences.unpacksXcode)
                    .help("Only after a check of Apple's signature")
                Toggle("Unpack archives", isOn: $app.preferences.unpacksArchives)
                    .help("ZIP, 7z and tar files. The archive then goes to the Trash. Files that you choose together stay as they are.")
            }
            Section {
                NumberRow(title: "Downloads at once", value: $app.preferences.downloadsAtOnce, range: 1...20)
                NumberRow(title: "Connections per file", value: $app.preferences.connectionsPerFile, range: 1...16)
                Toggle("Limit the speed", isOn: $app.preferences.limitsSpeed)
                if app.preferences.limitsSpeed {
                    LabeledContent("All downloads together") {
                        TextField("Speed limit in MB/s", value: $app.preferences.speedLimit, format: .number)
                            .labelsHidden()
                            .frame(width: 70)
                        Text("MB/s")
                    }
                }
            } header: {
                Text("Speed")
            } footer: {
                Text("More connections help when a site limits each one. A download that is already running keeps its connections until you pause and resume it.")
                    .foregroundStyle(.secondary)
            }
            Section("This App") {
                Toggle("Open at login", isOn: Binding { loginItem.isOn } set: { loginItem.set($0) })
                    .help("In the background, without its window")
                if loginItem.needsApproval {
                    LabeledContent("macOS has to allow this first.") {
                        Button("Open System Settings", action: LoginItem.openSystemSettings)
                    }
                } else if let problem = loginItem.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                Picker("Icon in the menu bar", selection: $app.preferences.menuBarIcon) {
                    Text("Always").tag(Preferences.MenuBarIcon.always)
                    Text("While Downloading").tag(Preferences.MenuBarIcon.whileDownloading)
                    Text("Never").tag(Preferences.MenuBarIcon.never)
                }
                Toggle("Look for new versions", isOn: $updater.checksAutomatically)
                    .help("Once a day, on the project's GitHub page")
                Toggle("Suggest settings that could help", isOn: Binding { app.preferences.suggests } set: {
                    app.preferences.suggests = $0
                    // That is the way back to those that someone didn't want to see again.
                    if $0 { app.preferences.answers = Suggestion.Answers() }
                })
                .help("At most one a day, above the list of downloads. To hear about all of them again, turn this off and on.")
            }
        }
        .modifier(Page())
        // Someone may have changed it in System Settings.
        .onAppear(perform: loginItem.update)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in loginItem.update() }
    }

    private var folder: String { app.preferences.downloadFolder.path(percentEncoded: false) }

    private func chooseFolder() {
        if let folder = askForFolder(startingAt: app.preferences.downloadFolder, message: "Choose where to save new downloads.") {
            app.preferences.downloadFolder = folder
        }
    }
}

func askForFolder(startingAt folder: URL, message: String) -> URL? {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = true
    panel.directoryURL = folder
    panel.prompt = "Choose"
    panel.message = message
    return panel.runModal() == .OK ? panel.url : nil
}

/// Where the files of each site go, and those of each kind.
private struct FolderSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                ForEach(app.sitesInOrder) { site in
                    LabeledContent {
                        SiteFolderMenu(site: site, folder: $app.preferences.siteFolders[site.id.uuidString])
                    } label: {
                        Label {
                            Text(site.name)
                        } icon: {
                            // The symbols aren't equally wide.
                            Image(systemName: site.symbol).frame(width: 24)
                        }
                    }
                }
            } header: {
                Text("Files from a site")
            } footer: {
                Text("This applies to new downloads. Files from other links go to the folder under General.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Sort them by type", isOn: $app.preferences.sortsByKind)
                if app.preferences.sortsByKind {
                    ForEach(FileKind.allCases, id: \.self) { kind in
                        LabeledContent {
                            KindFolderMenu(kind: kind, folder: $app.preferences.kindFolders[kind.rawValue])
                        } label: {
                            Label {
                                Text(kind.title)
                            } icon: {
                                Image(systemName: kind.symbol).frame(width: 24)
                            }
                        }
                    }
                }
            } header: {
                Text("All other files")
            } footer: {
                Text(app.preferences.sortsByKind
                    ? "Files that you choose together, such as those of a model, stay together."
                    : "For example, archives go to a folder called Archives, and videos to one called Videos.")
                    .foregroundStyle(.secondary)
            }
        }
        .modifier(Page())
    }
}

/// Shows where the files of a kind go, and changes that.
private struct KindFolderMenu: View {
    let kind: FileKind
    /// Nil for the usual one, and empty if they aren't sorted.
    @Binding var folder: String?
    @Environment(AppModel.self) private var app

    var body: some View {
        let place = app.preferences.folder(for: kind)
        Menu(title) {
            Button("“\(kind.folderName)” in \(FileManager.default.displayName(atPath: usualFolder.path(percentEncoded: false)))") { folder = nil }
            Button("Same as Other Downloads") { folder = "" }
            Button("Choose…") {
                let start = place.flatMap { $0.exists ? $0 : nil } ?? usualFolder
                let chosen = askForFolder(startingAt: start, message: "Choose where to save \(kind.folderName.lowercased()).")
                if let chosen { folder = chosen.path(percentEncoded: false) }
            }
        }
        .fixedSize()
        .help((place ?? usualFolder).path(percentEncoded: false))
    }

    private var usualFolder: URL { app.preferences.downloadFolder }

    private var title: String {
        switch folder {
        case nil: kind.folderName
        case ""?: "Same as Other Downloads"
        case let path?: FileManager.default.displayName(atPath: path)
        }
    }
}

extension FileKind {
    fileprivate var title: LocalizedStringKey {
        switch self {
        case .installer: "Installers and disk images"
        case .archive: "Archives"
        case .video: "Videos"
        case .audio: "Music"
        case .picture: "Pictures"
        case .document: "Documents"
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .installer: "opticaldiscdrive"
        case .archive: "zipper.page"
        case .video: "film"
        case .audio: "music.note"
        case .picture: "photo"
        case .document: "text.document"
        }
    }
}

/// Hours in which downloads wait, or take it slowly, and what comes after the last one.
private struct ScheduleSettings: View {
    @Environment(AppModel.self) private var app
    /// The names of all shortcuts on this Mac. Nil until they are known.
    @State private var shortcuts: [String]?

    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                Toggle("Hold back at certain hours", isOn: $app.preferences.hasQuietHours)
                if app.preferences.hasQuietHours {
                    DatePicker("From", selection: time($app.preferences.quietStart), displayedComponents: .hourAndMinute)
                    DatePicker("To", selection: time($app.preferences.quietEnd), displayedComponents: .hourAndMinute)
                    Picker("On", selection: $app.preferences.quietOnlyOnWeekdays) {
                        Text("Every Day").tag(false)
                        Text("Weekdays").tag(true)
                    }
                    Picker("Then", selection: $app.preferences.quietPauses) {
                        Text("Limit the Speed").tag(false)
                        Text("Pause All Downloads").tag(true)
                    }
                    if !app.preferences.quietPauses {
                        LabeledContent("All downloads together") {
                            TextField("Speed limit in MB/s", value: $app.preferences.quietSpeed, format: .number)
                                .labelsHidden()
                                .frame(width: 70)
                            Text("MB/s")
                        }
                    }
                }
            } footer: {
                Text(explanation).foregroundStyle(.secondary)
            }
            Section {
                WhenDonePicker(app: app)
                if app.preferences.whenDone == .runShortcut, let shortcuts, !shortcuts.isEmpty {
                    Picker("Shortcut", selection: $app.preferences.shortcut) {
                        if !shortcuts.contains(app.preferences.shortcut) {
                            Text(app.preferences.shortcut.isEmpty ? "None" : "\(app.preferences.shortcut) (missing)").tag(app.preferences.shortcut)
                        }
                        ForEach(shortcuts, id: \.self) { Text($0).tag($0) }
                    }
                }
            } footer: {
                Text(ending).foregroundStyle(.secondary)
            }
        }
        .modifier(Page())
        .task { shortcuts = await Finisher.shortcuts() }
    }

    private var ending: String {
        switch app.preferences.whenDone {
        case .nothing: "For example, put the Mac to sleep after a night of downloading."
        case .sleep, .shutDown: "This happens once. After that, it's back to Do Nothing. If you are there, you have a minute to cancel it."
        case .runShortcut where shortcuts?.isEmpty == true: "There are no shortcuts on this Mac yet. You can make one in the Shortcuts app."
        case .runShortcut: "This happens every time."
        }
    }

    private var explanation: String {
        let preferences = app.preferences
        if !preferences.hasQuietHours { return "For example, slow down during working hours, or download only at night." }
        if preferences.quietStart == preferences.quietEnd { return "Both times are the same, so nothing changes." }
        return preferences.quietPauses
            ? "Downloads wait until these hours are over, and then start by themselves. The app has to be open, and the Mac awake."
            : "Outside these hours, only the limit under General applies."
    }

    /// The time of day, as the control wants it.
    private func time(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: .now) ?? .now
        } set: {
            let time = Calendar.current.dateComponents([.hour, .minute], from: $0)
            minutes.wrappedValue = (time.hour ?? 0) * 60 + (time.minute ?? 0)
        }
    }
}

private struct NumberRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        LabeledContent(title) {
            Text(value.formatted())
                .monospacedDigit()
            Stepper(title, value: $value, in: range)
                .labelsHidden()
        }
    }
}

/// For everything that aria2 can do and the app has no control for.
private struct EngineSettings: View {
    @Environment(AppModel.self) private var app
    @State private var text = ""

    var body: some View {
        Form {
            Section {
                TextEditor(text: $text)
                    .font(.body.monospaced())
                    .frame(height: 140)
                    .accessibilityLabel("More aria2 options")
            } header: {
                Text("More aria2 options")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    status
                    Text(verbatim: "Write one option per line, such as timeout=120 or all-proxy=http://proxy.example.com:8080. They apply to downloads that start or resume from now on, and win over the settings under General. They are saved as plain text, so leave out passwords.")
                        .foregroundStyle(.secondary)
                    Link("All options in aria2's manual", destination: Self.manual)
                }
                .multilineTextAlignment(.leading)
            }
        }
        .modifier(Page())
        .onAppear { text = app.preferences.aria2Options }
        .onDisappear { app.preferences.aria2Options = text }
        .task(id: text) {
            // Half an option isn't worth a warning.
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { app.preferences.aria2Options = text }
        }
    }

    @ViewBuilder private var status: some View {
        if text != app.preferences.aria2Options {
            Label("Checking…", systemImage: "ellipsis.circle")
                .foregroundStyle(.secondary)
        } else if let problem = app.downloads.optionsProblem {
            Label(problem + " None of these options are used until that is fixed.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        } else if !text.isEmpty, case .ready(let version) = app.downloads.engineState {
            Label("aria2 \(version) accepts these options.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        }
    }

    private static let manual = URL(string: "https://aria2.github.io/manual/en/html/aria2c.html#http-ftp-sftp-options")!
}
