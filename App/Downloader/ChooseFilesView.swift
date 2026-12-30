import Downloads
import Sites
import SwiftUI

/// Lets someone pick from the files behind a link, such as those of a model or a release.
struct ChooseFilesView: View {
    let choice: AppModel.Choice
    @Environment(AppModel.self) private var app
    @State private var chosen: Set<URL> = []
    @State private var query = ""
    @State private var usesFolder = true
    /// Files that an earlier download brought already.
    @State private var present: Set<URL> = []
    /// The open folder, after those that it is in. Only big lists have folders to open.
    @State private var path: [FileList.Folder] = []
    /// What is in the folders that were open so far.
    @State private var opened: [(folder: FileList.Folder.ID, list: FileList)] = []
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    if hasFolders {
                        Button("Back", systemImage: "chevron.backward") { path.removeLast() }
                            .labelStyle(.iconOnly)
                            .controlSize(.large)
                            .keyboardShortcut("[")
                            .disabled(path.isEmpty)
                            .help("Go back to the folder above")
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.headline)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(hasFolders ? title : "")
                        Text(contents)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                if hasFolders || choice.list.files.count > 8 {
                    TextField("Search", text: $query, prompt: Text("Search"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        // It would take some of the room while another folder opens.
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20)
            Divider()
            List {
                ForEach(shownFolders) { row(for: $0) }
                ForEach(shown) { row(for: $0) }
            }
            // Without a new identity, a folder would open as far down as the last one was scrolled.
            .id(path.last?.id)
            .overlay { status }
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                if let folder = choice.list.safeFolder {
                    Toggle("Keep them together in the folder “\(folder)”", isOn: $usesFolder)
                }
                HStack {
                    Button(isEverythingChosen ? "Select None" : "Select All") {
                        let links = shown.map(\.link).filter { !present.contains($0) }
                        if isEverythingChosen { chosen.subtract(links) } else { chosen.formUnion(links) }
                    }
                    .disabled(hasFolders && shown.isEmpty)
                    Text(summary)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    Button("Cancel", role: .cancel) { app.cancel(choice) }
                        .keyboardShortcut(.cancelAction)
                    Button("Download") {
                        app.add(files.filter { chosen.contains($0.link) }, from: choice, in: folder, isOwnFolder: ownFolder != nil)
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen.isEmpty)
                }
            }
            .padding(20)
        }
        .frame(width: 580, height: hasFolders ? 560 : min(560, 250 + Double(choice.list.files.count) * 30))
        .onExitCommand { app.cancel(choice) }
        // Each folder that someone opens brings more files.
        .task(id: [folder.absoluteString, String(opened.count)]) { await lookForFiles() }
        // Going back or on ends this by itself.
        .task(id: path.last?.id) {
            query = ""
            await open()
        }
    }

    // MARK: Folders

    private var hasFolders: Bool { !choice.list.folders.isEmpty }

    /// The open folder. Nil until its files are here.
    private var list: FileList? {
        guard let folder = path.last else { return choice.list }
        return opened.first { $0.folder == folder.id }?.list
    }

    /// All that someone can have ticked so far, in any folder.
    private var files: [FileList.File] { choice.list.files + opened.flatMap(\.list.files) }

    private var title: String { ([choice.list.title] + (path.last.map { [$0.path] } ?? [])).joined(separator: "/") }

    /// How much is in the open folder.
    private var contents: String {
        guard let list else { return problem == nil ? "Opening…" : "Not available" }
        let folders = list.folders.count
        return [
            choice.list.version,
            folders == 0 ? nil : folders == 1 ? "1 folder" : "\(folders.formatted()) folders",
            folders > 0 && list.files.isEmpty ? nil : filesText(list.files.count),
            list.hasMore ? "The rest doesn't fit here" : nil,
        ].compactMap(\.self).joined(separator: "  ·  ")
    }

    private func open() async {
        problem = nil
        guard let folder = path.last, list == nil else { return }
        do {
            let list = try await app.sites.open(folder)
            opened.append((folder.id, list))
            AccessibilityNotification.Announcement(contents).post()
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }

    @ViewBuilder private var status: some View {
        if let list {
            if !query.isEmpty || !hasFolders {
                if shown.isEmpty, shownFolders.isEmpty { ContentUnavailableView.search(text: query) }
            } else if list.files.isEmpty, list.folders.isEmpty {
                ContentUnavailableView("This Folder Is Empty", systemImage: "folder")
            }
        } else {
            ListStatus(isLoading: problem == nil, problem: problem, query: nil) { await open() }
        }
    }

    private func row(for folder: FileList.Folder) -> some View {
        Button { path.append(folder) } label: {
            HStack {
                Image(systemName: "folder.fill")
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text(name(of: folder.path))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Image(systemName: "chevron.forward")
                    .font(.callout.bold())
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(folder.path)
        .accessibilityHint("Opens this folder")
    }

    /// Without the open folder, which is in the title. In cloud storage, a folder can also have no name at all.
    private func name(of path: String) -> String {
        let open = self.path.last?.path ?? ""
        let name = open.isEmpty ? path : String(path.dropFirst(open.count + 1))
        return name.isEmpty ? "/" : name
    }

    // MARK: Files

    @ViewBuilder private func row(for file: FileList.File) -> some View {
        let isHere = present.contains(file.link)
        HStack {
            Toggle(isOn: Binding { isHere || chosen.contains(file.link) } set: {
                if $0 { chosen.insert(file.link) } else { chosen.remove(file.link) }
            }) {
                Text(name(of: file.path))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .toggleStyle(.checkbox)
            .disabled(isHere)
            Spacer()
            Text(isHere ? "Already here" : file.size.map(sizeText) ?? "")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .help(file.path)
    }

    private var shown: [FileList.File] {
        let files = list?.files ?? []
        return query.isEmpty ? files : files.filter { name(of: $0.path).localizedStandardContains(query) }
    }

    private var shownFolders: [FileList.Folder] {
        let folders = list?.folders ?? []
        return query.isEmpty ? folders : folders.filter { name(of: $0.path).localizedStandardContains(query) }
    }

    private var isEverythingChosen: Bool {
        let open = shown.map(\.link).filter { !present.contains($0) }
        return !open.isEmpty && open.allSatisfy(chosen.contains)
    }

    private var summary: String {
        if chosen.isEmpty { return "" }
        let files = files.filter { chosen.contains($0.link) }
        let sizes = files.compactMap(\.size)
        let count = filesText(files.count)
        // Some sites don't say how big their files are.
        return sizes.count == files.count ? "\(count)  ·  \(sizeText(sizes.reduce(0, +)))" : count
    }

    /// What the folder that is only for these files is called. Nil if they go to the others.
    private var ownFolder: String? { usesFolder ? choice.list.safeFolder : nil }

    private var folder: URL {
        let folder = app.folder(for: choice.site)
        return ownFolder.map { folder.appending(component: $0, directoryHint: .isDirectory) } ?? folder
    }

    /// Finds those that are here already. Nobody can choose them any more, even if they were ticked before.
    private func lookForFiles() async {
        let found = await files.present(in: folder, or: app.isSorted(choice) ? app.downloads.settings.kindFolders : [:])
        if Task.isCancelled { return }
        present = found
        chosen.subtract(found)
    }
}

extension [FileList.File] {
    /// The links of those that an earlier download brought already. A disk on the network can take its time, so this must not
    /// hold up the window.
    ///
    /// - Parameter sorted: Where each kind of file goes, if they are sorted.
    @concurrent nonisolated fileprivate func present(in folder: URL, or sorted: [FileKind: URL]) async -> Set<URL> {
        Set(filter { file in
            guard !Task.isCancelled, let size = file.size else { return false }
            var places = [file.place(in: folder)]
            // If someone chose it alone the last time, it can be with the others of its kind.
            let name = places[0].lastPathComponent
            if let folder = FileKind(ofFileNamed: name).flatMap({ sorted[$0] }) { places.append(folder.appending(component: name)) }
            return places.contains { (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init) == size }
        }.map(\.link))
    }
}
