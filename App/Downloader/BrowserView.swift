import Sites
import SwiftUI
import WebKit

/// A site: the app's own list, if it has one, or else the site's pages.
struct SiteView: View {
    let site: Site
    @Environment(AppModel.self) private var app
    /// The device whose versions are open, in front of the list of devices.
    @State private var path: [AppleDevice] = []

    var body: some View {
        if site.versions == .devices {
            NavigationStack(path: $path) {
                content
                    .navigationDestination(for: AppleDevice.self) { VersionsView(site: site, device: $0) }
            }
            // A device would stay in front of the web page, too.
            .onChange(of: isWebPageOpen) { path = [] }
        } else {
            content
        }
    }

    private var isWebPageOpen: Bool { app.openWebsites.contains(site.id) }

    @ViewBuilder private var content: some View {
        switch isWebPageOpen ? nil : site.versions {
        case .xcode, .macOS, .linux, .androidStudio: VersionsView(site: site)
        case .devices: DevicesView(site: site)
        case nil: BrowserView(site: site)
        }
    }
}

/// A site's own pages, for signing in and choosing a file.
struct BrowserView: View {
    let site: Site
    @Environment(AppModel.self) private var app
    @State private var browser: SiteBrowser?
    @State private var hasNoFiles = false

    var body: some View {
        ZStack {
            if let browser {
                BrowserPage(view: browser.view)
                    // After a new address, this is another browser with a view of its own.
                    .id(ObjectIdentifier(browser))
                if browser.address == nil, browser.view.isLoading { ProgressView() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .top, spacing: 0) {
            // Nobody has asked for this page.
            if app.missingLists[site.id] != nil {
                NoticeBar(text: "The app's list isn't available right now, so this is the site's own page.") { app.showList(of: site.id) }
            }
        }
        .navigationTitle(site.name)
        // Always show whose page this is, because people type passwords here.
        .navigationSubtitle(browser?.address?.hostEnd ?? "")
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button("Back", systemImage: "chevron.backward") { browser?.view.goBack() }
                    .disabled(browser?.canGoBack != true)
                    .help("Show the previous page")
                Button("Forward", systemImage: "chevron.forward") { browser?.view.goForward() }
                    .disabled(browser?.canGoForward != true)
                    .help("Show the next page")
            }
            if site.versions != nil {
                ToolbarItem {
                    SwitchButton(title: "Switch to List", symbol: "list.bullet") { app.showList(of: site.id) }
                        .help("Show the app's own list")
                }
                // Keeps it apart from the buttons for the page.
                ToolbarSpacer(.fixed)
            }
            ToolbarItemGroup {
                Button("Files on This Page", systemImage: "square.and.arrow.down.on.square", action: chooseFiles)
                    .disabled(browser?.address == nil)
                    .help("Choose from all files on this page")
                Button("Start Page", systemImage: "house") { browser?.open(site.homePage) }
                    .help("Go to the start page")
                Button("Reload", systemImage: "arrow.clockwise") {
                    // If the first page never came, there is nothing to reload.
                    if browser?.address == nil { browser = app.browser(for: site) } else { browser?.view.reload() }
                }
                .help("Reload this page")
            }
        }
        .sheet(item: popup) { PopupView(browser: $0) }
        .alert("No Files Here", isPresented: $hasNoFiles) {
        } message: {
            Text("This page has no links that lead straight to a file. A button on it may still start a download.")
        }
        .alert("This Didn't Work", isPresented: hasProblem) {
        } message: {
            Text(browser?.problem ?? "")
        }
        .onAppear { browser = app.browser(for: site) }
        // Someone changed the address.
        .onChange(of: site.homePage) { browser = app.browser(for: site) }
    }

    private func chooseFiles() {
        Task {
            if let list = await browser?.filesOnPage() {
                app.chooseFiles(from: list, on: site)
            } else {
                hasNoFiles = true
            }
        }
    }

    private var popup: Binding<SiteBrowser?> {
        Binding { browser?.popup } set: { if $0 == nil { browser?.closePopup() } }
    }

    private var hasProblem: Binding<Bool> {
        Binding { browser?.problem != nil } set: { if !$0 { browser?.problem = nil } }
    }
}

/// A window that a page opened, usually to sign in with an account from another site.
private struct PopupView: View {
    let browser: SiteBrowser
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                // Always show whose page this is, because people type passwords here.
                Label(browser.address?.host() ?? "Loading…", systemImage: browser.address?.scheme == "https" ? "lock.fill" : "globe")
                    .lineLimit(1)
                    // The end says whose it is. Before that, anyone can put something like "accounts.google.com".
                    .truncationMode(.head)
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(12)
            Divider()
            BrowserPage(view: browser.view)
        }
        .frame(width: 520, height: 640)
    }
}

extension URL {
    /// The host, or only the end of a long one. The title of a window would cut that off, but only the end says whose page it is.
    fileprivate var hostEnd: String {
        let host = host() ?? ""
        return host.count > 28 ? "…" + host.suffix(27) : host
    }
}

private struct BrowserPage: NSViewRepresentable {
    let view: WKWebView

    func makeNSView(context: Context) -> WKWebView { view }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
