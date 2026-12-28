import AppKit
import Observation

/// Draws a bar onto the app's icon in the Dock while something is downloading.
final class DockProgress {
    private let progress: OverallProgress

    init(_ progress: OverallProgress) {
        self.progress = progress
        follow()
    }

    private func follow() {
        withObservationTracking { show(progress.fraction) } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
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
        view.fraction = fraction
        tile.contentView = view
        tile.display()
    }
}

private final class DockIcon: NSView {
    var fraction = 0.0

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage.draw(in: bounds)
        let bar = NSRect(x: bounds.width * 0.14, y: bounds.height * 0.13, width: bounds.width * 0.72, height: bounds.height * 0.09)
        let round = bar.height / 2
        NSColor.black.withAlphaComponent(0.55).setFill()
        NSBezierPath(roundedRect: bar.insetBy(dx: -2, dy: -2), xRadius: round + 2, yRadius: round + 2).fill()
        NSColor.white.withAlphaComponent(0.35).setFill()
        NSBezierPath(roundedRect: bar, xRadius: round, yRadius: round).fill()
        var done = bar
        done.size.width = max(bar.height, bar.width * fraction)
        NSColor.systemBlue.setFill()
        NSBezierPath(roundedRect: done, xRadius: round, yRadius: round).fill()
    }
}
