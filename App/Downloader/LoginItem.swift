import AppKit
import Observation
import ServiceManagement

/// Whether the app opens by itself when someone logs in. macOS keeps track of that, and people can change it in
/// System Settings.
@Observable
final class LoginItem {
    private(set) var isOn = false
    /// Whether macOS waits for someone to allow it.
    private(set) var needsApproval = false
    private(set) var problem: String?

    init() { update() }

    func update() {
        let status = SMAppService.mainApp.status
        isOn = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }

    func set(_ isWanted: Bool) {
        do {
            problem = nil
            if isWanted { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            problem = error.localizedDescription
        }
        update()
    }

    static func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }

    /// When someone logged in. Nil if macOS doesn't say.
    static var date: Date? {
        func text(_ letters: some Any) -> String { withUnsafeBytes(of: letters) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }
        setutxent()
        defer { endutxent() }
        var date: Date?
        while let entry = getutxent()?.pointee {
            // The windows of the Terminal are in this list, too.
            guard Int32(entry.ut_type) == USER_PROCESS, text(entry.ut_line) == "console", text(entry.ut_user) == NSUserName() else { continue }
            date = Date(timeIntervalSince1970: TimeInterval(entry.ut_tv.tv_sec))
        }
        return date
    }

    /// Whether the app has just been opened that way. Nobody asked for its window then.
    static var hasOpenedApp: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }
}
