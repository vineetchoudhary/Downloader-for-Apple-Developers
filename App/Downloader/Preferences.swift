import Downloads
import Foundation

/// The choices in the Settings window.
///
/// Each is kept under its own name in the app's preferences. That also allows trying one out on the
/// command line, for example: -downloadFolder /some/folder
struct Preferences: Equatable {
    var downloadFolder = URL.downloadsDirectory
    var downloadsAtOnce = 5
    var connectionsPerFile = 16
    var limitsSpeed = false
    /// In megabytes per second.
    var speedLimit = 10.0
    var keepsMacAwake = true
    /// More options for aria2, one per line, as name=value.
    var aria2Options = ""

    init(from defaults: UserDefaults = .standard) {
        func isSet(_ key: String) -> Bool { defaults.object(forKey: key) != nil }
        if let path = defaults.string(forKey: "downloadFolder") {
            downloadFolder = URL(filePath: path, directoryHint: .isDirectory)
        }
        if isSet("downloadsAtOnce") { downloadsAtOnce = defaults.integer(forKey: "downloadsAtOnce") }
        if isSet("connectionsPerFile") { connectionsPerFile = defaults.integer(forKey: "connectionsPerFile") }
        if isSet("limitsSpeed") { limitsSpeed = defaults.bool(forKey: "limitsSpeed") }
        if isSet("speedLimit") { speedLimit = defaults.double(forKey: "speedLimit") }
        if isSet("keepsMacAwake") { keepsMacAwake = defaults.bool(forKey: "keepsMacAwake") }
        aria2Options = defaults.string(forKey: "aria2Options") ?? ""
    }

    /// Saves only what is different, so a value from the command line doesn't end up in the preferences.
    func save(replacing old: Preferences, in defaults: UserDefaults = .standard) {
        if downloadFolder != old.downloadFolder {
            defaults.set(downloadFolder.path(percentEncoded: false), forKey: "downloadFolder")
        }
        if downloadsAtOnce != old.downloadsAtOnce { defaults.set(downloadsAtOnce, forKey: "downloadsAtOnce") }
        if connectionsPerFile != old.connectionsPerFile { defaults.set(connectionsPerFile, forKey: "connectionsPerFile") }
        if limitsSpeed != old.limitsSpeed { defaults.set(limitsSpeed, forKey: "limitsSpeed") }
        if speedLimit != old.speedLimit { defaults.set(speedLimit, forKey: "speedLimit") }
        if keepsMacAwake != old.keepsMacAwake { defaults.set(keepsMacAwake, forKey: "keepsMacAwake") }
        if aria2Options != old.aria2Options { defaults.set(aria2Options, forKey: "aria2Options") }
    }

    /// The part that concerns the download list, within what aria2 allows.
    var downloadSettings: DownloadSettings {
        var settings = DownloadSettings()
        settings.downloadsAtOnce = max(1, downloadsAtOnce)
        settings.connectionsPerFile = min(max(1, connectionsPerFile), 16)
        settings.bytesPerSecond = limitsSpeed ? Int64(max(0.1, speedLimit) * 1_000_000) : nil
        settings.keepsMacAwake = keepsMacAwake
        settings.engineOptions = aria2Options
        return settings
    }
}
