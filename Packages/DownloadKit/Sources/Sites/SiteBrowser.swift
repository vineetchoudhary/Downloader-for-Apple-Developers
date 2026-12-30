import Observation
import WebKit

/// A browser page that hands over downloads instead of saving them itself.
@MainActor @Observable
public final class SiteBrowser: NSObject, Identifiable {
    /// What WebKit calls itself. Downloads say the same, because some sites tie a session to it.
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)"

    @ObservationIgnored public let view: WKWebView
    public private(set) var address: URL?
    public private(set) var canGoBack = false
    public private(set) var canGoForward = false
    /// Why the last click didn't lead to a page or a download.
    public var problem: String?
    /// A window that the page opened, for example to sign in with an account from another site.
    public private(set) var popup: SiteBrowser?
    /// Whether the open page was only there to sign in, and has led to a file. It would do that again whenever it is
    /// loaded, so it is no page to come back to. If the link led straight to the file, there isn't any page.
    public private(set) var isUsedUp = false

    @ObservationIgnored private let site: Site
    @ObservationIgnored private let sites: SiteList
    @ObservationIgnored private let download: (RemoteFile, BrowserDownload?) -> Void
    @ObservationIgnored private weak var opener: SiteBrowser?
    /// Whether the app has opened the link to a file here because that needs a sign-in, and someone is still at that.
    @ObservationIgnored private var isToSignIn = false
    /// Whether a page has come up since then. Someone who is signed in already gets the file right away.
    @ObservationIgnored private var hasLedToPage = false
    /// The steps since the last click, one for each place the site sent us on to.
    @ObservationIgnored private var trail: [WKNavigationAction] = []
    @ObservationIgnored private var lastStepInFrame: WKNavigationAction?
    /// Those that led to the download that is about to start.
    @ObservationIgnored private var stepsToDownload: [WKNavigationAction] = []
    @ObservationIgnored private var starting: Set<BrowserDownload> = []

    /// - Parameter download: Gets each file that someone chose. If only the browser itself can fetch it, the
    ///   download that it has started comes along.
    public convenience init(site: Site, in sites: SiteList, download: @escaping (RemoteFile, BrowserDownload?) -> Void) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = sites.store(for: site)
        self.init(site: site, in: sites, configuration: configuration, download: download)
    }

    private init(
        site: Site, in sites: SiteList, configuration: WKWebViewConfiguration, opener: SiteBrowser? = nil,
        download: @escaping (RemoteFile, BrowserDownload?) -> Void
    ) {
        self.site = site
        self.sites = sites
        self.opener = opener
        self.download = download
        view = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        view.customUserAgent = Self.userAgent
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
    }

    /// - Parameter isToSignIn: Whether this is the link to a file that needs a sign-in, and not a page to look at.
    public func open(_ page: URL, toSignIn isToSignIn: Bool = false) {
        self.isToSignIn = isToSignIn
        hasLedToPage = false
        view.load(URLRequest(url: page))
    }

    /// The last page before someone had to sign in, if there was any.
    public var pageBefore: URL? {
        view.backForwardList.backList.last { !$0.url.looksLikeSignIn }?.url
    }

    public func closePopup() {
        popup = nil
    }

    /// The files that the page has links to. Nil if there are none.
    public func filesOnPage() async -> FileList? {
        let script = "return Array.from(document.links, link => ({address: link.href, isDownload: link.hasAttribute('download')}))"
        let found = try? await view.callAsyncJavaScript(script, contentWorld: .defaultClient) as? [[String: Any]]
        let links = (found ?? []).compactMap { link -> (link: URL, isDownload: Bool)? in
            (link["address"] as? String).flatMap { URL(string: $0) }.map { ($0, link["isDownload"] as? Bool ?? false) }
        }
        let files = files(among: links)
        let title = view.title ?? ""
        return files.isEmpty ? nil : FileList(title: title.isEmpty ? site.name : title, files: files)
    }

    /// Decides who saves a file: aria2, or if the link won't work a second time, the browser.
    ///
    /// - Returns: Where the browser should save it. Nil if it isn't needed for this.
    private func place(
        for response: URLResponse, named name: String, in own: BrowserDownload, after steps: [WKNavigationAction]
    ) async -> URL? {
        defer {
            starting.remove(own)
            // Some windows open only to start a download.
            if address == nil { opener?.popup = nil }
        }
        guard let link = response.url else { return nil }
        // Whoever has clicked on a link is on a page to choose from, whatever that is called.
        isUsedUp = opener == nil && steps.first?.navigationType != .linkActivated
            && (isToSignIn && hasLedToPage || address?.looksLikeSignIn ?? true)
        // That page still asks for a sign-in, but by now someone has done that.
        if isUsedUp { Task { [sites, site] in await sites.didOpen(nil, of: site) } }
        let requests = steps.map(\.request)
        let request = requests.last { $0.url == link }
        let jar = await CookieJar(site: site, store: view.configuration.websiteDataStore)
        let headers = jar.headers(for: link, referer: request?.value(forHTTPHeaderField: "Referer"))
        if ["http", "https"].contains(link.scheme), (request?.httpMethod ?? "GET") == "GET" {
            // Signing in sends a form first. What can be opened again later is the first plain link after it.
            let source = requests.first { $0.httpMethod == "GET" }?.url ?? link
            let file = RemoteFile(response, at: link, from: source, named: name, headers: headers)
            if await sites.canFetchAgain(file) {
                download(file, nil)
                return nil
            }
        }
        // To get it once more, someone has to come back to this page.
        let page = address ?? opener?.address ?? site.homePage
        download(RemoteFile(response, at: link, from: page, named: name, headers: headers), own)
        return await own.place
    }
}

