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

    var selection: Selection? = .all {
        didSet { if selection != waiting.map({ .site($0.site) }) { waiting = nil } }
    }
    var preferences: Preferences {
        didSet {
            preferences.save(replacing: oldValue)
            downloads.settings = preferences.downloadSettings
        }
    }
    let sites: SiteList
    let downloads: DownloadList

    @ObservationIgnored private var browsers: [Site.ID: SiteBrowser] = [:]
    /// The download that a site's page was opened for. What is chosen there takes its place.
    @ObservationIgnored private var waiting: (download: Download.ID, site: Site.ID)?

    init() {
        let folder = UserDefaults.standard.dataFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let preferences = Preferences()
        self.preferences = preferences
        sites = SiteList(builtIn: Site.builtIn + Site.forTesting, savedAt: folder.appending(path: "Sites.json"))
        downloads = DownloadList(
            engine: DownloadEngine(program: Bundle.main.bundleURL.appending(path: "Contents/Helpers/aria2c")),
            sites: sites, settings: preferences.downloadSettings, savedAt: folder.appending(path: "Downloads.json")
        )
        if let site = Site.forTesting.first { selection = .site(site.id) }
    }

    // MARK: Downloads

    var canResume: Bool { downloads.downloads.contains { $0.state == .paused } }

    /// Downloads every link in some text. Returns false if there is none.
    func download(_ text: String) -> Bool {
        let links = webLinks(in: text)
        // The newest is on top, so the first link has to come last.
        for link in links.reversed() { downloads.add(link, to: preferences.downloadFolder) }
        if !links.isEmpty, selection != .active { selection = .all }
        return !links.isEmpty
    }

    /// The name of the site that a download is from, or else its address.
    func source(of download: Download) -> String {
        sites.site(withID: download.siteID)?.name ?? download.link.shortHost
    }

    /// Opens the page behind a download that needs someone to sign in or to choose a file.
    func openPage(for download: Download) {
        let site = sites.site(withID: download.siteID) ?? sites.site(for: download.link) ?? {
            let site = Site(name: download.link.shortHost, homePage: URL(string: "/", relativeTo: download.link)!.absoluteURL)
            sites.add(site)
            return site
        }()
        browser(for: site, startingAt: download.link)
        waiting = (download.id, site.id)
        selection = .site(site.id)
    }

    func openFolder() {
        NSWorkspace.shared.open(preferences.downloadFolder)
    }

    // MARK: Sites

    /// The browser for a site. It stays open in the background, so you find the page as you left it.
    @discardableResult
    func browser(for site: Site, startingAt page: URL? = nil) -> SiteBrowser {
        if let browser = browsers[site.id] {
            if let page { browser.open(page) }
            return browser
        }
        let browser = SiteBrowser(site: site, in: sites) { [weak self] in self?.start($0, from: site) }
        browsers[site.id] = browser
        browser.open(page ?? site.homePage)
        return browser
    }

    private func start(_ file: RemoteFile, from site: Site) {
        let waiting = waiting?.site == site.id ? waiting?.download : nil
        downloads.add(file, from: site, to: preferences.downloadFolder, for: waiting)
        selection = .all
    }

    func add(_ site: Site) {
        let known = sites.all.first { $0.homePage == site.homePage }
        if known == nil { sites.add(site) }
        selection = .site((known ?? site).id)
    }

    func remove(_ site: Site) {
        if selection == .site(site.id) { selection = .all }
        browsers[site.id] = nil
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
            return [Site(id: UUID(uuidString: "2D3B1F7E-8C55-4F0A-A1C4-7E9D5B60C3F2")!, name: "Test Site", homePage: page)]
        }
        #endif
        return []
    }()

    var symbol: String {
        switch id {
        case Site.appleDeveloper.id: "hammer"
        case Site.gitHub.id: "chevron.left.forwardslash.chevron.right"
        case Site.huggingFace.id: "shippingbox"
        default: "globe"
        }
    }
}
