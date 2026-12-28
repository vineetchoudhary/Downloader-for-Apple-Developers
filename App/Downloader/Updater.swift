import Observation
import Sparkle

/// Finds new versions on the project's GitHub page and installs them. Sparkle does the work, in windows of its own.
///
/// The Info.plist says where to look, and holds the public key. Sparkle refuses a list of versions or an update
/// that wasn't signed with the matching private key.
@Observable
final class Updater {
    /// False while it is already checking.
    private(set) var canCheck = false
    var checksAutomatically = false {
        didSet {
            if checksAutomatically != oldValue { controller.updater.automaticallyChecksForUpdates = checksAutomatically }
        }
    }

    /// Whether the app is quitting to open again as the new version.
    var isStartingAgain: Bool {
        get { watcher.isStartingAgain }
        set { watcher.isStartingAgain = newValue }
    }

    @ObservationIgnored private let watcher: Watcher
    @ObservationIgnored private let controller: SPUStandardUpdaterController
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    init() {
        watcher = Watcher()
        controller = SPUStandardUpdaterController(
            startingUpdater: Updater.isWanted, updaterDelegate: watcher, userDriverDelegate: nil
        )
        // Sparkle's own windows can change these too.
        observations = [
            controller.updater.observe(\.canCheckForUpdates, options: .initial) { [weak self] updater, _ in
                MainActor.assumeIsolated { self?.canCheck = updater.canCheckForUpdates }
            },
            controller.updater.observe(\.automaticallyChecksForUpdates, options: .initial) { [weak self] updater, _ in
                MainActor.assumeIsolated { self?.checksAutomatically = updater.automaticallyChecksForUpdates }
            },
        ]
    }

    func check() {
        controller.checkForUpdates(nil)
    }

    private final class Watcher: NSObject, SPUUpdaterDelegate {
        var isStartingAgain = false

        func updaterWillRelaunchApplication(_ updater: SPUUpdater) { isStartingAgain = true }
    }

    /// A build from Xcode shouldn't replace itself with a release. Tests use a feed on this Mac.
    private static var isWanted: Bool {
        #if DEBUG
        let feed = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") as? String
        return feed?.hasPrefix("http://127.0.0.1") == true
        #else
        return true
        #endif
    }
}
