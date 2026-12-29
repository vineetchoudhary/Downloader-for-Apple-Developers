import Sites
import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 280)
        } detail: {
            if case .site(let id) = app.selection, let site = app.sites.site(withID: id) {
                SiteView(site: site)
                    .id(id)
            } else {
                DownloadsView()
                    .overlay(alignment: .bottom) { if let hint = app.hint { hintLabel(hint) } }
                    .animation(.default, value: app.hint)
            }
        }
        .frame(minWidth: 720, minHeight: 420)
        .sheet(item: $app.choice) { ChooseFilesView(choice: $0) }
        .sheet(item: $app.renewing) { NewLinkView(download: $0) }
        .sheet(item: $app.check) { ChecksumView(check: $0) }
        // Dragging a row a little by accident shouldn't do anything.
        .dropDestination(for: URL.self) { things, session in if session.localSession == nil { app.take(things) } }
        // For ⌘V anywhere outside the link field.
        .pasteDestination(for: String.self) { _ = app.download($0.joined(separator: "\n")) }
    }

    /// Something that has just been done, such as copying. It goes away by itself.
    private func hintLabel(_ hint: String) -> some View {
        Label(hint, systemImage: "checkmark.circle.fill")
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(.regularMaterial, in: .capsule)
            .overlay { Capsule().strokeBorder(.separator) }
            .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
            .padding(.bottom, 24)
            .transition(.opacity)
            .allowsHitTesting(false)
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
                ForEach(app.sites.inSidebar) { site in
                    SiteRow(site: site)
                        .tag(AppModel.Selection.site(site.id))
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
        // The menu of a site can't wait for an answer, so the app looks before anyone asks.
        .task { await app.sites.updateVisits() }
        .onHover { if $0 { Task { await app.sites.updateVisits() } } }
        // Without anything in focus, ⌘V would go nowhere.
        .focused($isFocused)
        .onAppear { isFocused = true }
        .sheet(isPresented: $isAddingSite) { SiteForm() }
    }
}
