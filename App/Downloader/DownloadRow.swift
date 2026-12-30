import Downloads
import SwiftUI
import UniformTypeIdentifiers

/// Says what is happening to one download, and offers the one thing to do about it.
struct DownloadRow: View {
    let download: Download
    /// Then the row above it says where the file is from.
    var isPartOfBatch = false
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @Environment(\.controlSize) private var size
    @Environment(\.appearsActive) private var isWindowActive

    var body: some View {
        RowLayout(icon: NSWorkspace.shared.icon(for: fileType), name: download.name, source: isPartOfBatch ? nil : app.source(of: download)) {
            if download.isActive || (download.bytesDone > 0 && !download.isFinished) { bar }
        } detail: {
            detail
        } button: {
            button
        }
        // Someone may have been in the Finder since the window was last in front.
        .task(id: [download.isFinished, isWindowActive]) { await app.lookFor([download]) }
    }

    /// Whether someone has moved or deleted the file since.
    private var isGone: Bool { app.gone.contains(download.id) }

    // MARK: Progress

    @ViewBuilder private var bar: some View {
        let color: Color = switch download.state {
        case .paused, .scheduled: .secondary
        case .needsSignIn, .retrying: .orange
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
        case .queued: facts(download.isPreferred == true ? "Next in line" : "Waiting for other downloads")
        case .scheduled: facts(startText(app.downloads.quietUntil))
        case .checking, .comparing: facts("Checking the file…")
        case .unpacking: facts(download.isArchive ? "Unpacking…" : "Checking Apple's signature and unpacking…")
        case .offline: facts("Waiting for the connection…")
        case .retrying(let reason, let date):
            Label("\(reason) Tries again at \(date.formatted(date: .omitted, time: .shortened)).", systemImage: "clock.arrow.circlepath")
                .colored(.orange)
                .fixedSize(horizontal: false, vertical: true)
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
            .colored(.orange)
        case .needsChoice:
            Label("This link opens a web page. Choose the file there.", systemImage: "safari")
        case .hasFiles:
            Label("This link stands for several files.", systemImage: "square.stack.3d.up")
        case .finished(let isVerified):
            HStack(spacing: 6) {
                Text(sizeText(download.bytesDone))
                if isVerified || download.isSignedByApple == true, !isGone {
                    Text("·")
                    Label(isVerified ? "Checksum verified" : "Signed by Apple, unpacked", systemImage: "checkmark.seal.fill")
                        .colored(.green)
                }
                if isGone {
                    Text("·")
                    Text("Moved or deleted")
                } else if let remark = download.remark {
                    Text("·")
                    Label(remark, systemImage: "exclamationmark.triangle.fill")
                        .colored(.orange)
                        .lineLimit(2)
                } else if download.hasOnlyContents {
                    Text("·")
                    Text("Unpacked")
                } else if app.sites.site(withID: download.siteID)?.versions == .macOS, download.name.lowercased().hasSuffix(".pkg"), size != .small {
                    // What Apple offers is a package, and all it does is to bring this app.
                    Text("·")
                    Text("Open it for the installer app").lineLimit(1)
                }
            }
        case .failed(let reason):
            Label(reason, systemImage: "exclamationmark.triangle.fill")
                .colored(.red)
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
            RoundButton(title: "Cancel Download", symbol: "xmark", subject: download.name) { inList(only.remove) }
        case .connecting, .queued, .downloading, .checking, .offline:
            RoundButton(title: "Pause", symbol: "pause.fill", subject: download.name, action: only.pause)
        case .scheduled:
            RoundButton(title: "Start Now", symbol: "play.fill", subject: download.name, action: only.startNow)
        case .unpacking, .comparing:
            ProgressView().controlSize(.small).frame(width: 36)
        case .paused:
            RoundButton(title: "Resume", symbol: "play.fill", subject: download.name, action: only.resume)
        case .retrying:
            RoundButton(title: "Try Again Now", symbol: "arrow.clockwise", subject: download.name, action: only.tryAgain)
        case .failed:
            HStack {
                if download.canKeepAnyway {
                    OtherButton(title: "Keep Anyway") { app.downloads.keepAnyway(download.id) }
                } else if download.hasBadLink {
                    OtherButton(title: "New Link…") { inWindow(only.renew) }
                } else if download.needsOwnBrowser {
                    OtherButton(title: "Open in Browser") { NSWorkspace.shared.open(download.link) }
                }
                RoundButton(title: "Try Again", symbol: "arrow.clockwise", subject: download.name, action: only.tryAgain)
            }
        case .finished where isGone:
            RoundButton(title: "Download Again", symbol: "arrow.down", subject: download.name) { only.downloadAgain([download]) }
        case .finished:
            RoundButton(title: "Show in Finder", symbol: "magnifyingglass", subject: download.name) {
                // Without the file, there is something to say.
                if download.item?.exists == true { only.showInFinder() } else { inList(only.showInFinder) }
            }
        case .needsSignIn:
            TextButton(title: "Sign In") { inWindow { app.openPage(for: download) } }
        case .needsChoice:
            TextButton(title: "Open Page") { inWindow { app.openPage(for: download) } }
        case .hasFiles:
            TextButton(title: "Choose Files…") { inWindow { app.chooseFiles(for: download) } }
        }
    }

