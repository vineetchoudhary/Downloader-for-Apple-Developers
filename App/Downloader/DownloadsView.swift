import Downloads
import SwiftUI

/// The list of downloads, with the field for a new one above it.
struct DownloadsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(downloads) { download in
                    DownloadRow(download: download)
                    if download.id != downloads.last?.id { Divider().padding(.leading, 52) }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 18)
            .animation(.default, value: downloads.map(\.id))
        }
        .overlay { if downloads.isEmpty { emptyList } }
        .safeAreaBar(edge: .top, spacing: 0) {
            VStack(spacing: 12) {
                LinkField()
                engineProblem
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 14)
        }
        .navigationTitle(title)
        .navigationSubtitle(status)
        .toolbar {
            ToolbarItemGroup {
                if app.downloads.active.isEmpty && app.canResume {
                    Button("Resume All", systemImage: "play") { app.downloads.resumeAll() }
                } else {
                    Button("Pause All", systemImage: "pause") { app.downloads.pauseAll() }
                        .disabled(app.downloads.active.isEmpty)
                }
                Button("Open Downloads Folder", systemImage: "folder") { app.openFolder() }
            }
        }
    }

    private var downloads: [Download] {
        switch app.selection {
        case .active: app.downloads.active
        case .finished: app.downloads.downloads.filter(\.isFinished)
        default: app.downloads.downloads
        }
    }

    private var title: String {
        switch app.selection {
        case .active: "Active"
        case .finished: "Finished"
        default: "Downloads"
        }
    }

    private var status: String {
        let active = app.downloads.active
        if active.isEmpty { return "Nothing active" }
        let speed = app.downloads.bytesPerSecond
        return "\(active.count) active" + (speed > 0 ? "  ·  \(speedText(speed))" : "")
    }

    private var emptyList: some View {
        ContentUnavailableView {
            Label("No \(title == "Downloads" ? "" : title + " ")Downloads", systemImage: "arrow.down.circle")
        } description: {
            Text("Paste a link above, or choose a site to sign in and pick a file there.")
        }
    }

    @ViewBuilder private var engineProblem: some View {
        if case .failed(let reason) = app.downloads.engineState {
            HStack {
                Label(reason, systemImage: "exclamationmark.triangle.fill")
                Spacer()
                Button("Start Again") { Task { await app.downloads.startEngine() } }
            }
            .padding(10)
            .background(.orange.opacity(0.15), in: .rect(cornerRadius: 10))
        }
    }
}

/// Takes a link. Pasting one is enough to start it.
private struct LinkField: View {
    @Environment(AppModel.self) private var app
    @State private var text = ""
    @State private var problem: String?
    @State private var clipboard = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "link")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Link", text: $text, prompt: Text("Paste a link to download").foregroundStyle(.tertiary))
                    .textFieldStyle(.plain)
                    .labelsHidden()
                    .onSubmit { start(text, orSay: "That isn't a web link.") }
                button
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
            }
            .font(.title3)
            .padding(.leading, 18)
            .padding([.vertical, .trailing], 7)
            .background(.background, in: .capsule)
            .overlay(Capsule().strokeBorder(.quaternary))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
            if let problem {
                Text(problem)
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .padding(.leading, 18)
            }
        }
        .onChange(of: text) { old, new in
            problem = nil
            // Typing adds one letter at a time.
            if old.isEmpty, new.count > 1, app.download(new) { text = "" }
        }
    }

    @ViewBuilder private var button: some View {
        if text.isEmpty {
            // With an ordinary button, macOS would ask for permission to read the clipboard.
            PasteButton(payloadType: String.self) {
                start($0.joined(separator: "\n"), orSay: "There is no web link on the clipboard.")
            }
            .labelStyle(.titleOnly)
            // A new button checks the clipboard. This one wouldn't notice what was copied since.
            .id(clipboard)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                clipboard = NSPasteboard.general.changeCount
            }
        } else {
            Button("Download") { start(text, orSay: "That isn't a web link.") }
        }
    }

    private func start(_ text: String, orSay problem: String) {
        if app.download(text) {
            self.text = ""
            self.problem = nil
        } else {
            self.problem = problem
        }
    }
}
