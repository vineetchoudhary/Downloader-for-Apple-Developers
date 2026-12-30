import Sites
import SwiftUI

/// All devices that there are system files for.
struct DevicesView: View {
    let site: Site
    @Environment(AppModel.self) private var app
    @State private var devices: [AppleDevice] = []
    /// From when the list is, if a newer one isn't available.
    @State private var oldDate: Date?
    /// Whether the list is as new as it gets.
    @State private var isNew = false
    @State private var problem: String?
    @State private var isLoading = true
    @State private var query = ""
    @State private var position = ScrollPosition(edge: .top)
    /// Comes back to the last one, because most people look for the same kind again.
    @AppStorage("deviceKind") private var lastKind = 0

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let thisMac { row(for: thisMac, named: "This Mac", facts: [thisMac.name, thisMac.identifier]) }
                ForEach(shown) { device in
                    row(for: device, named: device.name, facts: [device.identifier])
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 18)
            // Without a new identity, a shorter list stays blank if the longer one was scrolled down.
            .id([query, String(lastKind)])
        }
        .scrollPosition($position)
        .onChange(of: [query, String(lastKind)]) { position.scrollTo(edge: .top) }
        .overlay {
            ListStatus(isLoading: isLoading, problem: problem, query: shown.isEmpty ? query : nil) { await load() }
        }
        .safeAreaInset(edge: .top, spacing: 0) { if let oldDate { OldListBar(date: oldDate, tryAgain: load) } }
        .safeAreaBar(edge: .top, spacing: 0) {
            // The search looks through all kinds.
            if query.isEmpty {
                Picker("Kind", selection: $lastKind) {
                    ForEach(Array(AppleDevice.Kind.allCases.enumerated()), id: \.offset) { place, kind in
                        Text(kind.title).tag(place)
                    }
                }
                .aboveList()
            }
        }
        .searchable(text: $query, prompt: "Search devices")
        .navigationTitle(site.name)
        .navigationSubtitle("System files")
        .toolbar { ToolbarItem { WebsiteButton(site: site) } }
        // Coming back from a device, the list is still there.
        .task { if !isNew { await load() } }
    }

    private func row(for device: AppleDevice, named name: String, facts: [String]) -> some View {
        VStack(spacing: 0) {
            NavigationLink(value: device) {
                HStack(spacing: 14) {
                    Image(systemName: device.symbol)
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 32)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(.headline)
                        Text(facts.joined(separator: "  ·  "))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.callout.bold())
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 10)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Divider().padding(.leading, 46)
        }
    }

    private var kind: AppleDevice.Kind { AppleDevice.Kind.allCases.indices.contains(lastKind) ? .allCases[lastKind] : .iPhone }

    private var shown: [AppleDevice] {
        query.isEmpty ? devices.filter { $0.kind == kind } : devices.filter {
            $0.name.localizedStandardContains(query) || $0.identifier.localizedStandardContains(query)
        }
    }

    private var thisMac: AppleDevice? {
        query.isEmpty && kind == .mac ? devices.first { $0.identifier == modelOfThisMac } : nil
    }

    private func load() async {
        problem = nil
        // The list from the last time is there right away.
        let saved = app.lists.list("Devices", of: AppleDevice.self)
        if devices.isEmpty { devices = saved?.entries ?? [] }
        isLoading = devices.isEmpty
        do {
            devices = try await appleDevices()
            isNew = true
            oldDate = nil
            app.lists.save(devices, as: "Devices")
        } catch {
            if Task.isCancelled { return }
            if !devices.isEmpty { return oldDate = saved?.date }
            if await app.replaceList(of: site, for: nil) || Task.isCancelled { return }
            problem = error.localizedDescription
        }
        isLoading = false
    }

    /// Such as "Mac16,1".
    private var modelOfThisMac: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var name = [UInt8](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &name, &size, nil, 0)
        return String(decoding: name.prefix { $0 != 0 }, as: UTF8.self)
    }
}

extension AppleDevice.Kind {
    fileprivate var title: String {
        switch self {
        case .iPhone: "iPhone"
        case .iPad: "iPad"
        case .mac: "Mac"
        case .appleTV: "Apple TV"
        case .other: "Other"
        }
    }
}

extension AppleDevice {
    var symbol: String {
        let symbols = [
            ("Virtual", "macwindow"), ("MacBook", "macbook"), ("Mac mini", "macmini"), ("Mac Studio", "macstudio"),
            ("Mac Pro", "macpro.gen3"), ("iPod", "ipodtouch"), ("HomePod mini", "homepod.mini"), ("HomePod", "homepod"),
            ("Vision", "visionpro"), ("T2", "cpu"), ("Home", "house"),
        ]
        return switch kind {
        case .iPhone: "iphone"
        case .iPad: "ipad"
        case .appleTV: "appletv"
        case .mac, .other: symbols.first { name.contains($0.0) }?.1 ?? "desktopcomputer"
        }
    }
}

extension Picker {
    /// For the choice above a list, such as between iPhone and iPad.
    func aboveList() -> some View {
        pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 460)
            .padding(.vertical, 12)
    }
}

/// Stands in for a list that is empty, for whatever reason.
struct ListStatus: View {
    let isLoading: Bool
    let problem: String?
    /// What was searched for, if nothing was found. Nil if the list has something to show.
    let query: String?
    let tryAgain: () async -> Void

    var body: some View {
        if isLoading {
            ProgressView()
        } else if let problem {
            ContentUnavailableView {
                Label("The List Isn't Available", systemImage: "wifi.exclamationmark")
            } description: {
                Text(problem)
            } actions: {
                Button("Try Again") { Task { await tryAgain() } }
            }
        } else if let query, !query.isEmpty {
            ContentUnavailableView.search(text: query)
        }
    }
}

/// Says something about what is below, and offers to try it again.
struct NoticeBar: View {
    let text: String
    let tryAgain: () async -> Void
    @State private var isTrying = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(text, systemImage: "info.circle")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Try Again") {
                    isTrying = true
                    Task {
                        await tryAgain()
                        isTrying = false
                    }
                }
                .disabled(isTrying)
            }
            .font(.callout)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            Divider()
        }
    }
}

/// For a list that was saved the last time.
struct OldListBar: View {
    let date: Date
    let tryAgain: () async -> Void

    var body: some View {
        NoticeBar(
            text: "This list is from \(date.formatted(date: .abbreviated, time: .omitted)). The newest one isn't available right now.",
            tryAgain: tryAgain
        )
        .background(.background)
    }
}

/// Leads from the app's own list to the site's pages.
struct WebsiteButton: View {
    let site: Site
    @Environment(AppModel.self) private var app

    var body: some View {
        SwitchButton(title: "Switch to Web Page", symbol: "globe") { app.showWebsite(of: site.id) }
            .help("Open \(site.homePage.shortHost)")
    }
}

/// A button for the toolbar that says in words where it leads.
struct SwitchButton: View {
    let title: LocalizedStringKey
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                // The toolbar leaves less room next to words than next to a symbol.
                .padding(.leading, 4)
                .padding(.trailing, 6)
        }
    }
}
