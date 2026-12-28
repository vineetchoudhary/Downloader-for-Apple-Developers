import AppKit
import SwiftUI

/// Takes a link. Pasting one is enough to start it.
struct LinkField: View {
    @Environment(AppModel.self) private var app
    /// Small in the menu bar.
    @Environment(\.controlSize) private var size
    @State private var text = ""
    @State private var problem: String?
    @State private var clipboard = 0

    var body: some View {
        let isSmall = size == .small
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: isSmall ? 7 : 10) {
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
                    .controlSize(isSmall ? .regular : .large)
            }
            .font(isSmall ? .body : .title3)
            .padding(.leading, isSmall ? 12 : 18)
            .padding([.vertical, .trailing], isSmall ? 4 : 7)
            .background(.background, in: .capsule)
            .overlay(Capsule().strokeBorder(.quaternary))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
            if let problem {
                Text(problem)
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .padding(.leading, isSmall ? 12 : 18)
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
            // The window in the menu bar opens without the app becoming active, so it has to look by itself. This
            // only counts how often something was copied.
            .task {
                while size == .small, !Task.isCancelled {
                    clipboard = NSPasteboard.general.changeCount
                    try? await Task.sleep(for: .seconds(1))
                }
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
