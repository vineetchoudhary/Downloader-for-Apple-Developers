import Sites
import SwiftUI

/// All versions of Xcode, Android Studio, the installer for macOS, or the system for a device, to download with one click. For
/// Linux, those that are up to date.
struct VersionsView: View {
    let site: Site
    /// Nil if the versions aren't for a device.
    let device: AppleDevice?
    @Environment(AppModel.self) private var app
    @State private var versions: [SoftwareVersion] = []
    /// From when the list is, if a newer one isn't available.
    @State private var oldDate: Date?
    /// What is missing in the list, if someone didn't answer.
    @State private var notice: String?
    @State private var problem: String?
    @State private var isLoading = true
    @State private var query = ""
    @State private var position = ScrollPosition(edge: .top)
    /// Which versions someone wants to see: how finished they are, or which system they are for. Each list comes back to the
    /// last choice.
    @AppStorage private var lastChoice: String

    init(site: Site, device: AppleDevice? = nil) {
        self.site = site
        self.device = device
        let key = switch site.versions {
        case .androidStudio: "androidStudioStage"
        case .linux: "linuxSystem"
        default: "xcodeStage"
        }
        _lastChoice = AppStorage(wrappedValue: "", key)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !versions.isEmpty { introduction }
                ForEach(shown.families, id: \.self) { family in
                    // Above the list, there is the name already.
                    if !query.isEmpty { header(family, facts(about: family)) }
                    rows(for: shown.filter { $0.family == family })
                }
                let old = shown.filter { $0.isSigned == false }
                let new = shown.filter { $0.isSigned != false && $0.family == nil }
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
            .id([query, choice])
        }
        .scrollPosition($position)
        .onChange(of: [query, choice]) { position.scrollTo(edge: .top) }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let oldDate {
                OldListBar(date: oldDate, tryAgain: load)
            } else if let notice {
                NoticeBar(text: notice, tryAgain: load).background(.background)
            }
        }
        .safeAreaBar(edge: .top, spacing: 0) {
            // The search looks through all of them.
            if query.isEmpty, choices.count > 1 {
                Picker("Versions", selection: Binding { choice } set: { lastChoice = $0 }) {
                    ForEach(choices, id: \.self) { Text(title(of: $0)) }
                }
                .aboveList()
            }
        }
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
        case .linux: "For virtual machines"
        default: "From Apple"
        }
    }

    /// What someone should know before the first click.
    @ViewBuilder private var introduction: some View {
        let text: LocalizedStringKey? = switch site.versions {
        // Google's page shows them before it gives out the links.
        case .androidStudio: "By downloading Android Studio, you agree to [Google's terms](https://developer.android.com/studio/terms)."
        case .linux:
            "For virtual machines on Macs with Apple silicon, such as in [UTM](https://mac.getutm.app), Parallels or VMware Fusion."
        default: nil
        }
        if let text {
            VStack(alignment: .leading, spacing: 4) {
                let facts = facts(about: choice)
                if query.isEmpty, !facts.isEmpty { Text(facts).foregroundStyle(.primary) }
                Text(text)
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 14)
            .padding(.bottom, 2)
        }
    }

    private func facts(about family: String) -> String {
        switch family {
        case "Ubuntu": "The most popular Linux among developers. LTS versions get updates for five years, all others for nine months."
        case "Debian": "Stable rather than new. Ubuntu and many others are made from it."
        case "Fedora": "Gets new things early, with a new version every six months."
        case "Kali": "With tools for testing how secure computers and networks are."
        default: ""
        }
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
            .accessibilityLabel(isUnderWay ? "In the List: \(version.name)" : "Download \(version.name)")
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
            version.remark,
        ].compactMap(\.self).filter { !$0.isEmpty }
    }

    private var shown: [SoftwareVersion] {
        if query.isEmpty {
            let choice = choice
            return choice.isEmpty ? versions : versions.filter { $0.stage.rawValue == choice || $0.family == choice }
        }
        return versions.filter { $0.name.localizedStandardContains(query) || $0.build.localizedStandardContains(query) }
    }

    /// What there is to choose from above the list. An empty one stands for all versions.
    private var choices: [String] {
        switch site.versions {
        case .xcode, .androidStudio: [""] + versions.stages.map(\.rawValue)
        case .linux: versions.families
        // The others have hardly any unfinished versions.
        default: []
        }
    }

    /// The last choice, if there is still anything like that in the list.
    private var choice: String { choices.contains(lastChoice) ? lastChoice : choices.first ?? "" }

    private func title(of choice: String) -> String {
        switch SoftwareVersion.Stage(rawValue: choice) {
        case .canary: "Canary"
        case .beta: "Beta"
        // For release candidates. In full, the choice would be too wide for a small window.
        case .candidate: "RC"
        case .final: "Stable"
        case nil: choice.isEmpty ? "All" : choice
        }
    }

    /// What the list is called on disk.
    private var savedName: String {
        switch site.versions {
        case .macOS: "macOS"
        case .linux: "Linux"
        case .androidStudio: "Android Studio"
        default: "Xcode"
        }
    }

    /// Gets the list, and says what is missing in it.
    private func newest(after saved: [SoftwareVersion]) async throws -> (versions: [SoftwareVersion], notice: String?) {
        if let device { return (try await systemVersions(for: device), nil) }
        switch site.versions {
        case .macOS:
            let list = try await macInstallers(known: saved)
            let notice: String? = switch list.missing {
            case 0: nil
            case 1: "Apple didn't answer for one of the versions right now, so it's missing here."
            default: "Apple didn't answer for \(list.missing.formatted()) of the versions right now, so they are missing here."
            }
            return (list.versions, notice)
        case .linux:
            let list = try await linuxVersions(known: saved)
            return (list.versions, list.missing.isEmpty ? nil
                : "No answer from \(list.missing.formatted()) right now, so the newest version may be missing.")
        case .androidStudio: return (try await androidStudioVersions(), nil)
        default: return (try await xcodeVersions(), nil)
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
            let (versions, notice) = try await newest(after: saved?.entries ?? [])
            // Whoever has left in the meantime may have cut off a part of it.
            if Task.isCancelled { return }
            (self.versions, self.notice) = (versions, notice)
            oldDate = nil
            app.lists.save(versions, as: name, isComplete: notice == nil)
        } catch {
            if Task.isCancelled { return }
            if !versions.isEmpty { return oldDate = saved?.date }
            // The page about Linux only explains how to use the files.
            if site.versions != .linux, await app.replaceList(of: site, for: device) || Task.isCancelled { return }
            versions = []
            problem = error.localizedDescription
        }
        isLoading = false
    }
}
