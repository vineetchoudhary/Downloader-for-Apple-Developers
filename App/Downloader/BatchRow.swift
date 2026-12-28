import Downloads
import SwiftUI
import UniformTypeIdentifiers

/// Sums up downloads that belong together, such as the files of a model.
struct BatchRow: View {
    let batch: Download.Batch
    let downloads: [Download]
    @Binding var isOpen: Bool
    @Environment(AppModel.self) private var app
    @State private var isAskingToCancel = false

    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSWorkspace.shared.icon(for: .folder))
                .resizable()
                .frame(width: 38, height: 38)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(batch.name)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let first = downloads.first {
                        Text(app.source(of: first))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    Button { withAnimation { isOpen.toggle() } } label: {
                        Label(isOpen ? "Hide Files" : "Show Files", systemImage: "chevron.right")
                            .labelStyle(.iconOnly)
                            .font(.caption.bold())
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                            .frame(width: 16, height: 16)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(isOpen ? "Hide Files" : "Show Files")
                }
                if finished < downloads.count {
                    ProgressView(value: fraction).progressViewStyle(ThinBar(color: color))
                }
                detail
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 22)
            button
        }
        .padding(.vertical, 10)
        .contentShape(.rect)
        .contextMenu { menu }
        .confirmationDialog("Cancel “\(batch.name)”?", isPresented: $isAskingToCancel) {
            Button("Cancel Downloads", role: .destructive, action: remove)
            Button("Keep Downloading", role: .cancel) {}
        } message: {
            Text("Files that are complete stay. The others will be deleted.")
        }
    }

    // MARK: Progress

    private var finished: Int { downloads.count(where: \.isFinished) }
    private var active: [Download] { downloads.filter(\.isActive) }
    private var done: Int64 { downloads.reduce(0) { $0 + $1.bytesDone } }
    /// Nil if the site didn't say how big every file is.
    private var total: Int64? {
        let sizes = downloads.compactMap(\.bytesTotal)
        return sizes.count == downloads.count ? sizes.reduce(0, +) : nil
    }

    private var fraction: Double {
        guard let total, total > 0 else { return Double(finished) / Double(max(downloads.count, 1)) }
        return min(1, Double(done) / Double(total))
    }

    /// Whether all that is left waits for the end of the quiet hours.
    private var isScheduled: Bool { !active.isEmpty && active.allSatisfy { $0.state == .scheduled } }
    private var signIn: Download? { downloads.first { $0.state == .needsSignIn } }
    private var failures: Int {
        downloads.count { if case .failed = $0.state { true } else { false } }
    }

    private var color: Color {
        if !active.isEmpty { return isScheduled ? .secondary : .accentColor }
        if signIn != nil { return .orange }
        return failures > 0 ? .red : .secondary
    }

    @ViewBuilder private var detail: some View {
        if finished == downloads.count {
            HStack(spacing: 6) {
                Text("\(downloads.count.formatted()) files  ·  \(sizeText(done))")
                let verified = downloads.count { $0.state == .finished(isVerified: true) }
                if verified > 0 {
                    // Small files usually have none.
                    let text = verified == downloads.count ? "Checksums verified" : "\(verified.formatted()) checksums verified"
                    Text("·")
                    Label(text, systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                }
            }
        } else if active.isEmpty, signIn != nil {
            Label("Your sign-in expired. Progress is saved.", systemImage: "person.crop.circle.badge.exclamationmark")
                .foregroundStyle(.orange)
        } else if active.isEmpty, failures > 0 {
            Label(failures == 1 ? "One file failed." : "\(failures.formatted()) files failed.", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        } else {
            Text(facts.compactMap(\.self).joined(separator: "  ·  "))
        }
    }

    private var facts: [String?] {
        let speed = active.reduce(0) { $0 + $1.bytesPerSecond }
        let status: String? = if active.isEmpty {
            "Paused"
        } else if isScheduled {
            startText(app.downloads.quietUntil)
        } else {
            speed > 0 ? speedText(speed) : nil
        }
        return [
            total.map { done > 0 ? progressText(done, of: $0) : sizeText($0) } ?? (done > 0 ? sizeText(done) : nil),
            "\(finished.formatted()) of \(downloads.count.formatted()) files", status,
            total.flatMap { speed > 0 ? timeText(seconds: max(1, ($0 - done) / speed)) + " left" : nil },
        ]
    }

    // MARK: Actions

    @ViewBuilder private var button: some View {
        if finished == downloads.count {
            RoundButton(title: "Show in Finder", symbol: "magnifyingglass", subject: batch.name, action: showInFinder)
        } else if isScheduled {
            RoundButton(title: "Start Now", symbol: "play.fill", subject: batch.name, action: startNow)
        } else if !active.isEmpty {
            RoundButton(title: "Pause", symbol: "pause.fill", subject: batch.name, action: pause)
        } else if let signIn {
            Button("Sign In") { app.openPage(for: signIn) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        } else if failures > 0 {
            RoundButton(title: "Try Again", symbol: "arrow.clockwise", subject: batch.name, action: resume)
        } else {
            RoundButton(title: "Resume", symbol: "play.fill", subject: batch.name, action: resume)
        }
    }

    @ViewBuilder private var menu: some View {
        if isScheduled { Button("Start Now", action: startNow) }
        if !active.isEmpty { Button("Pause", action: pause) }
        if finished + active.count < downloads.count { Button("Resume", action: resume) }
        if finished > 0 { Button("Show in Finder", action: showInFinder) }
        Divider()
        if finished == downloads.count {
            Button("Remove from List", action: remove)
        } else {
            Button("Cancel Downloads…", role: .destructive) { isAskingToCancel = true }
        }
    }

    private func startNow() { for download in active { app.downloads.startNow(download.id) } }
    private func pause() { for download in downloads { app.downloads.pause(download.id) } }
    private func resume() { for download in downloads { app.downloads.resume(download.id) } }
    private func remove() { app.downloads.remove(downloads.map(\.id)) }

    /// Shows the folder that they share, or the files if they are among others.
    private func showInFinder() {
        let hasOwnFolder = batch.folder != app.folder(for: app.sites.site(withID: downloads.first?.siteID))
        NSWorkspace.shared.activateFileViewerSelecting(hasOwnFolder ? [batch.folder] : downloads.compactMap(\.file))
    }
}

/// The one thing to do about a row.
struct RoundButton: View {
    let title: String
    let symbol: String
    let subject: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 16, height: 16)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .help(title)
        .accessibilityLabel("\(title) \(subject)")
    }
}
