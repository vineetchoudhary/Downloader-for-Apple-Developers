import Downloads
import Sites
import SwiftUI

/// A setting that could help right now, and what has led to that.
struct Suggested: Equatable {
    let setting: Suggestion
    /// The archives that have started since, or the downloads that someone has paused.
    var downloads: [Download.ID] = []
    /// Whose files could get a folder.
    var site: Site?
}

extension AppModel {
    /// What the list suggests. It waits there for an answer, or until someone has changed the setting by hand.
    var suggestion: Suggested? { suggested.flatMap { isNeeded($0) ? $0 : nil } }

    private func isNeeded(_ suggested: Suggested) -> Bool {
        guard preferences.suggests else { return false }
        return switch suggested.setting {
        case .unpacking: !preferences.unpacksArchives
        case .siteFolder: canHaveFolder(suggested.site) && !preferences.sortsByKind
        case .sorting: !preferences.sortsByKind
        case .slowingDown: !preferences.limitsSpeed && suggested.downloads.contains { downloads[$0]?.state == .paused }
        case .openingAtLogin: !loginItem.isOn
        case .sleeping: preferences.whenDone == .nothing && !downloads.active.isEmpty
        }
    }

    /// Whether someone could choose a folder for this site in Settings, and hasn't yet.
    private func canHaveFolder(_ site: Site?) -> Bool {
        guard let site else { return false }
        return preferences.siteFolders[site.id.uuidString] == nil && sites.inSidebar.contains { $0.id == site.id }
    }

    private func suggest(_ new: Suggested) {
        guard suggestion == nil, isNeeded(new), preferences.answers.allow(new.setting) else { return }
        suggested = new
        AccessibilityNotification.Announcement(new.question).post()
    }

    // MARK: When

    /// Looks whether a setting could help with a download that has just started.
    func didStart(_ download: Download) {
        guard preferences.suggests else { return }
        watchTheClock()
        let site = sites.site(withID: download.siteID)
        let fitting = Suggestion.fitting(
            download, among: downloads.downloads, unpacksArchives: preferences.unpacksArchives, sortsByKind: preferences.sortsByKind,
            canHaveFolder: canHaveFolder(site)
        )
        if suggestion?.setting == .unpacking, fitting.contains(.unpacking) { suggested?.downloads.append(download.id) }
        if let setting = fitting.first(where: { preferences.answers.allow($0) }) {
            suggest(Suggested(setting: setting, downloads: [download.id], site: site))
        }
    }

    /// Once the downloads from the last time go on.
    func didOpen() {
        if hadToWait { suggest(Suggested(setting: .openingAtLogin)) }
        if !downloads.active.isEmpty { watchTheClock() }
    }

    /// Pauses everything. Whoever only needs the connection for something else can also let it go on slowly.
    func pauseAll() {
        let running = downloads.active.filter(\.canPause).map(\.id), speed = downloads.bytesPerSecond
        downloads.pauseAll()
        // Otherwise the limit wouldn't make a difference.
        if Double(speed) > preferences.speedLimit * 1_000_000 { suggest(Suggested(setting: .slowingDown, downloads: running)) }
    }

    /// Looks every minute whether the downloads will still be running at night.
    private func watchTheClock() {
        guard clock == nil else { return }
        clock = Task {
            repeat {
                // At first, nobody knows how fast they are.
                try? await Task.sleep(for: .seconds(60))
                if Suggestion.isForTheNight(timeLeft: downloads.timeLeft) { suggest(Suggested(setting: .sleeping)) }
            } while !downloads.active.isEmpty
            clock = nil
        }
    }

    // MARK: Answers

    func answer(_ answer: Suggestion.Answers.Answer) {
        guard let suggestion else { return }
        suggested = nil
        preferences.answers.note(answer, to: suggestion.setting)
        switch answer {
        case .yes: follow(suggestion)
        case .notNow: break
        case .never: say("You can still turn this on in Settings.")
        }
    }

