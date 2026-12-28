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

    /// Whether the app has just been opened that way. Nobody asked for its window then.
    static var hasOpenedApp: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }
}
