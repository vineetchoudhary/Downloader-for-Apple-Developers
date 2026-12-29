import Downloads
import Sites
import SwiftUI

/// Lets a stopped download go on with another link to the same file, for example because the old one has expired.
struct NewLinkView: View {
    let download: Download
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var problem: String?
    /// The link that is being compared with what is here.
    @State private var link: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("New Link for “\(download.name)”")
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("Paste another link to the same file. What has arrived stays: \(sizeText(download.bytesDone)).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            TextField("Link", text: $text, prompt: Text("https://"))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
            if let problem {
                Text(problem)
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if link != nil {
                    ProgressView().controlSize(.small)
                    Text("Comparing the files…").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Continue", action: start)
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.isEmpty || link != nil)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onChange(of: text) { problem = nil }
        // Ends by itself when someone cancels.
        .task(id: link) {
            guard let link else { return }
            do {
                try await app.downloads.renew(download.id, with: link)
                dismiss()
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
            self.link = nil
        }
    }

    private func start() {
        link = webLinks(in: text).first
        if link == nil { problem = "That isn't a web link." }
    }
}
