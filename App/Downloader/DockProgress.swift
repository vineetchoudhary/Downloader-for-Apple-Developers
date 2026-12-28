import AppKit
import Downloads
import Observation

/// Draws a bar onto the app's icon in the Dock while something is downloading.
final class DockProgress {
    private let list: DownloadList

    init(of list: DownloadList) {
        self.list = list
        follow()
    }

    private func follow() {
        withObservationTracking { show(fraction) } onChange: { [weak self] in
            Task { @MainActor in
                // Several downloads change several times a second.
                try? await Task.sleep(for: .milliseconds(500))
                self?.follow()
            }
        }
    }

    /// How much of everything under way has arrived. Nil if nothing is, or if nobody knows how much there is.
    private var fraction: Double? {
        let active = list.downloads.filter { $0.isActive && $0.state != .scheduled }
        let known = active.filter { $0.bytesTotal != nil }
        let total = known.reduce(0) { $0 + ($1.bytesTotal ?? 0) }
        return total > 0 ? min(1, Double(known.reduce(0) { $0 + $1.bytesDone }) / Double(total)) : nil
    }

    private func show(_ fraction: Double?) {
        let tile = NSApp.dockTile
        guard let fraction else {
            if tile.contentView != nil {
                tile.contentView = nil
                tile.display()
            }
            return
        }
        let view = tile.contentView as? DockIcon ?? DockIcon(frame: NSRect(origin: .zero, size: tile.size))
        // As coarse as the bar itself, so that the Dock doesn't draw the same thing again and again.
        let step = (fraction * 100).rounded() / 100
        guard view.fraction != step else { return }
        view.fraction = step
        tile.contentView = view
        tile.display()
    }
}

private final class DockIcon: NSView {
    var fraction: Double?

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage.draw(in: bounds)
        let bar = NSRect(x: bounds.width * 0.14, y: bounds.height * 0.13, width: bounds.width * 0.72, height: bounds.height * 0.09)
        let round = bar.height / 2
        NSColor.black.withAlphaComponent(0.55).setFill()
        NSBezierPath(roundedRect: bar.insetBy(dx: -2, dy: -2), xRadius: round + 2, yRadius: round + 2).fill()
        NSColor.white.withAlphaComponent(0.35).setFill()
        NSBezierPath(roundedRect: bar, xRadius: round, yRadius: round).fill()
        var done = bar
        done.size.width = max(bar.height, bar.width * (fraction ?? 0))
        NSColor.systemBlue.setFill()
        NSBezierPath(roundedRect: done, xRadius: round, yRadius: round).fill()
    }
}
