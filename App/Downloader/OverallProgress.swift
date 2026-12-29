import Downloads
import Observation

/// How much of everything under way has arrived, for the icons in the Dock and the menu bar.
///
/// The list changes several times a second. This changes only when there is something new to draw.
@Observable
final class OverallProgress {
    /// Whether anything is under way, or will go on by itself.
    private(set) var isActive = false
    /// Whether anything waits for someone to resume it.
    private(set) var isPaused = false
    /// In steps of one percent. Nil if nothing is on its way, or if nobody knows how much there is.
    private(set) var fraction: Double?
    @ObservationIgnored private let list: DownloadList

    init(of list: DownloadList) {
        self.list = list
        follow()
    }

    private func follow() {
        let (isActive, isPaused, fraction) = withObservationTracking(measure) { [weak self] in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                self?.follow()
            }
        }
        if self.isActive != isActive { self.isActive = isActive }
        if self.isPaused != isPaused { self.isPaused = isPaused }
        if self.fraction != fraction { self.fraction = fraction }
    }

    private func measure() -> (isActive: Bool, isPaused: Bool, fraction: Double?) {
        let active = list.active
        let known = active.filter { $0.bytesTotal != nil && $0.state != .scheduled }
        let total = known.reduce(0) { $0 + ($1.bytesTotal ?? 0) }
        let done = known.reduce(0) { $0 + $1.bytesDone }
        return (
            !active.isEmpty, list.downloads.contains { $0.state == .paused },
            total > 0 ? min(1, (Double(done) / Double(total) * 100).rounded() / 100) : nil
        )
    }
}
