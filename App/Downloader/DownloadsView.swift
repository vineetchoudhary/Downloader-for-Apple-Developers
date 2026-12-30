import Downloads
import QuickLook
import SwiftUI

/// The list of downloads, with the field for a new one above it.
struct DownloadsView: View {
    @Environment(AppModel.self) private var app
    /// Batches that show their files.
    @State private var open: Set<Download.Batch.ID> = []
    @State private var query = ""

    var body: some View {
        let effect = effect
        list
            .safeAreaBar(edge: .top, spacing: 0) {
                VStack(spacing: 12) {
                    LinkField()
                    engineProblem
                    if let suggestion = app.suggestion { SuggestionCard(suggestion: suggestion) }
                }
                .animation(.default, value: app.suggestion)
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 14)
            }
            .searchable(text: $query, prompt: "Search downloads")
            .navigationTitle(title)
            .navigationSubtitle(status)
            .toolbar(removing: effect == nil ? nil : .title)
            .toolbar {
                if let effect {
                    ToolbarItem(placement: .navigation) {
                        TitleWithBadge(title: title, status: status, widest: isWaiting ? status : status(at: 8_800_000), effect: effect, app: app)
                    }
                    .sharedBackgroundVisibility(.hidden)
                    // Its own title would keep the buttons on the other side.
                    ToolbarSpacer(.flexible)
                }
                ToolbarItemGroup {
                    if app.downloads.active.isEmpty && app.canResume {
                        Button("Resume All", systemImage: "play") { app.downloads.resumeAll() }
                            .help("Resume all downloads")
                    } else {
                        Button("Pause All", systemImage: "pause") { app.downloads.pauseAll() }
                            .disabled(app.downloads.active.isEmpty)
                            .help("Pause all downloads")
                    }
                    Button("Open Downloads Folder", systemImage: "folder") { app.openFolder() }
                        .help("Open the folder for downloads")
                }
            }
            .modifier(Questions())
    }

    /// A table with a single column. A `List` builds all rows that are selected, which takes 40 seconds for 5,000 files.
    private var list: some View {
        @Bindable var app = app
        let rows = rows
        return Table(of: Row.self, selection: $app.selected) {
            TableColumn("Downloads") { row in
                view(of: row)
                    .padding(.leading, row.isPart ? 52 : 0)
                    .draggable(containerItemID: row.id)
                    // Cells don't always get it from around the table.
                    .environment(app)
            }
        } rows: {
            ForEach(rows) { TableRow($0) }
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .tableColumnHeaders(.hidden)
        .animation(.default, value: rows.map(\.id))
        // What nobody can see any more should not be deleted, either.
        .onChange(of: rows.map(\.id)) { _, visible in
            let left = app.selected.intersection(visible)
            if left != app.selected { app.selected = left }
        }
        .contextMenu(forSelectionType: UUID.self) { rows in
            if !rows.isEmpty { ChosenMenu(chosen: Chosen(rows: rows, in: app)) }
        } primaryAction: {
            act(on: $0)
        }
        .dragContainer(for: DraggedFile.self, itemID: \.row) { rows in
            Chosen(rows: Set(rows), in: app).dragged.map { DraggedFile(row: rows.first ?? UUID(), file: $0) }
        }
        .dragContainerSelection(Array(app.selected))
        // The file stays where the list says it is.
        .dragConfiguration(DragConfiguration(allowMove: false))
        .onDeleteCommand { if !app.chosen.isEmpty { app.chosen.remove() } }
        .onKeyPress(.space) {
            guard app.chosen.hasFiles else { return .ignored }
            app.chosen.preview()
            return .handled
        }
        // Only when someone copies, because thousands of links take their time.
        .onCopyCommand(perform: app.selected.isEmpty ? nil : {
            [NSItemProvider(object: app.chosen.links.joined(separator: "\n") as NSString)]
        })
        .quickLookPreview($app.preview, in: app.previews)
        .overlay { if rows.isEmpty { emptyList } }
    }

    // MARK: Rows

    /// A row of its own for every file, so that each can be selected.
    private enum Row: Identifiable {
        case item(ListItem, isOpen: Bool = false)
        /// A file in the batch above it.
        case part(Download)

        var id: UUID {
            switch self {
            case .item(let item, _): item.id
            case .part(let download): download.id
            }
        }

        var isPart: Bool { if case .part = self { true } else { false } }
    }

    @ViewBuilder private func view(of row: Row) -> some View {
        switch row {
        case .item(.single(let download), _): DownloadRow(download: download)
        case .item(.batch(let batch, let downloads), let isOpen):
            BatchRow(batch: batch, downloads: downloads, isOpen: Binding { isOpen } set: {
                if $0 { open.insert(batch.id) } else { open.remove(batch.id) }
            })
        case .part(let download): DownloadRow(download: download, isPartOfBatch: true)
        }
    }

    private var rows: [Row] {
        ListItem.items(of: app.listed).flatMap { item -> [Row] in
            switch item {
            case .single(let download): return isWanted([download.name] + places(of: download)) ? [.item(item)] : []
            case .batch(let batch, let downloads):
                let isWhole = isWanted([batch.name] + (downloads.first.map(places) ?? []))
                let parts = isWhole ? downloads : downloads.filter { isWanted([$0.name]) }
                if parts.isEmpty { return [] }
                // What was found inside has to be visible.
                let isOpen = open.contains(batch.id) || !isWhole
                return [.item(item, isOpen: isOpen)] + (isOpen ? parts.map(Row.part) : [])
            }
        }
    }

    /// Whether the search is for one of these.
    private func isWanted(_ texts: [String]) -> Bool {
        query.isEmpty || texts.contains { $0.localizedStandardContains(query) }
    }

    /// Where a download is from.
    private func places(of download: Download) -> [String] { [app.source(of: download), download.link.shortHost] }

    /// For a double-click, or the Return key.
    private func act(on rows: Set<UUID>) {
        let chosen = Chosen(rows: rows, in: app)
        if chosen.hasFiles {
            if chosen.canOpen { chosen.open() }
        } else if chosen.downloads.count == 1 {
            switch chosen.downloads[0].state {
            case .needsSignIn, .needsChoice: app.openPage(for: chosen.downloads[0])
            case .hasFiles: app.chooseFiles(for: chosen.downloads[0])
            default: break
            }
        }
    }

    // MARK: Texts

    private var title: String {
        switch app.selection {
        case .active: "Active"
        case .finished: "Finished"
        default: "Downloads"
        }
    }

    private var status: String {
        if app.downloads.active.isEmpty { return "Nothing active" }
        return isWaiting ? startText(app.downloads.quietUntil) : status(at: app.downloads.bytesPerSecond)
    }

    private func status(at speed: Int64) -> String {
        "\(app.downloads.active.count) active" + (speed > 0 ? "  ·  \(speedText(speed))" : "")
    }

    /// Whether nothing goes on before the schedule lets it.
    private var isWaiting: Bool { app.downloads.active.allSatisfy { $0.state == .scheduled } }

    /// How the schedule holds back what is in the list. Nil at other times, and if there is nothing to hold back.
    private var effect: QuietHours.Effect? {
        let effect = app.downloads.quietEffect, active = app.downloads.active
        // Someone can start all of them in spite of a pause.
        return (effect == .pause ? active.contains { $0.state == .scheduled } : !active.isEmpty) ? effect : nil
    }

    @ViewBuilder private var emptyList: some View {
        if query.isEmpty {
            ContentUnavailableView {
                Label("No \(title == "Downloads" ? "" : title + " ")Downloads", systemImage: "arrow.down.circle")
            } description: {
                Text("Paste a link above, or choose a site to sign in and pick a file there.")
            }
        } else {
            ContentUnavailableView.search(text: query)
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

/// Takes the place of the window's title while the schedule holds downloads back. macOS doesn't leave room for a badge in its own.
private struct TitleWithBadge: View {
    let title, status: String
    /// The status with a speed that takes up as much room as most others. So the badge stays in its place when the speed changes.
    let widest: String
    let effect: QuietHours.Effect
    let app: AppModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.appearsActive) private var isWindowActive
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // Both lines are where macOS puts its own, and in the same colors. On white, its title is a little lighter than other text.
        VStack(alignment: .leading, spacing: -2.5) {
            Text(title)
                .font(.headline)
                .foregroundStyle(isWindowActive ? .primary : .tertiary)
                .opacity(isWindowActive && colorScheme == .light ? 0.82 : 1)
            HStack(spacing: 8) {
                ZStack(alignment: .leading) {
                    Text(widest).hidden()
                    Text(status)
                }
                .font(.subheadline)
                .foregroundStyle(isWindowActive ? .secondary : .tertiary)
                .monospacedDigit()
                // It is higher than the text, and that must not move the title.
                badge.padding(.vertical, -4)
            }
        }
        .fixedSize()
        .padding(.leading, 16)
    }

    private var badge: some View {
        // Downloads that wait are gray in the list, too.
        let color = isWindowActive && limit != nil ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)
        return Button {
            app.settingsTopic = .schedule
            openSettings()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: limit == nil ? "pause.fill" : "tortoise.fill")
                Text(limit ?? paused)
            }
            .font(.caption.bold())
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: .capsule)
            // In a toolbar, VoiceOver only knows what is in here.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(limit.map { "Speed limit: \($0)" } ?? "\(paused) by your schedule")
        }
        .buttonStyle(.plain)
        .help("Your schedule \(limit.map { "limits all downloads together to \($0)" } ?? "pauses downloads")\(end). Click to change it.")
    }

    /// Nil if downloads wait instead.
    private var limit: String? {
        guard case .slowDown(let bytesPerSecond) = effect else { return nil }
        return "\((Double(bytesPerSecond) / 1_000_000).formatted()) MB/s"
    }

    /// Someone can start single downloads in spite of the schedule. Then it says how many others wait.
    private var paused: String {
        let active = app.downloads.active, waiting = active.count { $0.state == .scheduled }
        return waiting == active.count ? "Paused" : "\(waiting.formatted()) paused"
    }

    private var end: String {
        app.downloads.quietUntil.map { " until \($0.formatted(date: .omitted, time: .shortened))" } ?? ""
    }
}

