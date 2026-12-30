import AppKit

/// Comes before the app itself, and lets it run only once. Two copies, such as one in Downloads and one in Applications, would
/// write over each other's files.
@main
enum Start {
    static func main() {
        if let other = otherCopy {
            if CFMessagePortCreateRemote(nil, nameWhileQuitting) != nil { wait(for: other) }
            if isRunning(other) { return show(other) }
        }
        DownloaderApp.main()
    }

    /// The copy that was here first, if there is one. Of two that start at the same moment, only one may give way.
    private static var otherCopy: NSRunningApplication? {
        let this = NSRunningApplication.current
        func start(of app: NSRunningApplication) -> (Date, pid_t) { (app.launchDate ?? .now, app.processIdentifier) }
        return NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier!)
            .first { $0 != this && ($0.isFinishedLaunching || start(of: $0) < start(of: this)) }
    }

    private static func isRunning(_ app: NSRunningApplication) -> Bool { kill(app.processIdentifier, 0) == 0 }

    /// Quitting takes a few seconds, because aria2 saves its progress first.
    private static func wait(for app: NSRunningApplication) {
        for _ in 0..<200 where isRunning(app) { usleep(100_000) }
    }

    /// Brings another copy to the front. If its window was closed, that opens it again.
    private static func show(_ app: NSRunningApplication) {
        guard let place = app.bundleURL else { return }
        let isDone = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: place, configuration: NSWorkspace.OpenConfiguration()) { @Sendable _, _ in isDone.signal() }
        _ = isDone.wait(timeout: .now() + 5)
    }

    // MARK: Quitting

    /// While the app is quitting, it can be found under this name. So a copy that starts just then knows that it's worth waiting.
    private static let nameWhileQuitting = "\(Bundle.main.bundleIdentifier!).quitting" as CFString
    private static var sign: CFMessagePort?

    static func noteQuitting() { sign = CFMessagePortCreateLocal(nil, nameWhileQuitting, { _, _, _, _ in nil }, nil, nil) }

    /// Opens the app once more, in the same way as this time. The new one waits until this one has ended.
    static func openAgain() {
        let arguments = ["-n", Bundle.main.bundlePath, "--args"] + CommandLine.arguments.dropFirst()
        _ = try? Process.run(URL(filePath: "/usr/bin/open"), arguments: arguments)
    }
}
