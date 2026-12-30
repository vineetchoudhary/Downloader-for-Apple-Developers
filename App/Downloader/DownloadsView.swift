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
            .toolbar {
                ToolbarItemGroup {
                    if app.downloads.active.isEmpty && app.canResume {
                        Button("Resume All", systemImage: "play") { app.downloads.resumeAll() }
                            .help("Resume all downloads")
                    } else {
                        Button("Pause All", systemImage: "pause") { app.pauseAll() }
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
        let active = app.downloads.active
        if active.isEmpty { return "Nothing active" }
        if active.allSatisfy({ $0.state == .scheduled }) { return startText(app.downloads.quietUntil) }
        let speed = app.downloads.bytesPerSecond
        return "\(active.count) active" + (speed > 0 ? "  ·  \(speedText(speed))" : "")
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
