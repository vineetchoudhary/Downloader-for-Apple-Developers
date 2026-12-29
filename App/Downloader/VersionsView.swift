import Sites
import SwiftUI

/// All versions of Xcode, Android Studio, the installer for macOS, or the system for a device, to download with one click.
struct VersionsView: View {
    let site: Site
    /// Nil if the versions aren't for a device.
    var device: AppleDevice?
    @Environment(AppModel.self) private var app
    @State private var versions: [SoftwareVersion] = []
    /// From when the list is, if a newer one isn't available.
    @State private var oldDate: Date?
    @State private var problem: String?
    @State private var isLoading = true
    @State private var query = ""
    @State private var position = ScrollPosition(edge: .top)

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if site.versions == .androidStudio, !versions.isEmpty { terms }
                let old = shown.filter { $0.isSigned == false }
                let new = shown.filter { $0.isSigned != false }
                // Without a choice between the two, there is nothing to explain.
                if versions.contains(where: { $0.isSigned == false }), !new.isEmpty {
                    header("Can be installed", "Apple still signs these versions.")
                }
                rows(for: new)
                if !old.isEmpty {
                    header(
                        "Can't be installed any more",
                        device?.isVirtual == true
                            ? "Apple no longer signs these versions for virtual machines, only for Macs."
                            : "Apple no longer signs these versions, so the device refuses them."
                    )
                }
                rows(for: old)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 18)
            // Without a new identity, a shorter list can stay blank if the longer one was scrolled down.
            .id(query)
        }
        .scrollPosition($position)
        .onChange(of: query) { position.scrollTo(edge: .top) }
        .safeAreaInset(edge: .top, spacing: 0) { if let oldDate { OldListBar(date: oldDate, tryAgain: load) } }
        .overlay {
            ListStatus(isLoading: isLoading, problem: problem, query: shown.isEmpty ? query : nil) { await load() }
            if !isLoading, problem == nil, versions.isEmpty {
                ContentUnavailableView(
                    "No System Files", systemImage: device?.symbol ?? "doc",
                    description: Text("Apple updates this device only over the air, and doesn't offer files for it.")
                )
            }
        }
        .searchable(text: $query, prompt: site.versions == .xcode ? "Search Xcode versions" : "Search versions")
        .navigationTitle(device?.name ?? site.name)
        .navigationSubtitle(device?.identifier ?? subtitle)
        .toolbar { ToolbarItem { WebsiteButton(site: site) } }
        .task { await load() }
    }

    private var subtitle: String {
        switch site.versions {
        case .xcode: "Xcode"
        case .androidStudio: "From Google"
        default: "From Apple"
        }
    }

    /// Google's page shows them before it gives out the links.
    private var terms: some View {
        Text("By downloading Android Studio, you agree to [Google's terms](https://developer.android.com/studio/terms).")
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.top, 14)
            .padding(.bottom, 2)
    }

    private func header(_ title: String, _ explanation: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title3.bold())
            Text(explanation).font(.callout).foregroundStyle(.secondary)
        }
        .padding(.top, 20)
        .padding(.bottom, 6)
        .accessibilityAddTraits(.isHeader)
    }

    private func rows(for versions: [SoftwareVersion]) -> some View {
        ForEach(versions) { version in
            row(for: version)
            if version.id != versions.last?.id { Divider().padding(.leading, 46) }
        }
    }

    private func row(for version: SoftwareVersion) -> some View {
        HStack(spacing: 14) {
            Image(systemName: device?.symbol ?? site.symbol)
                .font(.title2)
                .foregroundStyle(color(of: version))
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(version.name).font(.headline)
                    if let badge = badge(of: version) {
                        Text(badge)
                            .font(.caption.bold())
                            .foregroundStyle(.purple)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(.purple.opacity(0.14), in: .capsule)
                    }
                }
                Text(facts(about: version).joined(separator: "  ·  "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            let isUnderWay = app.downloads.downloads.contains { $0.link == version.file.link && !$0.isFinished }
            Button(isUnderWay ? "In the List" : "Download") {
                if isUnderWay { app.selection = .all } else { app.add(version, from: site) }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .accessibilityLabel("Download \(version.name)")
        }
        .padding(.vertical, 12)
    }

    private func badge(of version: SoftwareVersion) -> LocalizedStringKey? {
        switch version.stage {
        case .canary: "Canary"
        case .beta: "Beta"
        case .candidate, .final: nil
        }
    }

    private func color(of version: SoftwareVersion) -> Color {
        if version.isSigned == false { return .secondary }
        return version.stage == .final ? .accentColor : .purple
    }

    private func facts(about version: SoftwareVersion) -> [String] {
        [
            version.build,
            version.date?.formatted(date: .abbreviated, time: .omitted),
            version.file.size.map(sizeText) ?? version.roughSize,
            version.neededMacOS.map { "Needs macOS \($0) or later" },
            version.macs == .alsoIntel ? "Also for Intel Macs" : nil,
            version.macs == .fewNew ? "Only for a few new Macs" : nil,
        ].compactMap(\.self).filter { !$0.isEmpty }
    }

    private var shown: [SoftwareVersion] {
        query.isEmpty ? versions : versions.filter {
            $0.name.localizedStandardContains(query) || $0.build.localizedStandardContains(query)
        }
    }

    /// What the list is called on disk.
    private var savedName: String {
        switch site.versions {
        case .macOS: "macOS"
        case .androidStudio: "Android Studio"
        default: "Xcode"
        }
    }

    private func newest() async throws -> [SoftwareVersion] {
        if let device { return try await systemVersions(for: device) }
        return switch site.versions {
        case .macOS: try await macInstallers()
        case .androidStudio: try await androidStudioVersions()
        default: try await xcodeVersions()
        }
    }

    private func load() async {
        problem = nil
        let name = device?.identifier ?? savedName
        // The list from the last time is there right away.
        let saved = app.lists.list(name, of: SoftwareVersion.self)
        if versions.isEmpty { versions = saved?.entries ?? [] }
        isLoading = versions.isEmpty
        do {
            versions = try await newest()
            oldDate = nil
            app.lists.save(versions, as: name)
        } catch {
            if Task.isCancelled { return }
            if !versions.isEmpty { return oldDate = saved?.date }
            if await app.replaceList(of: site, for: device) || Task.isCancelled { return }
            versions = []
            problem = error.localizedDescription
        }
        isLoading = false
    }
}
