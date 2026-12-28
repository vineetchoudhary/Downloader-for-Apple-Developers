import CoreServices
import Engine
import Foundation
import Observation
import Sites

/// Everything being downloaded, and the engine that does it.
@MainActor @Observable
public final class DownloadList {
    public enum EngineState: Equatable, Sendable {
        case stopped
        case starting
        case ready(version: String)
        case failed(String)
    }

    public var settings: DownloadSettings {
        didSet {
            guard settings != oldValue else { return }
            updateWakefulness()
            Task { await applySettings() }
        }
    }
    /// Why aria2 doesn't accept the extra options. None of them are used then.
    public private(set) var optionsProblem: String?

    /// The newest comes first.
    public private(set) var downloads: [Download]
    public private(set) var engineState = EngineState.stopped

    public var active: [Download] { downloads.filter(\.isActive) }
    public var bytesPerSecond: Int64 { active.reduce(0) { $0 + $1.bytesPerSecond } }

    @ObservationIgnored private let engine: DownloadEngine
    @ObservationIgnored private let sites: SiteList
    @ObservationIgnored private let file: URL?
    /// How long to wait before trying a lost connection again.
    @ObservationIgnored private let retryDelay: Duration
    @ObservationIgnored private var engineOptions = EngineOptions()
    @ObservationIgnored private var tasks: [Download.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var launch: Task<Void, any Error>?
    @ObservationIgnored private var wakefulness: (any NSObjectProtocol)?

    /// - Parameter file: Where to save the list. Without it, the list is gone after quitting.
    public init(
        engine: DownloadEngine, sites: SiteList, settings: DownloadSettings = DownloadSettings(), savedAt file: URL?,
        retryDelay: Duration = .seconds(10)
    ) {
        self.engine = engine
        self.sites = sites
        self.settings = settings
        self.file = file
        self.retryDelay = retryDelay
        downloads = file.flatMap { try? JSONDecoder().decode([Download].self, from: Data(contentsOf: $0)) } ?? []
    }

    public subscript(id: Download.ID) -> Download? {
        downloads.first { $0.id == id }
    }

    // MARK: Engine

    /// Starts the engine, and whatever was under way when the app last quit.
    public func startEngine() async {
        try? await launchEngine()
        for download in downloads where download.isActive && tasks[download.id] == nil { run(download.id) }
    }

    /// Stops everything. Whatever was under way continues at the next start.
    public func stopEngine() async {
        save()
        for task in tasks.values { task.cancel() }
        await engine.stop()
        engineState = .stopped
    }

    private func launchEngine() async throws {
        if case .ready = engineState { return }
        let launch = launch ?? Task {
            defer { self.launch = nil }
            engineState = .starting
            do {
                let version = try await engine.start()
                await applySettings()
                engineState = .ready(version: version)
            } catch {
                engineState = .failed(error.localizedDescription)
                throw error
            }
        }
        self.launch = launch
        try await launch.value
    }

    private func applySettings() async {
        let text = settings.engineOptions
        try? await engine.setLimits(
            downloadsAtOnce: settings.downloadsAtOnce, bytesPerSecond: settings.bytesPerSecond
        )
        let result: (options: EngineOptions, problem: String?)
        do {
            result = (try await engine.options(from: text), nil)
        } catch EngineError.stopped {
            // The next start brings us back here.
            return
        } catch {
            result = (EngineOptions(), error.localizedDescription)
        }
        // Someone may still be typing.
        guard text == settings.engineOptions else { return }
        (engineOptions, optionsProblem) = result
    }

    // MARK: Changing the list

    /// Downloads whatever a link leads to.
    public func add(_ link: URL, to folder: URL) {
        if let known = downloads.first(where: { $0.link == link && !$0.isFinished }) { return resume(known.id) }
        run(insert(link, siteID: sites.site(for: link)?.id, folder: folder))
    }

    /// Downloads a file that someone chose on a site's own page.
    ///
    /// - Parameter waiting: The download that the page was opened for, if any.
    public func add(_ file: RemoteFile, from site: Site, to folder: URL, for waiting: Download.ID? = nil) {
        // Signing in again leads to a file that is already partly here.
        let known = downloads.first { download in
            guard !download.isFinished else { return false }
            if download.fileName == nil { return download.id == waiting || download.link == file.source }
            let isSameName = download.originalName == safeFileName(file.name)
            return (isSameName || download.link == file.source) && download.isSame(as: file)
        }
        if known == nil {
            run(insert(file.source, siteID: site.id, folder: folder), with: file)
        } else if let known, !known.isActive {
            update(known.id) {
                $0.link = file.source
                $0.siteID = site.id
            }
            run(known.id, with: file)
        }
        // The same sign-in is good for everything else that was waiting for it.
        for other in downloads where other.siteID == site.id && other.state == .needsSignIn { resume(other.id) }
    }

    private func insert(_ link: URL, siteID: Site.ID?, folder: URL) -> Download.ID {
        let download = Download(id: UUID(), link: link, siteID: siteID, folder: folder)
        downloads.insert(download, at: 0)
        listDidChange()
        return download.id
    }

    /// Continues a download from where it stopped.
    public func resume(_ id: Download.ID) {
        guard let download = self[id], !download.isActive, !download.isFinished else { return }
        run(id)
    }

    public func pause(_ id: Download.ID) {
        guard let download = self[id], download.isActive else { return }
        tasks[id]?.cancel()
        update(id) {
            $0.state = .paused
            $0.bytesPerSecond = 0
        }
    }

    public func pauseAll() {
        for download in active { pause(download.id) }
    }

    public func resumeAll() {
        for download in downloads where download.state == .paused { resume(download.id) }
    }

    /// Takes a download off the list. A finished file stays; an unfinished one is deleted.
    public func remove(_ id: Download.ID) {
        guard let index = downloads.firstIndex(where: { $0.id == id }) else { return }
        let download = downloads.remove(at: index)
        listDidChange()
        let task = tasks.removeValue(forKey: id)
        task?.cancel()
        guard !download.isFinished, download.fileName != nil else { return }
        Task {
            await task?.value
            deleteUnfinishedFiles(of: download)
        }
    }

    public func removeFinished() {
        downloads.removeAll(where: \.isFinished)
        listDidChange()
    }

    // MARK: Downloading

    private func run(_ id: Download.ID, with file: RemoteFile? = nil) {
        let previous = tasks[id]
        update(id) { $0.state = .connecting }
        tasks[id] = Task {
            // After a pause, the engine may still be letting go of the file.
            await previous?.value
            await follow(id, startingWith: file)
        }
    }

    /// Sees a download through, until it is finished, paused, or needs someone.
    private func follow(_ id: Download.ID, startingWith file: RemoteFile?) async {
        var file = file
        var isResumable = false
        /// How much was here the last time something went wrong.
        var bytesAtSetback: Int64?
        while !Task.isCancelled, let download = self[id] {
            do {
                try await launchEngine()
                let site = sites.site(withID: download.siteID)
                let link = file?.source ?? download.link
                async let sha256 = sites.publishedSHA256(of: link, on: site)
                let current = if let file { file } else { try await lookUp(download, on: site) }
                // Its link may no longer be good in the next round.
                file = nil
                isResumable = current.isResumable
                try await fetch(current, sha256: sha256, for: id)
                return
            } catch {
                guard !Task.isCancelled, let download = self[id] else { return }
                if error as? EngineError == .stopped { engineState = .stopped }
                update(id) { $0.bytesPerSecond = 0 }
                let isStuck = bytesAtSetback == download.bytesDone
                switch nextStep(after: error, for: download, isStuck: isStuck, isResumable: isResumable) {
                case .lookAgain:
                    bytesAtSetback = download.bytesDone
                    update(id) { $0.state = .connecting }
                case .startOver:
                    startOver(id)
                    bytesAtSetback = 0
                    update(id) { $0.state = .connecting }
                case .waitForConnection:
                    update(id) { $0.state = .offline }
                    try? await Task.sleep(for: retryDelay)
                case .stop(let state):
                    update(id) { $0.state = state }
                    return
                }
            }
        }
    }

    private enum NextStep {
        case lookAgain, startOver, waitForConnection, stop(Download.State)
    }

    /// Many problems go away with a fresh link, for example when a signed one has expired. If not, the site
    /// gives a better reason than aria2 can. This can go on for as long as each round brings in more of the file.
    private func nextStep(
        after error: any Error, for download: Download, isStuck: Bool, isResumable: Bool
    ) -> NextStep {
        switch error {
        case DownloadProblem.needsSignIn: return .stop(.needsSignIn)
        // Where there used to be a file, a page can only mean that the site doesn't know us any more.
        case DownloadProblem.webPage: return .stop(download.fileName == nil ? .needsChoice : .needsSignIn)
        case let error as URLError where error.isAboutConnection && download.bytesDone > 0: return .waitForConnection
        // At first, an expired sign-in looks the same. And if the site did offer to continue, it is probably
        // only in trouble, so what is already here stays.
        case DownloadProblem.engine(.cannotContinue) where isStuck && !isResumable && download.bytesDone > 0:
            return .startOver
        case DownloadProblem.engine(.refused), DownloadProblem.engine(.cannotContinue),
             DownloadProblem.engine(.noConnection), DownloadProblem.engine(.other),
             DownloadProblem.notTheFile, EngineError.stopped:
            return isStuck ? .stop(.failed(error.localizedDescription)) : .lookAgain
        default: return .stop(.failed(error.localizedDescription))
        }
    }

    private func lookUp(_ download: Download, on site: Site?) async throws -> RemoteFile {
        switch try await sites.lookUp(download.link, referer: download.referer, as: site) {
        case .file(let file): return file
        case .signIn: throw DownloadProblem.needsSignIn
        case .webPage: throw DownloadProblem.webPage
        }
    }

    /// Hands a file to the engine and keeps its row up to date until it is complete.
    private func fetch(_ file: RemoteFile, sha256: String?, for id: Download.ID) async throws {
        try Task.checkCancellation()
        guard let download = prepare(id, for: file) else { return }
        do {
            try FileManager.default.createDirectory(at: download.folder, withIntermediateDirectories: true)
        } catch {
            throw DownloadProblem.noFolder(download.folder)
        }
        try checkSpace(for: download)
        let transfer = try await engine.add(
            file.link, named: download.unfinishedFile.lastPathComponent, in: download.folder,
            headers: file.headers, sha256: sha256, connections: settings.connectionsPerFile, options: engineOptions
        )
        do {
            while true {
                let status = try await engine.status(of: transfer)
                try Task.checkCancellation()
                // An expired sign-in often gets a web page instead of the file, and no error.
                if let size = file.size, let total = status.bytesTotal, total != size {
                    throw DownloadProblem.notTheFile
                }
                update(id) { $0.follow(status) }
                if case .failed(let failure) = status.state { throw DownloadProblem.engine(failure) }
                if status.state == .finished { return try finish(id, isVerified: sha256 != nil) }
                try await Task.sleep(for: .milliseconds(500))
            }
        } catch {
            // In a task of its own, because this one may have been cancelled by a pause.
            await Task { try? await engine.remove(transfer) }.value
            switch error {
            case DownloadProblem.notTheFile where download.bytesDone > 0: break
            // Nothing that arrived is of any use.
            case DownloadProblem.notTheFile, DownloadProblem.engine(.damaged): startOver(id)
            default: break
            }
            throw error
        }
    }

    /// Settles what the file is called, and starts over if the site has another version of it by now.
    private func prepare(_ id: Download.ID, for file: RemoteFile) -> Download? {
        guard let download = self[id] else { return nil }
        if download.fileName == nil {
            // One that has only just started has no file yet, but its name is taken.
            let taken = downloads.filter { !$0.isFinished && $0.folder == download.folder }.compactMap(\.fileName)
            let name = unusedFileName(safeFileName(file.name), in: download.folder, reserved: Set(taken))
            update(id) {
                $0.fileName = name
                $0.originalName = safeFileName(file.name)
            }
        } else if !download.isSame(as: file) || !download.progressFile.exists {
            startOver(id)
        }
        update(id) {
            $0.bytesTotal = file.size
            $0.marks = file.marks
            $0.referer = file.headers["Referer"]
        }
        save()
        return self[id]
    }

    /// Says so right away if a file won't fit, instead of after filling the disk with most of it.
    private func checkSpace(for download: Download) throws {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let total = download.bytesTotal, let volume = try? download.folder.resourceValues(forKeys: keys)
        else { return }
        // The second counts what macOS can clear away, but some external disks report zero.
        let free = max(Int64(volume.volumeAvailableCapacity ?? 0), volume.volumeAvailableCapacityForImportantUsage ?? 0)
        let needed = total - download.bytesDone
        if needed > free { throw DownloadProblem.noSpace(needed: needed, free: free) }
    }

    /// Gives a complete file its real name.
    private func finish(_ id: Download.ID, isVerified: Bool) throws {
        guard let download = self[id] else { return }
        var file = download.unfinishedFile
        // Without this mark, macOS would skip its safety check on downloaded apps.
        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String,
            kLSQuarantineAgentNameKey as String: ProcessInfo.processInfo.processName,
        ]
        try? file.setResourceValues(values)
        var name = download.name
        do {
            try FileManager.default.moveItem(at: file, to: download.folder.appending(path: name))
        } catch CocoaError.fileWriteFileExists {
            name = unusedFileName(name, in: download.folder)
            try FileManager.default.moveItem(at: file, to: download.folder.appending(path: name))
        }
        update(id) {
            $0.fileName = name
            $0.bytesTotal = $0.bytesDone
            $0.bytesPerSecond = 0
            $0.state = .finished(isVerified: isVerified)
        }
    }

