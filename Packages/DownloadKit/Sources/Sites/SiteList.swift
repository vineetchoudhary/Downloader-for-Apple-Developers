import Observation
import WebKit

/// The sites in the sidebar. Each keeps its own cookies, so signing out of one doesn't affect the others.
@MainActor @Observable
public final class SiteList {
    public private(set) var all: [Site]
    private let builtIn: [Site]

    @ObservationIgnored private let file: URL?
    @ObservationIgnored private var stores: [Site.ID: WKWebsiteDataStore] = [:]

    /// - Parameter file: Where to save the sites that were added. Without it, nothing is kept, not even cookies.
    public init(builtIn: [Site] = Site.builtIn, savedAt file: URL?) {
        self.builtIn = builtIn
        self.file = file
        let added = file.flatMap { try? JSONDecoder().decode([Site].self, from: Data(contentsOf: $0)) }
        all = builtIn + (added ?? [])
    }

    public func site(withID id: Site.ID?) -> Site? {
        all.first { $0.id == id }
    }

    /// The site that a link belongs to.
    public func site(for link: URL) -> Site? {
        all.first { $0.owns(link) }
    }

    public func add(_ site: Site) {
        all.append(site)
        save()
    }

    public func isBuiltIn(_ site: Site) -> Bool {
        builtIn.contains(site)
    }

    /// Takes a site that was added off the list, and forgets its cookies.
    public func remove(_ site: Site) async {
        guard !isBuiltIn(site) else { return }
        all.removeAll { $0.id == site.id }
        save()
        await store(for: site).removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        stores[site.id] = nil
        // This fails while a page of the site is still closing. It is empty by now, so that does no harm.
        try? await WKWebsiteDataStore.remove(forIdentifier: site.id)
    }

    func store(for site: Site) -> WKWebsiteDataStore {
        if let store = stores[site.id] { return store }
        let store = file == nil ? .nonPersistent() : WKWebsiteDataStore(forIdentifier: site.id)
        stores[site.id] = store
        return store
    }

    private func save() {
        guard let file else { return }
        try? JSONEncoder().encode(all.filter { !isBuiltIn($0) }).write(to: file, options: .atomic)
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
