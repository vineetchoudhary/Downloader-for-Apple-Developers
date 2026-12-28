import Sites
import SwiftUI
import WebKit

/// A site's own pages, for signing in and choosing a file.
struct BrowserView: View {
    let site: Site
    @Environment(AppModel.self) private var app
    @State private var browser: SiteBrowser?

    var body: some View {
        ZStack {
            if let browser {
                BrowserPage(view: browser.view)
                if browser.address == nil { ProgressView() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(site.name)
        // Always show whose page this is, because people type passwords here.
        .navigationSubtitle(browser?.address?.host() ?? "")
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button("Back", systemImage: "chevron.backward") { browser?.view.goBack() }
                    .disabled(browser?.canGoBack != true)
                Button("Forward", systemImage: "chevron.forward") { browser?.view.goForward() }
                    .disabled(browser?.canGoForward != true)
            }
            ToolbarItemGroup {
                Button("Start Page", systemImage: "house") { browser?.open(site.homePage) }
                Button("Reload", systemImage: "arrow.clockwise") { browser?.view.reload() }
            }
        }
        .alert("This Didn't Work", isPresented: hasProblem) {
        } message: {
            Text(browser?.problem ?? "")
        }
        .onAppear { browser = app.browser(for: site) }
    }

    private var hasProblem: Binding<Bool> {
        Binding { browser?.problem != nil } set: { if !$0 { browser?.problem = nil } }
    }
}

private struct BrowserPage: NSViewRepresentable {
    let view: WKWebView

    func makeNSView(context: Context) -> WKWebView { view }
    func updateNSView(_ view: WKWebView, context: Context) {}
}
