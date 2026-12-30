import AppKit
import Downloads
import Engine
import Observation
import Sites

/// What the window shows, and what its controls do.
@Observable
final class AppModel {
    enum Selection: Hashable {
        case all, active, finished
        case site(Site.ID)
    }

    /// Several files, for someone to choose from.
    struct Choice: Identifiable {
        let id = UUID()
        let list: FileList
        let site: Site?
        /// The download that turned out to be this list, if any.
        var download: Download.ID?
        /// Whether the sheet opens by itself, right after someone pasted the link.
        var isNew = false
    }

    /// For the action in Shortcuts, which has no window to get it from.
    static weak var current: AppModel?

    /// Something that would get lost.
    struct Question {
        let downloads: [Download.ID]
        let title, explanation, action: String
    }

    /// Files that aren't where they were saved.
    struct Missing {
        let name: String
        /// Those that aren't there in any form, so that someone may want them again.
        let downloads: [Download.ID]
        /// What was in the archive, if only that is still there.
        var contents: String?
        /// The disk they were saved on, if only that isn't connected.
        let disk: String?
    }

    /// Something that didn't work, and why.
    struct Notice {
        let title, text: String
    }

    /// Something that has just been done, or is being done, and can't be seen anywhere else.
    struct Hint: Equatable {
        let text: String
        var isBusy = false
    }

    /// A file to compare with a checksum. Without the file, the download is still on its way.
    struct Check: Identifiable {
        let id = UUID()
        let file: URL?
        var download: Download.ID?
    }

    var selection: Selection? = .all {
        didSet {
            if selection != waiting.map({ .site($0.site) }) { waiting = nil }
            // Whoever comes back after a while gets the list again, if it is there by then.
            if selection != oldValue, case .site(let id) = selection, let since = missingLists[id], since.timeIntervalSinceNow < -600 {
                showList(of: id)
            }
        }
    }
    /// The selected rows of the list, which are downloads and batches.
    var selected: Set<UUID> = []
    /// What someone searches for in the list.
    var query = ""
    /// Whether the window shows the list. It can also show a site, or be closed.
    var showsList = false
    var preferences: Preferences {
        didSet {
            preferences.save(replacing: oldValue)
            downloads.settings = preferences.downloadSettings
        }
    }
    let sites: SiteList
    let downloads: DownloadList
    let progress: OverallProgress
    let finisher = Finisher()
    let loginItem = LoginItem()
    let lists: SavedLists
    /// What the sheet shows, if it is open.
    var choice: Choice?
    /// What the app wants to know before it removes downloads.
    var question: Question?
    var missing: Missing?
    /// Finished files that someone has moved or deleted. The rows look for them, in the background.
    private(set) var gone: Set<Download.ID> = []
    var notice: Notice?
    /// The stopped download that is about to get another link.
    var renewing: Download?
    var check: Check?
    /// A command for the Terminal that has someone's sign-in in it, so the app asks before it copies that.
    var command: CurlCommand?
    /// It goes away by itself.
    private(set) var hint: Hint?
    /// What the Settings window shows. It opens with the first topic, unless something leads to another one.
    var settingsTopic = SettingsView.Topic.general
    /// The last setting that the app has suggested. What becomes of it is in Suggestions.swift.
    var suggested: Suggested?
    /// Whether downloads had to wait after a restart until someone opened the app.
    let hadToWait: Bool
    @ObservationIgnored var clock: Task<Void, Never>?
    /// The file that Quick Look shows, and those that someone can go on to.
    var preview: URL?
    var previews: [URL] = []
    /// Sites that show their own pages instead of the list of versions.
    private(set) var openWebsites: Set<Site.ID> = []
    /// Those that only do so because the list couldn't be loaded, and since when.
    private(set) var missingLists: [Site.ID: Date] = [:]

    @ObservationIgnored private let notifier = Notifier()
    @ObservationIgnored private var browsers: [Site.ID: SiteBrowser] = [:]
    /// Where the next visit of a site begins, if not at its start page.
    @ObservationIgnored private var nextPages: [Site.ID: URL] = [:]
    /// The download that a site's page was opened for. What is chosen there takes its place.
    @ObservationIgnored private var waiting: (download: Download.ID, site: Site.ID)?
    /// Downloads whose files someone wants to choose again, while the app gets the list of them once more.
    @ObservationIgnored private var choosingAgain: Set<Download.ID> = []
    @ObservationIgnored private var hiding: Task<Void, Never>?
    /// Brings the window to the front, even if it was closed. Only views and menus can do that, so the menus lend this.
    @ObservationIgnored var openWindow: () -> Void = {}