    /// Whatever else is selected, a button in a row is only for that row.
    private var only: Chosen { Chosen([download], in: app) }

    /// For what the list has to ask or say.
    private func inList(_ action: () -> Void) {
        app.showDownloads()
        inWindow(action)
    }

    /// For what needs the window, because the row may be in the menu bar.
    private func inWindow(_ action: () -> Void) {
        action()
        openWindow.main()
    }

    private var fileType: UTType {
        UTType(filenameExtension: (download.name as NSString).pathExtension) ?? .data
    }
}

/// How a row looks: an icon, a name, what is happening, and one button. Small in the menu bar.
struct RowLayout<Bar: View, Detail: View, Action: View>: View {
    let icon: NSImage
    let name: String
    /// Where it is from.
    let source: String?
    /// Whether it shows what it consists of. Nil if that isn't anything.
    var isOpen: Binding<Bool>?
    @ViewBuilder let bar: Bar
    @ViewBuilder let detail: Detail
    @ViewBuilder let button: Action
    @Environment(\.controlSize) private var size

    var body: some View {
        let isSmall = size == .small
        HStack(spacing: isSmall ? 10 : 14) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: isSmall ? 28 : 38, height: isSmall ? 28 : 38)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: isSmall ? 4 : 5) {
                HStack(spacing: 8) {
                    Text(name)
                        .font(isSmall ? .callout.weight(.semibold) : .headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let source, !isSmall {
                        Text(source)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            // As wide as it needs to be, but the file name matters more.
                            .frame(maxWidth: 150, alignment: .leading)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    if let isOpen { arrow(isOpen) }
                }
                bar
                detail
                    .font(isSmall ? .caption : .callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    // A table would cut off everything after the first line, and with it what someone has to know.
                    .lineLimit(nil)
            }
            // A spacer would claim half of the width for itself, and cut names short that fit.
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, isSmall ? 4 : 22)
            button
        }
        // As high as with a bar. A table doesn't notice when a row needs less room than before.
        .frame(minHeight: isSmall ? nil : 51)
        .padding(.vertical, isSmall ? 7 : 10)
        .contentShape(.rect)
    }

    private func arrow(_ isOpen: Binding<Bool>) -> some View {
        Button { withAnimation { isOpen.wrappedValue.toggle() } } label: {
            Label(isOpen.wrappedValue ? "Hide Files" : "Show Files", systemImage: "chevron.right")
                .labelStyle(.iconOnly)
                .font(.caption.bold())
                .rotationEffect(.degrees(isOpen.wrappedValue ? 90 : 0))
                .frame(width: 16, height: 16)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(isOpen.wrappedValue ? "Hide Files" : "Show Files")
    }
}

/// The one thing to do about a row.
struct RoundButton: View {
    let title: String
    let symbol: String
    let subject: String
    let action: () -> Void
    @Environment(\.controlSize) private var size
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .foregroundStyle(prominence == .increased ? .white : .primary)
                .frame(width: size == .small ? 12 : 16, height: size == .small ? 12 : 16)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .controlSize(size == .small ? .regular : .large)
        .help(title)
        .accessibilityLabel("\(title) \(subject)")
    }
}

/// The same, where nothing goes on without someone.
struct TextButton: View {
    let title: LocalizedStringKey
    let action: () -> Void
    @Environment(\.controlSize) private var size
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        Button(action: action) {
            // The other way round in a selected row, which has the color of the button.
            Text(title).foregroundStyle(prominence == .increased ? Color.accentColor : .white)
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(prominence == .increased ? .white : nil)
        .controlSize(size == .small ? .regular : .large)
    }
}

/// Another way out, next to the round button.
struct OtherButton: View {
    let title: LocalizedStringKey
    let action: () -> Void
    @Environment(\.controlSize) private var size
    @Environment(\.backgroundProminence) private var prominence

    var body: some View {
        Button(action: action) {
            Text(title).foregroundStyle(prominence == .increased ? .white : .primary)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(size == .small ? .regular : .large)
    }
}

struct ThinBar: ProgressViewStyle {
    static let height = 5.0
    let color: Color
    @Environment(\.backgroundProminence) private var prominence

    func makeBody(configuration: Configuration) -> some View {
        let done = configuration.fractionCompleted ?? 0
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                if done > 0 {
                    Capsule().fill(prominence == .increased ? .white : color)
                        .frame(width: max(Self.height, space.size.width * done))
                }
            }
        }
        .frame(height: Self.height)
        .animation(.linear(duration: 0.5), value: done)
    }
}

extension OpenWindowAction {
    /// Brings the window to the front, even if it was closed or the app is hidden.
    func main() {
        self(id: "main")
        NSApp.unhide(nil)
        NSApp.activate()
    }
}

extension View {
    /// A color with a meaning, except in a selected row, where nobody could read it.
    func colored(_ color: Color) -> some View { modifier(Colored(color: color)) }
}

private struct Colored: ViewModifier {
    let color: Color
    @Environment(\.backgroundProminence) private var prominence

    func body(content: Content) -> some View {
        content.foregroundStyle(prominence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(color))
    }
}
