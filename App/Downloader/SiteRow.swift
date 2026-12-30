import Sites
import SwiftUI

/// A site in the sidebar. A right-click shows what can be done with it.
struct SiteRow: View {
    let site: Site
    @Environment(AppModel.self) private var app
    @State private var isEditing = false
    @State private var isAskingToSignOut = false
    @State private var isAskingToClear = false
    @State private var isAskingToRemove = false

    var body: some View {
        Label(site.name, systemImage: site.symbol)
            .contextMenu { menu }
            .sheet(isPresented: $isEditing) { SiteForm(site: site) }
            .confirmationDialog("Sign out of “\(site.name)”?", isPresented: $isAskingToSignOut) {
                Button("Sign Out", role: .destructive) { app.signOut(of: site) }
            } message: {
                Text("Downloads that need your account will ask you to sign in again.")
            }
            .confirmationDialog("Clear the cookies of “\(site.name)”?", isPresented: $isAskingToClear) {
                Button("Clear Cookies", role: .destructive) { app.signOut(of: site) }
            } message: {
                Text("If you are signed in there, this signs you out.")
            }
            .confirmationDialog("Remove “\(site.name)” from the sidebar?", isPresented: $isAskingToRemove) {
                Button("Remove", role: .destructive) { app.remove(site) }
            } message: {
                Text(whatRemovingDoes)
            }
    }

    private var whatRemovingDoes: String {
        let visit: String? = switch app.sites.visits[site.id] {
        case .signedIn: "This also signs you out."
        case .onlyCookies: "This also clears its cookies."
        case nil: nil
        }
        let rest = app.sites.isBuiltIn(site)
            ? "Your downloads stay, and you can bring the site back with Add Site…" : "Your downloads stay."
        return [visit, rest].compactMap(\.self).joined(separator: " ")
    }

    @ViewBuilder private var menu: some View {
        Button("Edit…") { isEditing = true }
        Divider()
        Button("Change Download Folder…") {
            if let folder = askForFolder(for: site, startingAt: app.folder(for: site)) { app.setFolder(folder, for: site) }
        }
        if app.preferences.siteFolders[site.id.uuidString] != nil {
            Button("Use Default Folder") { app.setFolder(nil, for: site) }
        }
        Button("Open Download Folder") { app.openFolder(for: site) }
        Divider()
        switch app.sites.visits[site.id] {
        case .signedIn: Button("Sign Out…") { isAskingToSignOut = true }
        case .onlyCookies: Button("Clear Cookies…") { isAskingToClear = true }
        case nil: EmptyView()
        }
        Button("Remove…", role: .destructive) { isAskingToRemove = true }
    }
}

/// Asks for a new site, or changes one.
struct SiteForm: View {
    /// Nil for a new one.
    var site: Site?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var name = ""
    @State private var folder: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(site == nil ? "Add a Site" : "Edit Site").font(.headline)
            Form {
                if let builtIn {
                    LabeledContent("Address:", value: builtIn.homePage.shortHost)
                } else {
                    TextField("Address:", text: $address, prompt: Text("example.com/downloads"))
                }
                TextField("Name:", text: $name, prompt: Text(usualName ?? "Optional"))
                if let site {
                    LabeledContent("Save files in:") { SiteFolderMenu(site: site, folder: $folder) }
                }
            }
            if let explanation {
                Text(explanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if site == nil, !app.sites.removed.isEmpty { removedSites }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(site == nil ? "Add" : "Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(homePage == nil)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear {
            guard let site else { return }
            address = site.homePage.absoluteString
            name = site.name
            folder = app.preferences.siteFolders[site.id.uuidString]
        }
    }

    /// Built-in sites, to bring them back.
    private var removedSites: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("Sites you removed").font(.callout.bold())
            ForEach(app.sites.removed) { site in
                HStack {
                    Label {
                        Text(site.name)
                    } icon: {
                        Image(systemName: site.symbol).frame(width: 24)
                    }
                    Spacer()
                    Button("Bring Back") {
                        app.add(site)
                        dismiss()
                    }
                    .accessibilityLabel("Bring back \(site.name)")
                }
            }
        }
    }

    private var builtIn: Site? { site.flatMap { app.sites.isBuiltIn($0) ? $0 : nil } }

    private var explanation: LocalizedStringKey? {
        if site == nil { "Sign in there if you need to. When you click a download on the site, it starts in this app." }
        else if builtIn != nil { "This site came with the app, so its address stays the same." }
        else { nil }
    }

    /// What the site is called without a name.
    private var usualName: String? { builtIn.map(app.sites.usualName(of:)) ?? homePage?.readableHost }

    private var homePage: URL? {
        if let builtIn { return builtIn.homePage }
        // The link detector doesn't know names on a local network, such as "nas".
        let address = address.trimmingCharacters(in: .whitespaces)
        let page = webLinks(in: address).first ?? URL(string: "https://" + address, encodingInvalidCharacters: false)
        return page.flatMap { $0.shortHost.isEmpty ? nil : $0 }
    }

    private func save() {
        guard let homePage else { return }
        if let site {
            app.change(site, name: name, homePage: homePage)
            app.setFolder(folder, for: site)
        } else {
            let name = name.trimmingCharacters(in: .whitespaces)
            app.add(Site(name: name.isEmpty ? homePage.shortHost : name, homePage: homePage))
        }
        dismiss()
    }
}

/// Shows where the files of a site go, and changes that.
struct SiteFolderMenu: View {
    let site: Site
    /// Nil for the same folder as all other downloads.
    @Binding var folder: String?
    @Environment(AppModel.self) private var app

    var body: some View {
        Menu(folder.map(FileManager.default.displayName(atPath:)) ?? "Same as Other Downloads") {
            Button("Same as Other Downloads") { folder = nil }
            Button("Choose…") {
                if let chosen = askForFolder(for: site, startingAt: place) { folder = chosen }
            }
        }
        .fixedSize()
        .help(place.path(percentEncoded: false))
    }

    private var place: URL { folder.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? app.preferences.downloadFolder }
}

private func askForFolder(for site: Site, startingAt folder: URL) -> String? {
    askForFolder(startingAt: folder, message: "Choose where to save files from \(site.name).")?.path(percentEncoded: false)
}