extension SiteBrowser: WKNavigationDelegate, WKUIDelegate {
    public func webView(
        _ view: WKWebView, decidePolicyFor action: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        if action.targetFrame?.isMainFrame ?? true {
            trail.append(action)
            // From here on, someone finds the way alone.
            if action.navigationType == .linkActivated { isToSignIn = false }
        } else {
            lastStepInFrame = action
        }
        return .allow
    }

    /// Comes after the first request, and before the site sends us on.
    public func webView(_ view: WKWebView, didStartProvisionalNavigation navigation: WKNavigation?) {
        trail = trail.suffix(1)
    }

    public func webView(
        _ view: WKWebView, decidePolicyFor navigation: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        let response = navigation.response
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return .allow }
        let steps = navigation.isForMainFrame ? trail : [lastStepInFrame].compactMap(\.self)
        // The site decides what is a download, not the ending of the link.
        guard response.isAttachment || !navigation.canShowMIMEType || steps.contains(where: \.shouldPerformDownload)
        else { return .allow }
        problem = nil
        stepsToDownload = steps
        return .download
    }

    public func webView(
        _ view: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload
    ) {
        let steps = stepsToDownload
        starting.insert(BrowserDownload(download) { [weak self] response, name, own in
            await self?.place(for: response, named: name, in: own, after: steps)
        })
    }

    public func webView(_ view: WKWebView, didCommit navigation: WKNavigation?) {
        address = view.url
        isUsedUp = false
        // A normal page after the one for signing in is where someone wanted to go.
        if hasLedToPage, address?.looksLikeSignIn != true { isToSignIn = false }
        hasLedToPage = true
        canGoBack = view.canGoBack
        canGoForward = view.canGoForward
        problem = nil
    }

    public func webView(_ view: WKWebView, didFinish navigation: WKNavigation?) {
        // Someone may have just signed in or out. A window that the page opened says nothing about the page itself.
        Task { [sites, site, page = view.url, isPopup = opener != nil] in
            if isPopup { await sites.updateVisits() } else { await sites.didOpen(page, of: site) }
        }
    }

    public func webView(
        _ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation?, withError error: any Error
    ) {
        let error = error as NSError
        // Handing over a download, or clicking twice, also ends a page load early.
        let isExpected = (error.domain == "WebKitErrorDomain" && error.code == 102)
            || (error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled)
        if !isExpected { problem = error.localizedDescription }
    }

    public func webView(
        _ view: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // Links that ask for a new window open in this one.
        if action.navigationType == .linkActivated {
            view.load(action.request)
            return nil
        }
        // One that a script opens is different: the page wants to hear back from it.
        let popup = SiteBrowser(site: site, in: sites, configuration: configuration, opener: self, download: download)
        self.popup = popup
        return popup.view
    }

    public func webViewDidClose(_ view: WKWebView) {
        opener?.popup = nil
    }
}

/// A download by the browser itself, for what nobody else can get: links that work only once, forms, and files
/// that a page puts together.
///
/// It has just one connection, and can't continue after an interruption.
@MainActor
public final class BrowserDownload: NSObject {
    public enum State: Sendable, Equatable {
        case running, finished, failed(String)
    }

    public private(set) var state = State.running
    private let download: WKDownload
    private let choosePlace: (URLResponse, _ name: String, BrowserDownload) async -> URL?
    private let places: AsyncStream<URL>
    private let nextPlace: AsyncStream<URL>.Continuation

    fileprivate init(
        _ download: WKDownload, choosePlace: @escaping (URLResponse, _ name: String, BrowserDownload) async -> URL?
    ) {
        self.download = download
        self.choosePlace = choosePlace
        (places, nextPlace) = AsyncStream.makeStream()
        super.init()
        download.delegate = self
    }

    public var bytesDone: Int64 { max(0, download.progress.completedUnitCount) }

    /// Nothing is saved before this.
    public func save(to file: URL) {
        nextPlace.yield(file)
        nextPlace.finish()
    }

    public func cancel() async {
        nextPlace.finish()
        _ = await download.cancel()
    }

    fileprivate var place: URL? {
        get async {
            for await place in places { return place }
            return nil
        }
    }
}

extension BrowserDownload: WKDownloadDelegate {
    public func download(
        _ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String
    ) async -> URL? {
        await choosePlace(response, suggestedFilename, self)
    }

    public func downloadDidFinish(_ download: WKDownload) {
        state = .finished
    }

    public func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        state = .failed(error.localizedDescription)
    }
}