    init() {
        let folder = UserDefaults.standard.dataFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Preferences.replaceOldSpeedLimit()
        let preferences = Preferences()
        self.preferences = preferences
        sites = SiteList(builtIn: Site.builtIn + Site.forTesting, savedAt: folder.appending(path: "Sites.json"))
        lists = SavedLists(in: folder.appending(path: "Lists", directoryHint: .isDirectory))
        let file = folder.appending(path: "Downloads.json")
        // The app saves the list again in a moment.
        let lastSaved = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        downloads = DownloadList(
            engine: DownloadEngine(program: Bundle.main.bundleURL.appending(path: "Contents/Helpers/aria2c")),
            sites: sites, settings: preferences.downloadSettings, savedAt: file
        )
        hadToWait = !downloads.active.isEmpty && Suggestion.hasWaited(since: lastSaved, login: LoginItem.date)
        progress = OverallProgress(of: downloads)
        if let site = Site.forTesting.first { selection = .site(site.id) }
        downloads.didStart = { [weak self] in self?.didStart($0) }
        downloads.didStop = { [weak self] in self?.didStop($0) }
        downloads.didContinue = { [weak self] in self?.say("“\($0.name)” continues with this link.") }
        downloads.didFinishAll = { [weak self] in self?.didFinishAll() }
        notifier.didClick = { [weak self] in self?.open(fromNotification: $0) }
    }

    // MARK: Downloads

    var canResume: Bool { downloads.downloads.contains { $0.state == .paused } }

    var showsMenuBarIcon: Bool {
        switch preferences.menuBarIcon {
        case .always: true
        case .whileDownloading: progress.isActive || progress.isPaused
        case .never: false
        }
    }

    /// Those that the list shows, going by what is selected in the sidebar and what someone searches for.
    var listed: [Download] {
        let all = switch selection {
        case .active: downloads.active
        case .finished: downloads.downloads.filter(\.isFinished)
        default: downloads.downloads
        }
        if query.isEmpty { return all }
        var isFound: [Download.Batch.ID: Bool] = [:]
        return all.filter { download in
            guard let batch = download.batch else { return isWanted([download.name] + places(of: download)) }
            if isFound[batch.id] == nil { isFound[batch.id] = isWanted(batch, from: download) }
            // Of all other groups, only the files that fit are in the list.
            return isFound[batch.id] == true || isWanted([download.name])
        }
    }

    /// Whether the search is for a group as a whole.
    ///
    /// - Parameter download: One of its files.
    func isWanted(_ batch: Download.Batch, from download: Download) -> Bool { isWanted([batch.name] + places(of: download)) }

    /// Whether the search is for one of these.
    private func isWanted(_ texts: [String]) -> Bool {
        query.isEmpty || texts.contains { $0.localizedStandardContains(query) }
    }

    /// Where a download is from.
    private func places(of download: Download) -> [String] { [source(of: download), download.link.shortHost] }

    /// For whatever the list has to ask or say. It can't while the window shows a site.
    func showDownloads() {
        if case .site = selection { selection = .all }
    }

    /// The downloads in the selected rows, as long as the list is what the window shows.
    var chosen: Chosen { Chosen(rows: showsList ? selected : [], in: self) }

    /// Downloads every link in some text. Returns false if there is none.
    func download(_ text: String) -> Bool { add(webLinks(in: text)) }

    /// Downloads links, and what files with a link in them lead to. Returns false if there are none.
    @discardableResult
    func download(_ things: [URL]) -> Bool {
        add(things.compactMap { $0.isFileURL ? $0.linkInside : $0 }.compactMap(webLink))
    }

    private func add(_ links: [URL]) -> Bool {
        // The newest is on top, so the first link has to come last.
        for link in links.reversed() {
            let site = sites.site(for: link)
            downloads.add(link, to: folder(for: site), isSorted: !hasOwnFolder(site))
        }
        if links.isEmpty { return false }
        if selection != .active { selection = .all }
        if preferences.notifies { notifier.askForPermission() }
        return true
    }

    /// Takes what someone drops on the window: links, or a file, to look at its checksum.
    func take(_ things: [URL]) {
        guard !download(things), let file = things.first(where: \.isFile)?.resolvingSymlinksInPath() else { return }
        let known = downloads.downloads.first { $0.name == file.lastPathComponent && $0.file?.resolvingSymlinksInPath() == file }
        check = Check(file: file, download: known?.id)
    }

