import Observation
import WebKit

/// The sites the app knows. Each keeps its own cookies, so signing out of one doesn't affect the others.
@MainActor @Observable
public final class SiteList {
    /// Also those that aren't in the sidebar.
    public private(set) var all: [Site]
    /// Built-in sites that someone took out of the sidebar. The app still knows what to do with their links.
    private var hidden: Set<Site.ID>
    /// When each site came into the sidebar.
    private var dates: [Site.ID: Date]
    private let builtIn: [Site]

    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var stores: [Site.ID: WKWebsiteDataStore] = [:]
    /// Where the file behind a shared link is. Tests have a server of their own.
    @ObservationIgnored var sharedFile: (URL) -> URL? = \.sharedFile
    /// The place in cloud storage that a link is for. Tests have a server of their own here, too.
    @ObservationIgnored var bucketLink: (URL) -> BucketLink? = { BucketLink($0) }

    /// - Parameter file: Where to save the sites that were added. Without it, nothing is kept, not even cookies.
    public init(builtIn: [Site] = Site.builtIn, savedAt file: URL?) {
        self.builtIn = builtIn
        self.file = file
        let data = file.flatMap { try? Data(contentsOf: $0) } ?? Data()
        // Version 3.0.0 saved nothing but the sites that were added.
        let found = (try? JSONDecoder().decode(Saved.self, from: data))
            ?? (try? JSONDecoder().decode([Site].self, from: data)).map { Saved(added: $0) }
        let saved = found ?? Saved(added: [])
        hidden = saved.hidden
        dates = saved.dates ?? [:]
        all = builtIn.map { site in
            var site = site
            site.name = saved.names[site.id] ?? site.name
            return site
        }
        // A site that someone added may have come with the app since.
        + saved.added.filter { site in !builtIn.contains { $0.isSame(as: site) } }.map { site in
            var site = site
            site.hosts = [site.homePage.shortHost]
            // Up to 3.2.0, a site such as "müller.de" was called "m%c3%bcller.de".
            if site.name.contains("%"), URL(string: "https://" + site.name)?.shortHost == site.hosts[0] {
                site.name = site.homePage.readableHost
            }
            return site
        }

        // Up to 3.2.0, there were no dates. Whatever has none gets the same one now, which also goes for sites that are new
        // in this version of the app.
        let undated = all.filter { dates[$0.id] == nil }
        if undated.isEmpty { return }
        let now = Date.now
        for site in undated { dates[site.id] = now }
        // A file that this version can't read stays as it is, until someone changes a site.
        if found != nil || file.map({ !FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }) == true { save() }
    }

    /// What there is to forget about a site.
    public enum Visit: Sendable {
        case signedIn
        /// The site has saved cookies. As far as the app can tell, nobody is signed in.
        case onlyCookies
    }

    /// What `updateVisits` found out.
    public private(set) var visits: [Site.ID: Visit] = [:]
    /// Sites whose open page asks for a sign-in. Nobody is signed in there, whatever the cookies say.
    @ObservationIgnored private var askingForSignIn: Set<Site.ID> = []

    /// Takes note of the page that is open for a site, and looks where someone is signed in.
    func didOpen(_ page: URL?, of site: Site) async {
        if page?.looksLikeSignIn == true { askingForSignIn.insert(site.id) } else { askingForSignIn.remove(site.id) }
        await updateVisits()
    }

    /// Looks where someone is signed in.
    public func updateVisits() async {
        var visits: [Site.ID: Visit] = [:]
        // Nobody has opened the others yet. Asking for their cookies would only make a place to keep some.
        let opened = await sitesWithStores
        for site in all where opened.contains(site.id) {
            let cookies = await store(for: site).httpCookieStore.allCookies()
            if cookies.isEmpty { continue }
            let hasSignIn = cookies.contains { site.signInCookies?.contains($0.name) == true }
            visits[site.id] = hasSignIn && !askingForSignIn.contains(site.id) ? .signedIn : .onlyCookies
        }
        if visits != self.visits { self.visits = visits }
    }

    private var sitesWithStores: Set<Site.ID> {
        get async {
            if file == nil { return Set(stores.keys) }
            // WebKit crashes if this is the first thing that the app wants from it. A store that nobody uses
            // gets it going.
            _ = WKWebsiteDataStore.nonPersistent()
            return Set(await WKWebsiteDataStore.allDataStoreIdentifiers)
        }
    }

    private struct Saved: Codable {
        var added: [Site]
        /// What someone calls the built-in sites instead.
        var names: [Site.ID: String] = [:]
        var hidden: Set<Site.ID> = []
        /// Older versions don't save any. Without the "?", their files could not be read.
        var dates: [Site.ID: Date]?
    }

    public var inSidebar: [Site] { all.filter { !hidden.contains($0.id) } }

    /// How the sites in the sidebar are sorted.
    public enum Order: String, CaseIterable, Sendable {
        case name
        /// By the date when they were added.
        case newestFirst, oldestFirst
    }

