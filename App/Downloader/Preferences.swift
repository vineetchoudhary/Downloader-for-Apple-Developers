import Downloads
import Foundation
import Sites

/// The choices in the Settings window.
///
/// Each is kept under its own name in the app's preferences. That also allows trying one out on the
/// command line, for example: -downloadFolder /some/folder
struct Preferences: Equatable {
    enum MenuBarIcon: String { case always, whileDownloading, never }

    var downloadFolder = URL.downloadsDirectory
    var downloadsAtOnce = 5
    var connectionsPerFile = 16
    var keepsMacAwake = true
    var unpacksXcode = true
    var unpacksArchives = false
    var triesAgain = true
    var notifies = true
    var menuBarIcon = MenuBarIcon.whileDownloading
    /// More options for aria2, one per line, as name=value.
    var aria2Options = ""
    /// In the sidebar.
    var siteOrder = SiteList.Order.name
    /// For sites whose files go somewhere else, by the site's ID.
    var siteFolders: [String: String] = [:]
    /// Whether the app suggests settings that could help.
    var suggests = true
    /// What someone has said to that so far.
    var answers = Suggestion.Answers()
    /// Whether other files go to a folder for their kind.
    var sortsByKind = false
    /// Where those are, if someone chose another one than the usual. Empty for kinds that aren't sorted.
    var kindFolders: [String: String] = [:]

    var whenDone = WhenDone.nothing
    /// The name of the one to run when everything is done.
    var shortcut = ""

    var hasQuietHours = false
    /// In minutes after midnight.
    var quietStart = 8 * 60
    var quietEnd = 18 * 60
    var quietOnlyOnWeekdays = false
    var quietPauses = false
    /// In megabytes per second. Someone can type any number, but only some make sense.
    var quietSpeed = 2.0 { didSet { quietSpeed = Self.sensible(quietSpeed) } }

    init(from defaults: UserDefaults = .standard) {
        func isSet(_ key: String) -> Bool { defaults.object(forKey: key) != nil }
        if let path = defaults.string(forKey: "downloadFolder") {
            downloadFolder = URL(filePath: path, directoryHint: .isDirectory)
        }
        if isSet("downloadsAtOnce") { downloadsAtOnce = defaults.integer(forKey: "downloadsAtOnce") }
        if isSet("connectionsPerFile") { connectionsPerFile = defaults.integer(forKey: "connectionsPerFile") }
        if isSet("keepsMacAwake") { keepsMacAwake = defaults.bool(forKey: "keepsMacAwake") }
        if isSet("unpacksXcode") { unpacksXcode = defaults.bool(forKey: "unpacksXcode") }
        unpacksArchives = defaults.bool(forKey: "unpacksArchives")
        if isSet("triesAgain") { triesAgain = defaults.bool(forKey: "triesAgain") }
        if isSet("notifies") { notifies = defaults.bool(forKey: "notifies") }
        menuBarIcon = defaults.string(forKey: "menuBarIcon").flatMap(MenuBarIcon.init) ?? menuBarIcon
        aria2Options = defaults.string(forKey: "aria2Options") ?? ""
        siteOrder = defaults.string(forKey: "siteOrder").flatMap(SiteList.Order.init) ?? siteOrder
        siteFolders = defaults.dictionary(forKey: "siteFolders") as? [String: String] ?? [:]
        if isSet("suggests") { suggests = defaults.bool(forKey: "suggests") }
        answers = Suggestion.Answers(dates: defaults.dictionary(forKey: "suggestions") as? [String: Date] ?? [:])
        sortsByKind = defaults.bool(forKey: "sortsByKind")
        kindFolders = defaults.dictionary(forKey: "kindFolders") as? [String: String] ?? [:]
        whenDone = defaults.string(forKey: "whenDone").flatMap(WhenDone.init) ?? whenDone
        shortcut = defaults.string(forKey: "shortcut") ?? ""
        hasQuietHours = defaults.bool(forKey: "hasQuietHours")
        if isSet("quietStart") { quietStart = defaults.integer(forKey: "quietStart") }
        if isSet("quietEnd") { quietEnd = defaults.integer(forKey: "quietEnd") }
        quietOnlyOnWeekdays = defaults.bool(forKey: "quietOnlyOnWeekdays")
        quietPauses = defaults.bool(forKey: "quietPauses")
        if isSet("quietSpeed") { quietSpeed = Self.sensible(defaults.double(forKey: "quietSpeed")) }
    }

    /// From 100 KB to 10 GB per second. No connection is faster, and a much bigger number would crash the app.
    private static func sensible(_ speed: Double) -> Double { min(max(0.1, speed), 10_000) }