    private func startOver(_ id: Download.ID) {
        guard let download = self[id] else { return }
        deleteUnfinishedFiles(of: download)
        update(id) { $0.bytesDone = 0 }
    }

    private func deleteUnfinishedFiles(of download: Download) {
        for file in [download.unfinishedFile, download.progressFile] {
            try? FileManager.default.removeItem(at: file)
        }
    }

    // MARK: Saving

    private func update(_ id: Download.ID, _ change: (inout Download) -> Void) {
        guard let index = downloads.firstIndex(where: { $0.id == id }) else { return }
        let state = downloads[index].state
        change(&downloads[index])
        if downloads[index].state != state { listDidChange() }
    }

    private func listDidChange() {
        save()
        updateWakefulness()
    }

    /// A Mac that goes to sleep stops downloading.
    private func updateWakefulness() {
        let isBusy = settings.keepsMacAwake && active.contains { $0.state != .offline }
        if isBusy, wakefulness == nil {
            wakefulness = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Downloading files")
        } else if !isBusy, let wakefulness {
            ProcessInfo.processInfo.endActivity(wakefulness)
            self.wakefulness = nil
        }
    }

    private func save() {
        guard let file else { return }
        try? JSONEncoder().encode(downloads).write(to: file, options: .atomic)
    }
}

