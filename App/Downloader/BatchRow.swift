import Downloads
import SwiftUI
import UniformTypeIdentifiers

/// Sums up downloads that belong together, such as the files of a model.
struct BatchRow: View {
    let batch: Download.Batch
    let downloads: [Download]
    /// Nil in the menu bar, which has no room for the files.
    var isOpen: Binding<Bool>?
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @Environment(\.controlSize) private var size
    @Environment(\.appearsActive) private var isWindowActive

    var body: some View {
        RowLayout(
            icon: NSWorkspace.shared.icon(for: .folder), name: batch.name, source: downloads.first.map(app.source), isOpen: isOpen
        ) {
            if finished < downloads.count {
                ProgressView(value: fraction).progressViewStyle(ThinBar(color: color))
            }
        } detail: {
            detail.lineLimit(1)
        } button: {
            button
        }
        // Its files may not have rows of their own right now.
        .task(id: [String(finished), String(isWindowActive)]) { await app.lookFor(downloads) }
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
    /// Whether all that is left waits to try again.
    private var isRetrying: Bool { !active.isEmpty && active.allSatisfy(\.isRetrying) }
    private var signIn: Download? { downloads.first { $0.state == .needsSignIn } }
    private var failures: Int { downloads.count(where: \.hasFailed) }

    private var color: Color {
        if isRetrying { return .orange }
        if !active.isEmpty { return isScheduled ? .secondary : .accentColor }
        if signIn != nil { return .orange }
        return failures > 0 ? .red : .secondary
    }

    @ViewBuilder private var detail: some View {
        if finished == downloads.count {
            HStack(spacing: 6) {
                Text("\(filesText(downloads.count))  ·  \(sizeText(done))")
                let verified = downloads.count { $0.state == .finished(isVerified: true) }
                let warnings = downloads.count { $0.remark != nil }
                if warnings > 0 {
                    // The rows of the files say which one, and why.
                    Text("·")
                    Label(
                        warnings == 1 ? "1 file has a warning" : "\(warnings.formatted()) files have a warning",
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .colored(.orange)
                } else if verified > 0 {
                    // Small files usually have none.
                    let text = switch verified {
                    case 1: downloads.count == 1 ? "Checksum verified" : "1 checksum verified"
                    case downloads.count: "Checksums verified"
                    default: "\(verified.formatted()) checksums verified"
                    }
                    Text("·")
                    Label(text, systemImage: "checkmark.seal.fill").colored(.green)
                }
            }
        } else if active.isEmpty, signIn != nil {
            let hasStarted = downloads.contains { $0.state == .needsSignIn && $0.bytesDone > 0 }
            Label(
                hasStarted ? "Your sign-in expired. Progress is saved." : "Sign in to download these files.",
                systemImage: "person.crop.circle.badge.exclamationmark"
            )
            .colored(.orange)
        } else if active.isEmpty, failures > 0 {
            Label(failures == 1 ? "One file failed." : "\(failures.formatted()) files failed.", systemImage: "exclamationmark.triangle.fill")
                .colored(.red)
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
        } else if isRetrying {
            "Tries again soon"
        } else {
            speed > 0 ? speedText(speed) : nil
        }
        return [
            total.map { done > 0 ? progressText(done, of: $0) : sizeText($0) } ?? (done > 0 ? sizeText(done) : nil),
            // Small rows have no room for everything.
            size == .small && speed > 0 ? nil : "\(finished.formatted()) of \(filesText(downloads.count))", status,
            total.flatMap { speed > 0 ? timeText(seconds: max(1, ($0 - done) / speed)) + " left" : nil },
        ]
    }

    // MARK: Actions

    private var all: Chosen { Chosen(downloads, in: app) }

    @ViewBuilder private var button: some View {
        if finished == downloads.count {
            RoundButton(title: "Show in Finder", symbol: "magnifyingglass", subject: batch.name) {
                all.showInFinder()
                // Without the files, there is something to say, and this row may be in the menu bar.
                if app.missing != nil {
                    app.showDownloads()
                    openWindow.main()
                }
            }
        } else if isScheduled {
            RoundButton(title: "Start Now", symbol: "play.fill", subject: batch.name, action: all.startNow)
        } else if isRetrying {
            RoundButton(title: "Try Again Now", symbol: "arrow.clockwise", subject: batch.name, action: all.tryAgain)
        } else if !active.isEmpty {
            RoundButton(title: "Pause", symbol: "pause.fill", subject: batch.name, action: all.pause)
        } else if let signIn {
            TextButton(title: "Sign In") {
                app.openPage(for: signIn)
                openWindow.main()
            }
        } else if failures > 0 {
            RoundButton(title: "Try Again", symbol: "arrow.clockwise", subject: batch.name, action: all.tryAgain)
        } else {
            RoundButton(title: "Resume", symbol: "play.fill", subject: batch.name, action: all.resume)
        }
    }
}
