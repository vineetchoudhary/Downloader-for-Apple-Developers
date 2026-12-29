import AppKit
import Downloads
import SwiftUI

/// The app's arrow in the menu bar. The line below it fills up while something is on its way.
struct MenuBarIcon: View {
    let progress: OverallProgress

    var body: some View {
        // Any more often, and nobody would see a difference in 14 points.
        let step = progress.isActive ? ((progress.fraction ?? 0) * 28).rounded() / 28 : nil
        Image(nsImage: Self.image(step))
            .accessibilityLabel("Downloader for Mac")
            .accessibilityValue(progress.fraction.map { $0.formatted(.percent) } ?? "")
    }

    /// - Parameter fraction: Nil if nothing is under way.
    private static func image(_ fraction: Double?) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            func line(_ points: NSPoint...) -> NSBezierPath {
                let path = NSBezierPath()
                path.lineWidth = 2
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.move(to: points[0])
                for point in points.dropFirst() { path.line(to: point) }
                return path
            }
            NSColor.black.setStroke()
            line(NSPoint(x: 9, y: 2), NSPoint(x: 9, y: 11)).stroke()
            line(NSPoint(x: 4.5, y: 6.8), NSPoint(x: 9, y: 11.3), NSPoint(x: 13.5, y: 6.8)).stroke()
            let left = NSPoint(x: 2.5, y: 16)
            if let fraction {
                NSColor.black.withAlphaComponent(0.3).setStroke()
                line(left, NSPoint(x: 15.5, y: 16)).stroke()
                NSColor.black.setStroke()
                if fraction > 0 { line(left, NSPoint(x: 2.5 + 13 * fraction, y: 16)).stroke() }
            } else {
                line(left, NSPoint(x: 15.5, y: 16)).stroke()
            }
            return true
        }
        // macOS picks the color that fits the menu bar.
        image.isTemplate = true
        return image
    }
}

/// What the icon opens: a field for a new link, and what is going on.
struct MenuBarPanel: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    private static let most = 6

    var body: some View {
        let items = items
        VStack(spacing: 0) {
            LinkField()
                .padding(14)
            Divider()
            if items.isEmpty {
                Text("Nothing is downloading.")
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 22)
            } else {
                VStack(spacing: 0) {
                    ForEach(items.prefix(Self.most)) { item in
                        switch item {
                        case .single(let download): DownloadRow(download: download)
                        case .batch(let batch, let downloads): BatchRow(batch: batch, downloads: downloads)
                        }
                    }
                    if items.count > Self.most {
                        Button("\(items.count - Self.most) more…", action: openWindow.main)
                            .buttonStyle(.link)
                            .padding(.vertical, 6)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }
            Divider()
            HStack(spacing: 8) {
                if app.downloads.active.isEmpty && app.canResume {
                    Button("Resume All", systemImage: "play.fill") { app.downloads.resumeAll() }
                } else {
                    Button("Pause All", systemImage: "pause.fill") { app.downloads.pauseAll() }
                        .disabled(!app.downloads.active.contains(where: \.canPause))
                }
                limitSwitch
                Text(app.downloads.bytesPerSecond > 0 ? speedText(app.downloads.bytesPerSecond) : "")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Button("Open App", action: openWindow.main)
                menu
            }
            .controlSize(.regular)
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
        }
        .controlSize(.small)
        .frame(width: 400)
    }

    /// Turns the speed limit on or off with one click. The menu next to it has others to choose from.
    private var limitSwitch: some View {
        @Bindable var app = app
        let isOn = app.preferences.limitsSpeed, limit = "\(app.preferences.speedLimit.formatted()) MB/s"
        return Toggle(isOn: $app.preferences.limitsSpeed) {
            // As high as the words on the other buttons.
            Label("Limit Speed", systemImage: isOn ? "tortoise.fill" : "tortoise").labelStyle(.iconOnly).frame(height: 16)
        }
        .toggleStyle(.button)
        .buttonStyle(.bordered)
        .help(isOn ? "Limited to \(limit). Click for full speed." : "Limit the speed to \(limit)")
    }

    private var menu: some View {
        Menu {
            SpeedLimitPicker(app: app)
                .pickerStyle(.menu)
            WhenDonePicker(app: app, isInMenu: true)
                .pickerStyle(.menu)
            Button("Open Downloads Folder") { app.openFolder() }
            Divider()
            Button("Settings…") {
                openSettings()
                NSApp.activate()
            }
            Button("Quit Downloader for Mac") { NSApp.terminate(nil) }
        } label: {
            // As high as the words on the other buttons.
            Label("More", systemImage: "ellipsis").labelStyle(.iconOnly).frame(height: 16)
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
    }

    /// Everything that isn't done yet, and the last files that arrived.
    private var items: [ListItem] {
        let all = ListItem.items(of: app.downloads.downloads)
        let open = all.filter { !$0.isDone }
        return open + all.filter(\.isDone).prefix(max(0, 3 - open.count))
    }
}

/// Chooses how fast all downloads together may be.
struct SpeedLimitPicker: View {
    let app: AppModel

    var body: some View {
        Picker("Limit Speed", selection: Binding {
            app.preferences.limitsSpeed ? app.preferences.speedLimit : nil
        } set: { limit in
            app.preferences.limitsSpeed = limit != nil
            if let limit { app.preferences.speedLimit = limit }
        }) {
            Text("No Limit").tag(Double?.none)
            // The one from Settings can be any number.
            ForEach(Set([1, 2, 5, 10, 20, 50, app.preferences.speedLimit]).sorted(), id: \.self) {
                Text("\($0.formatted()) MB/s").tag(Double?.some($0))
            }
        }
    }
}

extension ListItem {
    fileprivate var isDone: Bool {
        switch self {
        case .single(let download): download.isFinished
        case .batch(_, let downloads): downloads.allSatisfy(\.isFinished)
        }
    }
}