    /// Copies a command that gets a file in the Terminal, or on another computer.
    func copyCommand(for download: Download) {
        // The site may take its time, and until then the clipboard has something else on it.
        let busy = Hint(text: "Preparing the command…", isBusy: true)
        show(busy)
        Task {
            defer { if hint == busy { hint = nil } }
            do {
                let command = try await downloads.curlCommand(for: download.id)
                if command.hasSignIn { self.command = command } else { copy(command) }
            } catch {
                notice = Notice(title: "There is no command for this download.", text: error.localizedDescription)
            }
        }
    }

    func copy(_ command: CurlCommand) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command.text, forType: .string)
        // Apps that keep everything that was copied leave this out.
        if command.hasSignIn { NSPasteboard.general.setString("", forType: .init("org.nspasteboard.ConcealedType")) }
        say("Command copied. Paste it into the Terminal.")
    }

    /// Shows something for a moment.
    func say(_ text: String) { show(Hint(text: text)) }

    private func show(_ hint: Hint) {
        self.hint = hint
        AccessibilityNotification.Announcement(hint.text).post()
        hiding?.cancel()
        if hint.isBusy { return }
        hiding = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self.hint = nil }
        }
    }

    /// Looks which of these files are still there.
    func lookFor(_ downloads: [Download]) async {
        let missing = await downloads.gone()
        guard !Task.isCancelled else { return }
        let gone = gone.subtracting(downloads.map(\.id)).union(missing)
        if gone != self.gone { self.gone = gone }
    }

    /// Where files from a site go.
    func folder(for site: Site?) -> URL {
        site.flatMap { preferences.siteFolders[$0.id.uuidString] }.map { URL(filePath: $0, directoryHint: .isDirectory) }
            ?? preferences.downloadFolder
    }

    /// Whether someone chose a folder for a site. Then its files aren't sorted.
    private func hasOwnFolder(_ site: Site?) -> Bool {
        site.map { preferences.siteFolders[$0.id.uuidString] != nil } ?? false
    }

    private func didStop(_ download: Download) {
        if download.state == .hasFiles, choice == nil, NSApp.isActive {
            chooseFiles(for: download, isNew: choosingAgain.remove(download.id) == nil)
        }
        if preferences.notifies { notifier.notify(about: download, in: downloads) }
    }

    private func didFinishAll() {
        switch preferences.whenDone {
        case .nothing: break
        case .runShortcut where preferences.shortcut.isEmpty:
            notifier.say("No shortcut has run.", "Choose one in Settings, under Schedule.")
        case .runShortcut:
            let name = preferences.shortcut
            Task { if let problem = await Finisher.runShortcut(name) { notifier.say("“\(name)” didn't run.", problem) } }
        case .sleep, .shutDown:
            finisher.countDown(to: preferences.whenDone) { [weak self] in
                self?.downloads.active.isEmpty == true
            } didAnswer: { [weak self] in
                // Once is enough. Nobody wants this again tomorrow, after a small file.
                self?.preferences.whenDone = .nothing
            }
        }
    }

    /// Changes what happens once everything is done.
    func setWhenDone(_ action: WhenDone) {
        let isNew = action != preferences.whenDone
        preferences.whenDone = action
        if isNew, finisher.isCountingDown {
            // Everything is done already, so this is about now. A shortcut would run without a countdown, so it waits
            // for the next time.
            finisher.stop()
            if action != .runShortcut { didFinishAll() }
        }
        guard action == .shutDown else { return }
        // Better now than in the middle of the night.
        Task {
            if await !Finisher.askToShutDown(), preferences.whenDone == .shutDown {
                setWhenDone(.nothing)
                Finisher.explainWhyNot()
            }
        }
    }

    private func open(fromNotification id: Download.ID) {
        NSApp.activate()
        guard let download = downloads[id] else { return }
        if let file = download.item, file.exists, download.batch == nil {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } else {
            selection = .all
            openWindow()
        }
    }

    // MARK: Several files

    /// Shows what is behind a link that stands for several files.
    func chooseFiles(for download: Download, isNew: Bool = false) {
        if let list = downloads.fileLists[download.id] {
            choice = Choice(list: list, site: sites.site(withID: download.siteID), download: download.id, isNew: isNew)
        } else {
            // It was forgotten when the app quit. The sheet opens as soon as it is here again.
            choosingAgain.insert(download.id)
            downloads.resume(download.id)
        }
    }

    /// Shows the files that someone can choose from on a site's page.
    func chooseFiles(from list: FileList, on site: Site) {
        let waiting = waiting.flatMap { $0.site == site.id ? downloads[$0.download] : nil }
        // They take the place of a link to that page. A file that only waits for a sign-in stays, because it may be
        // partly here.
        choice = Choice(list: list, site: site, download: waiting?.state == .needsChoice ? waiting?.id : nil)
    }

    /// Whether a single file goes to the others of its kind. It doesn't if it belongs in a folder with other files.
    func isSorted(_ choice: Choice) -> Bool { choice.list.folder == nil && !hasOwnFolder(choice.site) }

    /// - Parameter isOwnFolder: Whether the folder is only for these files.
    func add(_ files: [FileList.File], from choice: Choice, in folder: URL, isOwnFolder: Bool) {
        downloads.add(
            files, from: choice.list, on: choice.site, to: folder, isOwnFolder: isOwnFolder, isSorted: isSorted(choice), for: choice.download
        )
        self.choice = nil
        selection = .all
        if preferences.notifies { notifier.askForPermission() }
    }

    func cancel(_ choice: Choice) {
        self.choice = nil
        if choice.isNew, let download = choice.download { downloads.remove(download) }
    }

    func add(_ version: SoftwareVersion, from site: Site) {
        let list = FileList(title: version.name, files: [version.file])
        downloads.add([version.file], from: list, on: site, to: folder(for: site), isSorted: !hasOwnFolder(site))
        selection = .all
        if preferences.notifies { notifier.askForPermission() }
    }

    /// The name of the site that a download is from, or else its address.
    func source(of download: Download) -> String {
        sites.site(withID: download.siteID)?.name ?? download.link.readableHost
    }

    /// Opens the page behind a download that needs someone to sign in or to choose a file.
    func openPage(for download: Download) {
        let site = sites.site(withID: download.siteID) ?? sites.site(for: download.link) ?? sites.add(
            Site(name: download.link.shortHost, homePage: URL(string: "/", relativeTo: download.link)!.absoluteURL)
        )
        browser(for: site, startingAt: download.link, toSignIn: download.state == .needsSignIn)
        showWebsite(of: site.id)
        waiting = (download.id, site.id)
        selection = .site(site.id)
    }

    func openFolder(for site: Site? = nil) {
        let folder = folder(for: site)
        if NSWorkspace.shared.open(folder) { return }
        notice = Notice(
            title: "The folder “\(folder.lastPathComponent)” isn't there.",
            text: "If it's on another disk, connect that first. Otherwise, the next download makes it again."
        )
        // This can come from the menu bar.
        showDownloads()
        openWindow()
    }

    // MARK: Sites

    /// Those in the sidebar, sorted the way someone wants them.
    var sitesInOrder: [Site] { sites.inSidebar(by: preferences.siteOrder) }

    /// The browser for a site. It stays open in the background, so you find the page as you left it.
    @discardableResult
    func browser(for site: Site, startingAt page: URL? = nil, toSignIn: Bool = false) -> SiteBrowser {
        if let browser = browsers[site.id] {
            if let page {
                browser.open(page, toSignIn: toSignIn)
            } else if browser.address == nil, !browser.view.isLoading {
                // The first page never came, for example because this Mac was offline.
                let download = waiting.flatMap { $0.site == site.id ? downloads[$0.download] : nil }
                browser.open(download?.link ?? nextPages[site.id] ?? site.homePage, toSignIn: download?.state == .needsSignIn)
            }
            return browser
        }
        let browser = SiteBrowser(site: site, in: sites) { [weak self] in self?.start($0, startedAs: $1, from: site) }
        browsers[site.id] = browser
        browser.open(page ?? nextPages[site.id] ?? site.homePage, toSignIn: toSignIn)
        return browser
    }

    /// - Parameter page: Where the next visit begins. Nil for the start page.
    private func closeBrowser(of site: Site.ID, before page: URL? = nil) {
        browsers[site] = nil
        nextPages[site] = page
    }

    /// Shows a site's own pages, even if the app has a list for it.
    func showWebsite(of site: Site.ID) {
        openWebsites.insert(site)
        missingLists[site] = nil
    }

    /// Shows the app's list for a site again.
    func showList(of site: Site.ID) {
        openWebsites.remove(site)
        missingLists[site] = nil
    }

    /// Opens a site's own page because the list couldn't be loaded.
    ///
    /// - Parameter device: The one that the list was for, if any.
    /// - Returns: False if the page isn't there either, for example because this Mac is offline.
    func replaceList(of site: Site, for device: AppleDevice?) async -> Bool {
        // Each device has a page of its own.
        for page in [device.map { site.homePage.appending(component: $0.identifier) }, site.homePage].compactMap(\.self) {
            guard await sites.canOpen(page), !Task.isCancelled else { continue }
            // Someone may have left a page open there.
            if device != nil || browsers[site.id]?.address == nil { browser(for: site, startingAt: page) }
            showWebsite(of: site.id)
            missingLists[site.id] = .now
            return true
        }
        return false
    }

    private func start(_ file: RemoteFile, startedAs own: BrowserDownload?, from site: Site) {
        let waiting = waiting?.site == site.id ? waiting?.download : nil
        downloads.add(file, startedAs: own, from: site, to: folder(for: site), isSorted: !hasOwnFolder(site), for: waiting)
        // Whoever has gone on to something else stays there.
        if selection == .site(site.id) { selection = .all }
        // The page was only open to sign in.
        if waiting != nil { showList(of: site.id) }
        // It would start the same file on every visit.
        if let browser = browsers[site.id], browser.isUsedUp {
            closeBrowser(of: site.id, before: browser.pageBefore ?? nextPages[site.id])
        }
        if preferences.notifies { notifier.askForPermission() }
    }

    func add(_ site: Site) {
        selection = .site(sites.add(site).id)
    }

    func change(_ site: Site, name: String, homePage: URL) {
        sites.change(site, name: name, homePage: homePage)
        // The open page is from the old address.
        if sites.site(withID: site.id)?.homePage != site.homePage { closeBrowser(of: site.id) }
    }

    /// - Parameter folder: Nil for the same one as all other downloads.
    func setFolder(_ folder: String?, for site: Site) {
        preferences.siteFolders[site.id.uuidString] = folder
    }

    func signOut(of site: Site) {
        Task {
            await sites.signOut(of: site)
            // The open page may still show what is in the account, and so may the one for the next visit.
            nextPages[site.id] = nil
            browsers[site.id]?.open(site.homePage)
        }
    }

    func remove(_ site: Site) {
        if selection == .site(site.id) { selection = .all }
        closeBrowser(of: site.id)
        showList(of: site.id)
        setFolder(nil, for: site)
        Task { await sites.remove(site) }
    }
}

