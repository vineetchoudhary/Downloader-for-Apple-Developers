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

    @ObservationIgnored private let controller = SPUStandardUpdaterController(
        startingUpdater: Updater.isWanted, updaterDelegate: nil, userDriverDelegate: nil
    )
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    init() {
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
