import Sites
import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 280)
        } detail: {
            if case .site(let id) = app.selection, let site = app.sites.site(withID: id) {
                BrowserView(site: site)
                    .id(id)
            } else {
                DownloadsView()
            }
        }
        .frame(minWidth: 720, minHeight: 420)
        .dropDestination(for: URL.self) { links, _ in
            _ = app.download(links.map(\.absoluteString).joined(separator: "\n"))
        }
        // For ⌘V anywhere outside the link field.
        .pasteDestination(for: String.self) { _ = app.download($0.joined(separator: "\n")) }
    }
}

private struct Sidebar: View {
    @Environment(AppModel.self) private var app
    @State private var isAddingSite = false
    @FocusState private var isFocused: Bool

    var body: some View {
        @Bindable var app = app
        List(selection: $app.selection) {
            Section("Downloads") {
                Label("All", systemImage: "tray.full")
                    .tag(AppModel.Selection.all)
                Label("Active", systemImage: "arrow.down.circle")
                    .badge(app.downloads.active.count)
                    .tag(AppModel.Selection.active)
                Label("Finished", systemImage: "checkmark.circle")
                    .tag(AppModel.Selection.finished)
            }
            Section("Sites") {
                ForEach(app.sites.all) { site in
                    Label(site.name, systemImage: site.symbol)
                        .tag(AppModel.Selection.site(site.id))
                        .contextMenu {
                            if !app.sites.isBuiltIn(site) {
                                Button("Remove Site and Sign Out", role: .destructive) { app.remove(site) }
                            }
                        }
                }
                Button { isAddingSite = true } label: {
                    Label("Add Site…", systemImage: "plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        // Without anything in focus, ⌘V would go nowhere.
        .focused($isFocused)
        .onAppear { isFocused = true }
        .sheet(isPresented: $isAddingSite) { AddSiteView() }
    }
}

/// Asks for the address of a site, and what to call it.
private struct AddSiteView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add a Site").font(.headline)
            Form {
                TextField("Address:", text: $address, prompt: Text("example.com/downloads"))
                TextField("Name:", text: $name, prompt: Text(homePage?.shortHost ?? "Optional"))
            }
            Text("Sign in there if you need to. When you click a download on the site, it starts in this app.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add") {
                    guard let homePage else { return }
                    let name = name.trimmingCharacters(in: .whitespaces)
                    app.add(Site(name: name.isEmpty ? homePage.shortHost : name, homePage: homePage))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(homePage == nil)
            }
        }
        .padding(20)
        .frame(width: 400)
    }

    private var homePage: URL? {
        // The link detector doesn't know names on a local network, such as "nas".
        let address = address.trimmingCharacters(in: .whitespaces)
        let page = webLinks(in: address).first ?? URL(string: "https://" + address, encodingInvalidCharacters: false)
        return page.flatMap { $0.shortHost.isEmpty ? nil : $0 }
    }
}