extension UserDefaults {
    /// Where the app keeps its lists. Tests use -dataFolder /some/folder to stay away from the real ones.
    var dataFolder: URL {
        string(forKey: "dataFolder").map { URL(filePath: $0) }
            ?? .applicationSupportDirectory.appending(path: Bundle.main.bundleIdentifier!)
    }
}

extension Site {
    /// Debug builds can add a test site: -testSite http://127.0.0.1:8000/login
    static let forTesting: [Site] = {
        #if DEBUG
        if let address = UserDefaults.standard.string(forKey: "testSite"), let page = URL(string: address) {
            return [.forTesting(at: page)]
        }
        #endif
        return []
    }()

    var symbol: String {
        switch id {
        case Site.appleDeveloper.id: "hammer"
        case Site.gitHub.id: "chevron.left.forwardslash.chevron.right"
        case Site.huggingFace.id: "shippingbox"
        case Site.ipsw.id: "ipad.and.iphone"
        case Site.macOS.id: "desktopcomputer.and.arrow.down"
        case Site.linux.id: "terminal"
        case Site.androidStudio.id: "wrench.and.screwdriver"
        default: "globe"
        }
    }
}

extension URL {
    /// The web link in a file that macOS or Windows makes when someone drags one into a folder.
    fileprivate var linkInside: URL? {
        let isMacs = pathExtension.lowercased() == "webloc"
        guard isMacs || pathExtension.lowercased() == "url", let data = try? Data(contentsOf: self) else { return nil }
        if isMacs {
            let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            return (list?["URL"] as? String).flatMap { URL(string: $0) }
        }
        let line = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).first { $0.hasPrefix("URL=") }
        return line.flatMap { URL(string: String($0.dropFirst(4)).trimmingCharacters(in: .whitespaces)) }
    }

    fileprivate var isFile: Bool { isFileURL && (try? resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }
}