extension Download {
    /// Takes over what the engine reports.
    fileprivate mutating func follow(_ transfer: Transfer) {
        // At first, aria2 doesn't know yet how much of the file is already here.
        if transfer.bytesDone > 0 { bytesDone = transfer.bytesDone }
        bytesTotal = transfer.bytesTotal ?? bytesTotal
        bytesPerSecond = transfer.bytesPerSecond
        switch transfer.state {
        case .waiting: state = .queued
        case .checking: state = .checking
        case .downloading: if transfer.bytesDone > 0 { state = .downloading }
        case .finished, .removed, .failed: break
        }
    }
}

extension URL {
    fileprivate var exists: Bool { FileManager.default.fileExists(atPath: path(percentEncoded: false)) }
}

extension URLError {
    /// Whether it can go away by itself, for example when the Mac wakes up.
    fileprivate var isAboutConnection: Bool {
        [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .dnsLookupFailed,
         .cannotConnectToHost, .dataNotAllowed, .internationalRoamingOff].contains(code)
    }
}

private enum DownloadProblem: LocalizedError {
    case needsSignIn
    case webPage
    case notTheFile
    case noFolder(URL)
    case noSpace(needed: Int64, free: Int64)
    case engine(Transfer.Failure)

    var errorDescription: String? {
        switch self {
        case .needsSignIn, .webPage, .notTheFile: "The site sent something else instead of this file."
        case .noFolder(let folder):
            "The folder “\(folder.lastPathComponent)” isn't there. If it's on another disk, connect that and try again."
        case .noSpace(let needed, let free):
            "This needs \(needed.formatted(.byteCount(style: .file))), but the disk has only "
                + "\(free.formatted(.byteCount(style: .file))) free."
        case .engine(.refused): "The site refused to send this file."
        case .engine(.cannotContinue): "The site didn't continue where this download stopped. Try again later."
        case .engine(.noConnection): "The connection was lost."
        case .engine(.diskFull): "There isn't enough free space on the disk."
        case .engine(.cannotSave):
            "The app isn't allowed to save in this folder. Check Files & Folders in System Settings, under Privacy & Security."
        case .engine(.damaged): "The file arrived damaged: it doesn't match its published checksum."
        case .engine(.other(let message)): "The download failed. \(message)"
        }
    }
}
