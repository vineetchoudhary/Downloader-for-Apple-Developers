import Downloads
import SwiftUI
import UniformTypeIdentifiers

/// Says what is happening to one download, and offers the one thing to do about it.
struct DownloadRow: View {
    let download: Download
    /// Then the row above it says where the file is from.
    var isPartOfBatch = false
    @Environment(AppModel.self) private var app
    @State private var isAskingToCancel = false
    @State private var isMissing = false

    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSWorkspace.shared.icon(for: fileType))
                .resizable()
                .frame(width: 38, height: 38)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(download.name)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !isPartOfBatch {
                        Text(app.source(of: download))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            // As wide as it needs to be, but the file name matters more.
                            .frame(maxWidth: 150, alignment: .leading)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                if download.isActive || (download.bytesDone > 0 && !download.isFinished) { bar }
                detail
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            // A spacer would claim half of the width for itself, and cut names short that fit.
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 22)
            button
        }
        .padding(.vertical, 10)
        .contentShape(.rect)
        .contextMenu { menu }
        .confirmationDialog("Cancel “\(download.name)”?", isPresented: $isAskingToCancel) {
            Button("Cancel Download", role: .destructive) { app.downloads.remove(download.id) }
            Button("Keep Downloading", role: .cancel) {}
        } message: {
            Text("The \(sizeText(download.bytesDone)) that arrived so far will be deleted.")
        }
        .alert("“\(download.name)” isn't where it was saved.", isPresented: $isMissing) {
        } message: {
            Text("It was moved, renamed or deleted.")
        }
    }

    // MARK: Progress

    @ViewBuilder private var bar: some View {
        let color: Color = switch download.state {
        case .paused, .scheduled: .secondary
        case .needsSignIn: .orange
        case .failed: .red
        default: .accentColor
        }
        if let total = download.bytesTotal {
            ProgressView(value: min(1, Double(download.bytesDone) / Double(max(total, 1))))
                .progressViewStyle(ThinBar(color: color))
        } else if download.bytesDone == 0 {
            ProgressView(value: 0)
                .progressViewStyle(ThinBar(color: color))
        } else {
            // The site didn't say how big the file is.
            ProgressView()
                .progressViewStyle(.linear)
                .frame(height: ThinBar.height)
        }
    }

    @ViewBuilder private var detail: some View {
        switch download.state {
        case .connecting: facts("Connecting…")
        case .queued: facts("Waiting for other downloads")
        case .scheduled: facts(startText(app.downloads.quietUntil))
        case .checking: facts("Checking the file…")
        case .unpacking: facts("Checking Apple's signature and unpacking…")
        case .offline: facts("Waiting for the connection…")
        case .paused: facts("Paused")
        case .downloading:
            if download.bytesPerSecond == 0 {
                facts("Waiting for the site…")
            } else {
                facts(speedText(download.bytesPerSecond), timeLeft)
            }
        case .needsSignIn:
            Label(
                download.bytesDone > 0 ? "Your sign-in expired. Progress is saved." : "Sign in to download this file.",
                systemImage: "person.crop.circle.badge.exclamationmark"
            )
            .foregroundStyle(.orange)
        case .needsChoice:
            Label("This link opens a web page. Choose the file there.", systemImage: "safari")
        case .hasFiles:
            Label("This link stands for several files.", systemImage: "square.stack.3d.up")
        case .finished(let isVerified):
            HStack(spacing: 6) {
                Text(sizeText(download.bytesDone))
                if isVerified || download.isSignedByApple == true {
                    Text("·")
                    Label(isVerified ? "Checksum verified" : "Signed by Apple, unpacked", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                }
                if let remark = download.remark {
                    Text("·")
                    Label(remark, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
            }
        case .failed(let reason):
            Label(reason, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// How much has arrived, followed by anything else there is to say.
    private func facts(_ others: String?...) -> some View {
        let progress: String? = if download.bytesDone == 0 {
            nil
        } else if let total = download.bytesTotal {
            progressText(download.bytesDone, of: total)
        } else {
            sizeText(download.bytesDone)
        }
        return Text(([progress] + others).compactMap(\.self).joined(separator: "  ·  "))
            .lineLimit(1)
    }

    private var timeLeft: String? {
        guard let total = download.bytesTotal else { return nil }
        return timeText(seconds: max(1, (total - download.bytesDone) / download.bytesPerSecond)) + " left"
    }

    // MARK: Actions

    @ViewBuilder private var button: some View {
        switch download.state {
        case _ where download.isInBrowser:
            // The browser can't continue a file later.
            roundButton("Cancel Download", "xmark") { isAskingToCancel = true }
        case .connecting, .queued, .downloading, .checking, .offline:
            roundButton("Pause", "pause.fill") { app.downloads.pause(download.id) }
        case .scheduled:
            roundButton("Start Now", "play.fill") { app.downloads.startNow(download.id) }
        case .unpacking:
            ProgressView().controlSize(.small).frame(width: 36)
        case .paused:
            roundButton("Resume", "play.fill") { app.downloads.resume(download.id) }
        case .failed:
            HStack {
                if download.canKeepAnyway {
                    Button("Keep Anyway") { app.downloads.keepAnyway(download.id) }
                        .controlSize(.large)
                }
                roundButton("Try Again", "arrow.clockwise") { app.downloads.resume(download.id) }
            }
        case .finished:
            roundButton("Show in Finder", "magnifyingglass", action: showInFinder)
        case .needsSignIn:
            Button("Sign In") { app.openPage(for: download) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        case .needsChoice:
            Button("Open Page") { app.openPage(for: download) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        case .hasFiles:
            Button("Choose Files…") { app.chooseFiles(for: download) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        }
    }

    private func roundButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        RoundButton(title: title, symbol: symbol, subject: download.name, action: action)
    }

    @ViewBuilder private var menu: some View {
        if download.isFinished {
            Button("Open") { withFile { NSWorkspace.shared.open($0) } }
            Button("Show in Finder", action: showInFinder)
        } else if download.state == .unpacking {
            Button("Stop Unpacking") { app.downloads.pause(download.id) }
        } else if download.isActive, !download.isInBrowser {
            if download.state == .scheduled { Button("Start Now") { app.downloads.startNow(download.id) } }
            Button("Pause") { app.downloads.pause(download.id) }
        } else if download.state == .paused {
            Button("Resume") { app.downloads.resume(download.id) }
        }
        Button("Copy Link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(download.link.absoluteString, forType: .string)
        }
        Divider()
        if download.isFinished || download.bytesDone == 0 {
            Button("Remove from List") { app.downloads.remove(download.id) }
        } else if download.state != .unpacking {
            Button("Cancel Download…", role: .destructive) { isAskingToCancel = true }
        }
    }

    private func showInFinder() {
        withFile { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    }

    private func withFile(_ action: (URL) -> Void) {
        let files = [download.unpackedItem, download.file].compactMap(\.self)
        if let file = files.first(where: { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }) {
            action(file)
        } else {
            isMissing = true
        }
    }

    private var fileType: UTType {
        UTType(filenameExtension: (download.name as NSString).pathExtension) ?? .data
    }
}

struct ThinBar: ProgressViewStyle {
    static let height = 5.0
    let color: Color

    func makeBody(configuration: Configuration) -> some View {
        let done = configuration.fractionCompleted ?? 0
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                if done > 0 {
                    Capsule().fill(color).frame(width: max(Self.height, space.size.width * done))
                }
            }
        }
        .frame(height: Self.height)
        .animation(.linear(duration: 0.5), value: done)
    }
}
