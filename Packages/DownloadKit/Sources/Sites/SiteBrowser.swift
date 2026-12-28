import Observation
import WebKit

/// A browser page that hands over downloads instead of saving them itself.
@MainActor @Observable
public final class SiteBrowser: NSObject {
    /// What WebKit calls itself. Downloads say the same, because some sites tie a session to it.
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)"

    @ObservationIgnored public let view: WKWebView
    public private(set) var address: URL?
    public private(set) var canGoBack = false
    public private(set) var canGoForward = false
    /// Why the last click didn't lead to a page or a download.
    public var problem: String?

    @ObservationIgnored private let site: Site
    @ObservationIgnored private let download: (RemoteFile) -> Void
    /// The steps since the last click, one for each place the site sent us on to.
    @ObservationIgnored private var trail: [WKNavigationAction] = []
    @ObservationIgnored private var lastStepInFrame: WKNavigationAction?

    public init(site: Site, in sites: SiteList, download: @escaping (RemoteFile) -> Void) {
        self.site = site
        self.download = download
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = sites.store(for: site)
        view = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        view.customUserAgent = Self.userAgent
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
    }

    public func open(_ page: URL) {
        view.load(URLRequest(url: page))
    }

    private func handOver(_ response: URLResponse, after requests: [URLRequest]) async {
        let request = requests.last { $0.url == response.url }
        guard let link = response.url, ["http", "https"].contains(link.scheme),
              (request?.httpMethod ?? "GET") == "GET"
        else {
            problem = "This download only works inside a web browser. This app can't do that yet."
            return
        }
        // Signing in sends a form first. What can be opened again later is the first plain link after it.
        let source = requests.first { $0.httpMethod == "GET" }?.url ?? link
        let jar = await CookieJar(site: site, store: view.configuration.websiteDataStore)
        let headers = jar.headers(for: link, referer: request?.value(forHTTPHeaderField: "Referer"))
        download(RemoteFile(response, at: link, from: source, headers: headers))
    }
}

extension SiteBrowser: WKNavigationDelegate, WKUIDelegate {
    public func webView(
        _ view: WKWebView, decidePolicyFor action: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        if action.targetFrame?.isMainFrame ?? true {
            trail.append(action)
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
        await handOver(response, after: steps.map(\.request))
        return .cancel
    }

    public func webView(_ view: WKWebView, didCommit navigation: WKNavigation?) {
        address = view.url
        canGoBack = view.canGoBack
        canGoForward = view.canGoForward
        problem = nil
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

    /// Links that ask for a new window open in this one.
    public func webView(
        _ view: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        view.load(action.request)
        return nil
    }
}
