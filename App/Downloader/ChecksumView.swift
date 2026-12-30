import AppKit
import Downloads
import SwiftUI
import UniformTypeIdentifiers

/// Shows the checksum of a file, and compares it with one from somewhere else.
struct ChecksumView: View {
    let check: AppModel.Check
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var chosenKind = Checksum.Kind.sha256
    /// Those that have been computed so far.
    @State private var results: [Checksum.Kind: Checksum] = [:]
    @State private var progress = 0.0
    @State private var size = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 38, height: 38)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(file != nil ? size : isTakenBack ? "Without a checksum, nothing is compared." : "It is compared as soon as everything is here.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                TextField("Checksum", text: $text, prompt: Text("Paste the checksum from the web page"))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
                    .monospaced()
                if !text.isEmpty, wanted == nil {
                    Text("This isn't an MD5, SHA-1, SHA-256, SHA-384 or SHA-512 checksum.")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }
            if file != nil { result }
            HStack {
                Spacer()
                if file == nil {
                    Button("Cancel", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button("Save") {
                        if let download = check.download {
                            app.downloads.expect(wanted, for: download)
                            app.say(wanted == nil ? "The file won't be compared." : "The file will be compared as soon as everything is here.")
                        }
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                    // Then it is too late. It goes on here in a moment.
                    .disabled(wanted == nil && !isTakenBack || download?.isInFinalStep == true)
                } else {
                    Button("Done") {
                        if isTakenBack, let id = check.download { app.downloads.expect(nil, for: id) }
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        // A SHA-256 fits on one line.
        .frame(width: 570)
        .onExitCommand { dismiss() }
        .task(id: Work(file: file, kind: kind)) { await compute() }
        .onAppear { text = download?.wanted?.value ?? "" }
        .onChange(of: isRight) {
            if isRight == true, let wanted, let id = check.download { app.downloads.markVerified(id, by: wanted) }
        }
    }

    // MARK: Result

    @ViewBuilder private var result: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                // What was pasted says which kind it is.
                Picker("Kind", selection: Binding { kind } set: { chosenKind = $0 }) {
                    ForEach(Checksum.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
                .disabled(wanted != nil)
                Spacer()
                if let found = results[kind] {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(found.value, forType: .string)
                    }
                }
            }
            if let found = results[kind] {
                Text(found.value)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let problem {
                Text(problem).foregroundStyle(.orange)
            } else {
                ProgressView(value: progress).accessibilityLabel("Computing the checksum")
            }
            if let isRight {
                Label(
                    isRight ? "It matches. The file is exactly the one that this checksum is for."
                        : "It doesn't match. The file is damaged, or the checksum is for another file or version.",
                    systemImage: isRight ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"
                )
                .foregroundStyle(isRight ? .green : .red)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
    }

    private var wanted: Checksum? { Checksum(in: text) }
    /// Whether someone has emptied the field, because the checksum that was saved is the wrong one.
    private var isTakenBack: Bool { text.isEmpty && download?.wanted != nil }
    private var kind: Checksum.Kind { wanted?.kind ?? chosenKind }
    /// Nil until both are there.
    private var isRight: Bool? { wanted.flatMap { wanted in results[wanted.kind].map { $0 == wanted } } }

    /// What to do whenever one of these changes.
    private struct Work: Equatable {
        let file: URL?
        let kind: Checksum.Kind
    }

    private func compute() async {
        guard let file, results[kind] == nil else { return }
        size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map { sizeText(Int64($0)) } ?? ""
        let kind = kind
        progress = 0
        problem = nil
        do {
            results[kind] = try await Checksum(kind, of: file) { done in Task { @MainActor in progress = done } }
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }

    // MARK: File

    private var download: Download? { check.download.flatMap { app.downloads[$0] } }
    /// A download can finish while this is open.
    private var file: URL? { check.file ?? download?.file }
    private var name: String { file?.lastPathComponent ?? download?.name ?? "" }
    private var icon: NSImage { NSWorkspace.shared.icon(for: UTType(filenameExtension: (name as NSString).pathExtension) ?? .data) }
}

/// Asks for a file to look at its checksum.
func askForFileToCheck() -> URL? {
    let panel = NSOpenPanel()
    panel.message = "Choose a file to see its checksum."
    panel.prompt = "Check"
    return panel.runModal() == .OK ? panel.url : nil
}
