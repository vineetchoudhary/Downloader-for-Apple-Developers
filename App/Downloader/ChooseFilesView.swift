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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(choice.list.title)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text([choice.list.version, "\(choice.list.files.count.formatted()) files"].compactMap(\.self).joined(separator: "  ·  "))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if choice.list.files.count > 8 {
                    TextField("Search", text: $query, prompt: Text("Search"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                }
            }
            .padding(20)
            Divider()
            List(shown) { file in
                row(for: file)
            }
            .overlay { if shown.isEmpty { ContentUnavailableView.search(text: query) } }
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                if let folder = choice.list.folder {
                    Toggle("Keep them together in the folder “\(folder)”", isOn: $usesFolder)
                }
                HStack {
                    Button(isEverythingChosen ? "Select None" : "Select All") {
                        let links = shown.map(\.link).filter { !present.contains($0) }
                        if isEverythingChosen { chosen.subtract(links) } else { chosen.formUnion(links) }
                    }
                    Text(summary)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer()
                    Button("Cancel", role: .cancel) { app.cancel(choice) }
                        .keyboardShortcut(.cancelAction)
                    Button("Download") { app.add(choice.list.files.filter { chosen.contains($0.link) }, from: choice, in: folder) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(chosen.isEmpty)
                }
            }
            .padding(20)
        }
        .frame(width: 580, height: min(560, 250 + Double(choice.list.files.count) * 30))
        .onExitCommand { app.cancel(choice) }
        .onChange(of: folder, initial: true) { present = Set(choice.list.files.filter(isHere).map(\.link)) }
    }

    @ViewBuilder private func row(for file: FileList.File) -> some View {
        let isHere = present.contains(file.link)
        HStack {
            Toggle(isOn: Binding { isHere || chosen.contains(file.link) } set: {
                if $0 { chosen.insert(file.link) } else { chosen.remove(file.link) }
            }) {
                Text(file.path)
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
        query.isEmpty ? choice.list.files : choice.list.files.filter { $0.path.localizedStandardContains(query) }
    }

    private var isEverythingChosen: Bool {
        let open = shown.map(\.link).filter { !present.contains($0) }
        return !open.isEmpty && open.allSatisfy(chosen.contains)
    }

    private var summary: String {
        if chosen.isEmpty { return "" }
        let files = choice.list.files.filter { chosen.contains($0.link) }
        let sizes = files.compactMap(\.size)
        let count = files.count == 1 ? "1 file" : "\(files.count.formatted()) files"
        // Some sites don't say how big their files are.
        return sizes.count == files.count ? "\(count)  ·  \(sizeText(sizes.reduce(0, +)))" : count
    }

    private var folder: URL {
        let folder = app.folder(for: choice.site)
        guard usesFolder, let name = choice.list.folder else { return folder }
        return folder.appending(component: name, directoryHint: .isDirectory)
    }

    private func isHere(_ file: FileList.File) -> Bool {
        guard let size = file.size else { return false }
        let place = folder.appending(path: file.path)
        return (try? place.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init) == size
    }
}
