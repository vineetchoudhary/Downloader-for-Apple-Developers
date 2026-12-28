import Sites
import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            Tab("General", systemImage: "gearshape") { GeneralSettings() }
            Tab("Sites", systemImage: "globe") { SiteSettings() }
            Tab("Schedule", systemImage: "clock") { ScheduleSettings() }
            Tab("aria2", systemImage: "slider.horizontal.3") { EngineSettings() }
        }
        .frame(width: 480)
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var app
    @Environment(Updater.self) private var updater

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
                Toggle("Look for new versions of this app", isOn: $updater.checksAutomatically)
                    .help("Once a day, on the project's GitHub page")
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
        }
        .formStyle(.grouped)
        // Lets the window follow the size of what it shows.
        .fixedSize(horizontal: false, vertical: true)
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

/// Where the files of each site go.
private struct SiteSettings: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        Form {
            Section {
                ForEach(app.sites.inSidebar) { site in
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
                Text("Save files from")
            } footer: {
                Text("This applies to new downloads. Files from other links go to the folder under General.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Hours in which downloads wait, or take it slowly.
private struct ScheduleSettings: View {
    @Environment(AppModel.self) private var app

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
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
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
        .formStyle(.grouped)
        // Lets the window follow the size of what it shows.
        .fixedSize(horizontal: false, vertical: true)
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