/// What the app asks or says about the downloads that someone wants to do something with.
private struct Questions: ViewModifier {
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content
            .confirmationDialog(app.question?.title ?? "", isPresented: isSet(\.question), presenting: app.question) { question in
                Button(question.action, role: .destructive) { app.downloads.remove(question.downloads) }
                Button("Keep Downloading", role: .cancel) {}
            } message: { question in
                Text(question.explanation)
            }
            .alert("“\(app.missing?.name ?? "")” isn't where it was saved.", isPresented: isSet(\.missing), presenting: app.missing) { missing in
                Button("OK") {}
                if missing.disk == nil, !missing.downloads.isEmpty {
                    Button("Download Again") { app.downloads.downloadAgain(missing.downloads) }
                }
            } message: { missing in
                if let disk = missing.disk {
                    Text("The disk “\(disk)” isn't connected.")
                } else {
                    Text("It was moved, renamed or deleted." + (missing.contents.map { " “\($0)”, which was in it, is still there." } ?? ""))
                }
            }
            .alert(app.notice?.title ?? "", isPresented: isSet(\.notice), presenting: app.notice) { _ in
            } message: { notice in
                Text(notice.text)
            }
            .confirmationDialog("This command contains your sign-in.", isPresented: isSet(\.command), presenting: app.command) { command in
                Button("Copy Command") { app.copy(command) }
            } message: { _ in
                Text("Don't send it to anyone. Whoever has it can use your account until the sign-in runs out.")
            }
    }

    private func isSet<Value>(_ value: ReferenceWritableKeyPath<AppModel, Value?>) -> Binding<Bool> {
        Binding { app[keyPath: value] != nil } set: { if !$0 { app[keyPath: value] = nil } }
    }
}

/// A file on its way to another app. A row can stand for several.
private struct DraggedFile: Transferable {
    let row: UUID
    let file: URL

    static var transferRepresentation: some TransferRepresentation { ProxyRepresentation(exporting: \.file) }
}