    public func inSidebar(by order: Order) -> [Site] {
        func date(of site: Site) -> Date { dates[site.id] ?? .distantPast }
        // Those with the same date keep their order.
        return switch order {
        case .name: inSidebar.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .newestFirst: inSidebar.sorted { date(of: $0) > date(of: $1) }
        case .oldestFirst: inSidebar.sorted { date(of: $0) < date(of: $1) }
        }
    }

    /// Built-in sites that can come back.
    public var removed: [Site] { all.filter { hidden.contains($0.id) } }

    public func site(withID id: Site.ID?) -> Site? {
        all.first { $0.id == id }
    }

    /// The site that a link belongs to. If there are several, the one with the longest host fits best. So someone's own site
    /// for "apple.com" leaves the installers for macOS to the app's list.
    public func site(for link: URL) -> Site? {
        let owners = all.compactMap { site in site.host(of: link).map { (site: site, length: $0.count) } }
        let longest = owners.map(\.length).max()
        let best = owners.filter { $0.length == longest }.map(\.site)
        // Of two with the same host, one that knows the checksums is better. After that, someone's own site counts more than
        // one that the app only has a list for.
        return best.first { $0.checksums != nil } ?? best.first(where: \.hasAccounts) ?? best.first
    }

    /// Puts a site in the sidebar, and returns it. If the app knows it already, that is the one it has.
    @discardableResult
    public func add(_ site: Site) -> Site {
        // Just "github.com" means the site that came with the app. Of those without a sign-in, the app only knows a
        // single page, and their hosts can have many others.
        let isWholeSite = site.homePage.path().count < 2
        let known = all.first {
            $0.isSame(as: site)
                || isWholeSite && isBuiltIn($0) && $0.hasAccounts && $0.homePage.shortHost == site.homePage.shortHost
        }
        if let known {
            // One that comes back counts as new.
            if hidden.remove(known.id) != nil { dates[known.id] = .now }
        } else {
            all.append(site)
            dates[site.id] = .now
        }
        save()
        return known ?? site
    }

    public func isBuiltIn(_ site: Site) -> Bool {
        builtIn.contains { $0.id == site.id }
    }

    /// What a site is called if nobody gives it a name.
    public func usualName(of site: Site) -> String {
        builtIn.first { $0.id == site.id }?.name ?? site.homePage.readableHost
    }

    /// Changes the name of a site, and its address if someone added it. It stays signed in.
    public func change(_ site: Site, name: String, homePage: URL) {
        guard let place = all.firstIndex(where: { $0.id == site.id }) else { return }
        if !isBuiltIn(site) {
            all[place].homePage = homePage
            all[place].hosts = [homePage.shortHost]
        }
        let name = name.trimmingCharacters(in: .whitespaces)
        all[place].name = name.isEmpty ? usualName(of: all[place]) : name
        save()
    }

    /// Takes a site out of the sidebar, and forgets its cookies.
    public func remove(_ site: Site) async {
        if isBuiltIn(site) {
            hidden.insert(site.id)
        } else {
            all.removeAll { $0.id == site.id }
            dates[site.id] = nil
        }
        save()
        await signOut(of: site)
        stores[site.id] = nil
        // This fails while a page of the site is still closing. It is empty by now, so that does no harm.
        try? await WKWebsiteDataStore.remove(forIdentifier: site.id)
    }

    /// Forgets the cookies of a site, and whatever else its pages have saved.
    public func signOut(of site: Site) async {
        await store(for: site).removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        await updateVisits()
    }

    func store(for site: Site) -> WKWebsiteDataStore {
        if let store = stores[site.id] { return store }
        let store = file == nil ? .nonPersistent() : WKWebsiteDataStore(forIdentifier: site.id)
        stores[site.id] = store
        return store
    }

    private func save() {
        guard let file else { return }
        let renamed = all.filter { isBuiltIn($0) && $0.name != usualName(of: $0) }
        let saved = Saved(
            added: all.filter { !isBuiltIn($0) },
            names: Dictionary(uniqueKeysWithValues: renamed.map { ($0.id, $0.name) }), hidden: hidden, dates: dates
        )
        try? JSONEncoder().encode(saved).write(to: file, options: .atomic)
    }
}

/// Cookies outside the browser, under the usual rules on domain, path and HTTPS.
@MainActor
struct CookieJar {
    let storage: HTTPCookieStorage
    private let site: Site?

    /// - Parameter store: The cookies to begin with.
    init(site: Site?, store: WKWebsiteDataStore?) async {
        self.site = site
        storage = URLSessionConfiguration.ephemeral.httpCookieStorage!
        for cookie in await store?.httpCookieStore.allCookies() ?? [] { storage.setCookie(cookie) }
    }

    /// What to send with a download from this link: only the cookies it would get from the browser,
    /// limited to those the site says it needs.
    func headers(for link: URL, referer: String?) -> [String: String] {
        let cookies = (storage.cookies(for: link) ?? []).filter { site?.downloadCookies?.contains($0.name) ?? true }
        var headers = HTTPCookie.requestHeaderFields(with: cookies)
        headers["User-Agent"] = SiteBrowser.userAgent
        headers["Referer"] = referer
        return headers
    }
}
