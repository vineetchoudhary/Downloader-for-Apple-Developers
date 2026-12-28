import AppKit
import Downloads
import UserNotifications

/// Says when a download is complete or needs someone, while the app is in the background.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    /// Called with the download that a notification was about.
    var didClick: ((Download.ID) -> Void)?
    private var hasAsked = false

    private var center: UNUserNotificationCenter { .current() }

    override init() {
        super.init()
        center.delegate = self
    }

    /// Asks once, when the first download starts. By then it is clear what for.
    func askForPermission() {
        guard !hasAsked else { return }
        hasAsked = true
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func notify(about download: Download, in list: DownloadList) {
        guard !NSApp.isActive else { return }
        let content = UNMutableNotificationContent()
        content.sound = .default
        content.userInfo = ["download": download.id.uuidString]
        if let batch = download.batch {
            // One for all of them, when the last one is done.
            let files = list.downloads.filter { $0.batch == batch }
            guard !files.contains(where: \.isActive) else { return }
            let done = files.count(where: \.isFinished)
            content.title = batch.name
            content.body = done == files.count ? "All \(files.count) files are here." : "\(done) of \(files.count) files are here. The others need you."
        } else {
            content.title = download.name
            switch download.state {
            case .finished: content.body = download.unpackedItem == nil ? "The download is complete." : "The download is complete and unpacked."
            case .needsSignIn: content.body = "Sign in to continue this download."
            case .needsChoice, .hasFiles: content.body = "Choose which file to download."
            case .failed(let reason): content.body = reason
            default: return
            }
        }
        center.add(UNNotificationRequest(identifier: (download.batch?.id ?? download.id).uuidString, content: content, trigger: nil))
    }

    /// For anything that isn't about a download.
    func say(_ title: String, _ text: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = text
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard let id = (response.notification.request.content.userInfo["download"] as? String).flatMap(UUID.init) else { return }
        await MainActor.run { didClick?(id) }
    }
}