    /// Saves only what is different, so a value from the command line doesn't end up in the preferences.
    func save(replacing old: Preferences, in defaults: UserDefaults = .standard) {
        if downloadFolder != old.downloadFolder {
            defaults.set(downloadFolder.path(percentEncoded: false), forKey: "downloadFolder")
        }
        if downloadsAtOnce != old.downloadsAtOnce { defaults.set(downloadsAtOnce, forKey: "downloadsAtOnce") }
        if connectionsPerFile != old.connectionsPerFile { defaults.set(connectionsPerFile, forKey: "connectionsPerFile") }
        if keepsMacAwake != old.keepsMacAwake { defaults.set(keepsMacAwake, forKey: "keepsMacAwake") }
        if unpacksXcode != old.unpacksXcode { defaults.set(unpacksXcode, forKey: "unpacksXcode") }
        if unpacksArchives != old.unpacksArchives { defaults.set(unpacksArchives, forKey: "unpacksArchives") }
        if triesAgain != old.triesAgain { defaults.set(triesAgain, forKey: "triesAgain") }
        if notifies != old.notifies { defaults.set(notifies, forKey: "notifies") }
        if menuBarIcon != old.menuBarIcon { defaults.set(menuBarIcon.rawValue, forKey: "menuBarIcon") }
        if aria2Options != old.aria2Options { defaults.set(aria2Options, forKey: "aria2Options") }
        if siteOrder != old.siteOrder { defaults.set(siteOrder.rawValue, forKey: "siteOrder") }
        if siteFolders != old.siteFolders { defaults.set(siteFolders, forKey: "siteFolders") }
        if suggests != old.suggests { defaults.set(suggests, forKey: "suggests") }
        if answers != old.answers { defaults.set(answers.dates, forKey: "suggestions") }
        if sortsByKind != old.sortsByKind { defaults.set(sortsByKind, forKey: "sortsByKind") }
        if kindFolders != old.kindFolders { defaults.set(kindFolders, forKey: "kindFolders") }
        if whenDone != old.whenDone { defaults.set(whenDone.rawValue, forKey: "whenDone") }
        if shortcut != old.shortcut { defaults.set(shortcut, forKey: "shortcut") }
        if hasQuietHours != old.hasQuietHours { defaults.set(hasQuietHours, forKey: "hasQuietHours") }
        if quietStart != old.quietStart { defaults.set(quietStart, forKey: "quietStart") }
        if quietEnd != old.quietEnd { defaults.set(quietEnd, forKey: "quietEnd") }
        if quietOnlyOnWeekdays != old.quietOnlyOnWeekdays { defaults.set(quietOnlyOnWeekdays, forKey: "quietOnlyOnWeekdays") }
        if quietPauses != old.quietPauses { defaults.set(quietPauses, forKey: "quietPauses") }
        if quietSpeed != old.quietSpeed { defaults.set(quietSpeed, forKey: "quietSpeed") }
    }

    /// Up to 3.2.0, there was another speed limit that applied at all times. Whoever used it gets a schedule for the whole day,
    /// unless they have one for certain hours already.
    static func replaceOldSpeedLimit(in defaults: UserDefaults = .standard) {
        guard defaults.bool(forKey: "limitsSpeed") else { return }
        let old = Preferences(from: defaults)
        let limit = defaults.object(forKey: "speedLimit") == nil ? 10 : defaults.double(forKey: "speedLimit")
        var new = old
        // The same time twice means no hours at all.
        if old.hasQuietHours, old.quietStart != old.quietEnd {
            // The lower one of the two counted.
            new.quietSpeed = min(limit, old.quietSpeed)
        } else {
            new.hasQuietHours = true
            (new.quietStart, new.quietEnd) = (0, 24 * 60 - 1)
            new.quietOnlyOnWeekdays = false
            new.quietPauses = false
            new.quietSpeed = limit
        }
        new.save(replacing: old, in: defaults)
        for name in ["limitsSpeed", "speedLimit"] { defaults.removeObject(forKey: name) }
    }

    /// The part that concerns the download list, within what aria2 allows.
    var downloadSettings: DownloadSettings {
        var settings = DownloadSettings()
        settings.downloadsAtOnce = max(1, downloadsAtOnce)
        settings.connectionsPerFile = min(max(1, connectionsPerFile), 16)
        if hasQuietHours {
            settings.quietHours = QuietHours(
                from: quietStart, to: quietEnd, onlyOnWeekdays: quietOnlyOnWeekdays,
                effect: quietPauses ? .pause : .slowDown(bytesPerSecond: Int64(quietSpeed * 1_000_000))
            )
        }
        settings.keepsMacAwake = keepsMacAwake
        settings.unpacksXcode = unpacksXcode
        settings.unpacksArchives = unpacksArchives
        settings.triesAgain = triesAgain
        settings.engineOptions = aria2Options
        if sortsByKind {
            settings.kindFolders = Dictionary(uniqueKeysWithValues: FileKind.allCases.compactMap { kind in
                folder(for: kind).map { (kind, $0) }
            })
        }
        return settings
    }

    /// Where files of a kind go when they are sorted. Nil for the same folder as all others.
    func folder(for kind: FileKind) -> URL? {
        switch kindFolders[kind.rawValue] {
        case nil: downloadFolder.appending(component: kind.folderName, directoryHint: .isDirectory)
        case ""?: nil
        case let path?: URL(filePath: path, directoryHint: .isDirectory)
        }
    }

    /// Whether downloads of all sorts go to this place: the usual folder, the one of a site, or the one for a kind of file.
    func isForDownloads(_ place: URL) -> Bool {
        let folders = [.downloadsDirectory, downloadFolder] + siteFolders.values.map { URL(filePath: $0) }
            + FileKind.allCases.compactMap(folder)
        return folders.contains { $0.standardizedFileURL.pathComponents == place.standardizedFileURL.pathComponents }
    }
}