    private func follow(_ suggestion: Suggested) {
        switch suggestion.setting {
        case .unpacking:
            preferences.unpacksArchives = true
            // A small one is often here before anyone has read the question.
            downloads.unpack(suggestion.downloads)
        case .siteFolder:
            guard let site = suggestion.site else { return }
            let folder = preferences.downloadFolder.appending(component: safeFileName(site.name), directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            setFolder(folder.path(percentEncoded: false), for: site)
        case .sorting: preferences.sortsByKind = true
        case .slowingDown:
            preferences.limitsSpeed = true
            downloads.resume(suggestion.downloads)
        case .openingAtLogin:
            loginItem.set(true)
            if let problem = loginItem.problem {
                notice = Notice(title: "The app can't open at login.", text: problem)
                return
            }
            if loginItem.needsApproval { LoginItem.openSystemSettings() }
        case .sleeping: setWhenDone(.sleep)
        }
        say(suggestion.outcome)
    }
}

/// Suggests a setting above the list. It doesn't get in the way of anything.
struct SuggestionCard: View {
    let suggestion: Suggested
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: suggestion.symbol)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(suggestion.question).font(.headline)
                Text(suggestion.explanation(in: app.preferences))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack {
                    Button(suggestion.action) { app.answer(.yes) }
                        .buttonStyle(.borderedProminent)
                    Button("Not Now") { app.answer(.notNow) }
                        .help("Ask again in a week at the earliest")
                    Button("Don't Ask Again") { app.answer(.never) }
                }
                .buttonBorderShape(.capsule)
                .padding(.top, 8)
            }
            // With a fixed size, the narrowest column would decide how high the window has to be, and nothing would fit into it.
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(.tint.opacity(0.09), in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Suggestion")
    }
}

extension Suggested {
    fileprivate var symbol: String {
        switch setting {
        case .unpacking: "zipper.page"
        case .siteFolder: site?.symbol ?? "folder"
        case .sorting: "folder"
        case .slowingDown: "tortoise"
        case .openingAtLogin: "power"
        case .sleeping: "moon"
        }
    }

    fileprivate var question: String {
        switch setting {
        case .unpacking: "Unpack archives automatically?"
        case .siteFolder: "Keep files from \(site?.name ?? "this site") in a folder of their own?"
        case .sorting: "Sort files into folders by type?"
        case .slowingDown: "Go on slowly instead of pausing?"
        case .openingAtLogin: "Open the app when you log in?"
        case .sleeping: "Let your Mac sleep when everything is done?"
        }
    }

    fileprivate func explanation(in preferences: Preferences) -> String {
        switch setting {
        case .unpacking: "ZIP, 7z and tar files are then unpacked as soon as they are here. The archive goes to the Trash."
        case .siteFolder:
            "New ones then go to a folder called \(safeFileName(site?.name ?? "")), inside of \(FileManager.default.displayName(atPath: preferences.downloadFolder.path(percentEncoded: false)))."
        case .sorting: "New videos then go to a folder called Videos, archives to one called Archives, and so on."
        case .slowingDown:
            "With a limit of \(preferences.speedLimit.formatted()) MB/s for all downloads together, there is room for a call or a film."
        case .openingAtLogin:
            "After the restart, your downloads waited until you opened the app. This way, they go on by themselves."
        case .sleeping: "This takes a while, and your Mac stays awake until then. In Settings, under Schedule, you can also let it shut down."
        }
    }

    fileprivate var action: String {
        switch setting {
        case .unpacking: "Unpack Automatically"
        case .siteFolder: "Make a Folder"
        case .sorting: "Sort by Type"
        case .slowingDown: "Limit the Speed"
        case .openingAtLogin: "Open at Login"
        case .sleeping: "Sleep When Done"
        }
    }

    /// What is different after a yes.
    fileprivate var outcome: String {
        switch setting {
        case .unpacking: "From now on, archives are unpacked."
        case .siteFolder: "From now on, files from \(site?.name ?? "this site") have their own folder."
        case .sorting: "From now on, new files are sorted by type."
        case .slowingDown: "Downloads go on slowly. To change that, click the turtle at the top."
        case .openingAtLogin: "From now on, the app opens at login."
        case .sleeping: "Your Mac goes to sleep when everything is done."
        }
    }
}
