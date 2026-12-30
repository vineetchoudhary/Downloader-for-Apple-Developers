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
            if settings.quietHours != oldValue.quietHours { watchQuietHours() }
            turns.startNext()
            Task { await applySettings() }
        }
    }
    /// Why aria2 doesn't accept the extra options. None of them are used then.
    public private(set) var optionsProblem: String?

    /// The newest comes first.
    public private(set) var downloads: [Download]
    public private(set) var engineState = EngineState.stopped
    /// What someone can choose from, for downloads that turned out to be several files.
    public private(set) var fileLists: [Download.ID: FileList] = [:]
    /// When the quiet hours end. Nil outside of them.
    public private(set) var quietUntil: Date?
    /// What they do to downloads right now. Nil outside of them.
    public var quietEffect: QuietHours.Effect? { quietUntil == nil ? nil : settings.quietHours?.effect }

    /// Called when a download starts for the first time. By then, it is clear what the file is called.
    @ObservationIgnored public var didStart: ((Download) -> Void)?
    /// Called when a download comes to an end, or needs someone. Not after a pause.
    @ObservationIgnored public var didStop: ((Download) -> Void)?
    /// Called when a new link has turned out to be for a download that had stopped, and that one goes on with it.
    @ObservationIgnored public var didContinue: ((Download) -> Void)?
    /// Called when nothing goes on by itself any more, and there are new files. Not if someone has just paused or
    /// cancelled the last download, because then someone is there.
    @ObservationIgnored public var didFinishAll: (() -> Void)?

    public var active: [Download] { downloads.filter(\.isActive) }
    public var bytesPerSecond: Int64 { active.reduce(0) { $0 + $1.bytesPerSecond } }
    /// How long everything will take at this speed, in seconds. Nil if nobody knows.
    public var timeLeft: TimeInterval? {
        let active = active, speed = active.reduce(0) { $0 + $1.bytesPerSecond }
        let bytes = active.reduce(0) { $0 + max(0, ($1.bytesTotal ?? 0) - $1.bytesDone) }
        return speed > 0 && bytes > 0 ? Double(bytes) / Double(speed) : nil
    }

    @ObservationIgnored private let engine: DownloadEngine
    @ObservationIgnored private let sites: SiteList
    @ObservationIgnored private let file: URL?
    /// How long to wait before trying a lost connection again.
    @ObservationIgnored private let retryDelay: Duration
    @ObservationIgnored private let now: () -> Date
    /// How often to look at the clock. It can jump, for example when the Mac wakes up.
    @ObservationIgnored private let clockInterval: Duration
    /// Tests have neither Apple's certificate nor a site that is known for its limits.
    @ObservationIgnored var testRoot: SecCertificate?
    @ObservationIgnored var publishedLimit: (String) -> Int? = publishedConnectionLimit(of:)
    /// How long to leave a site in peace before trying again: longer each time, and no more after about four hours.
    @ObservationIgnored var breaks: [Duration] = [.seconds(60), .seconds(300), .seconds(900)] + Array(repeating: .seconds(1800), count: 7)
    /// Throws if the disk has no Trash.
    @ObservationIgnored var discard: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    /// How much room is left on the disk of a folder. Nil if it doesn't say.
    @ObservationIgnored var freeSpace: (URL) -> Int64? = \.freeSpace
    @ObservationIgnored private var engineOptions = EngineOptions()
    @ObservationIgnored private var turns: Turns!
    /// How many connections each host put up with, if it refused more.
    @ObservationIgnored private var learnedLimits: [String: Int] = [:]
    /// Where each download is in the list. Models can have thousands of files, so searching takes too long.
    @ObservationIgnored private var places: [Download.ID: Int] = [:]
    /// Hosts that can't be reached right now, and the download that keeps trying.
    @ObservationIgnored private var unreachable: [String: Download.ID] = [:]
    @ObservationIgnored private var tasks: [Download.ID: Task<Void, Never>] = [:]
    /// What still clears up after downloads that someone has taken off the list.
    @ObservationIgnored private var cleaning: [Download.ID: Task<Void, Never>] = [:]
    /// Those that are on their way right now, and still need room on their disk.
    @ObservationIgnored private var arriving: Set<Download.ID> = []
    /// Complete files that can only be checked once there is a connection.
    @ObservationIgnored private var waitingForConnection: Set<Download.ID> = []
    @ObservationIgnored private var launch: Task<Void, any Error>?
    @ObservationIgnored private var wakefulness: (any NSObjectProtocol)?
    /// Whether the list has changed since `takeStock` last looked at it.
    @ObservationIgnored private var isNews = false
    /// Whether anything was under way then.
    @ObservationIgnored private var wasBusy = false
    /// Whether a file has arrived since the list last became busy.
    @ObservationIgnored private var hasNewFiles = false
    /// Whether it was a person who stopped the last download that stopped.
    @ObservationIgnored private var someoneIsThere = false
    @ObservationIgnored private var clock: Task<Void, Never>?
    /// Looks for disks that aren't there.
    @ObservationIgnored private var diskWatch: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?

    /// - Parameter file: Where to save the list. Without it, the list is gone after quitting.
    public init(
        engine: DownloadEngine, sites: SiteList, settings: DownloadSettings = DownloadSettings(), savedAt file: URL?,
        retryDelay: Duration = .seconds(10), clockInterval: Duration = .seconds(30), now: @escaping () -> Date = { Date() }
    ) {
        self.engine = engine
        self.sites = sites
        self.settings = settings
        self.file = file
        self.retryDelay = retryDelay
        self.clockInterval = clockInterval
        self.now = now
        downloads = file.map(Self.read) ?? []
        updatePlaces()
        for index in downloads.indices where downloads[index].hasStepsLeft { beginAgain(&downloads[index]) }
        turns = Turns { [unowned self] in isFull } mayStart: { [unowned self] in mayStart($0) }
        watchQuietHours()
    }

    /// Reads the saved list. An entry that this version can't read doesn't take the others along, and the file stays as it was
    /// under another name.
    private static func read(_ file: URL) -> [Download] {
        struct Entry: Decodable {
            let download: Download?
            init(from decoder: any Decoder) { download = try? Download(from: decoder) }
        }
        guard let data = try? Data(contentsOf: file) else { return [] }
        let entries = try? JSONDecoder().decode([Entry].self, from: data)
        let downloads = entries?.compactMap(\.download) ?? []
        if downloads.count != entries?.count {
            let folder = file.deletingLastPathComponent()
            let name = unusedFileName("\(file.deletingPathExtension().lastPathComponent) (not readable).json", in: folder)
            try? data.write(to: folder.appending(path: name))
        }
        return downloads
    }

    public subscript(id: Download.ID) -> Download? {
        let downloads = downloads
        return places[id].map { downloads[$0] }
    }

    /// Has to follow whenever a download is added or taken off.
    private func updatePlaces() {
        places = Dictionary(downloads.enumerated().map { ($1.id, $0) }) { first, _ in first }
    }

    // MARK: Engine

    /// Starts the engine, and whatever was under way when the app last quit.
    public func startEngine() async {
        finishUp()
        watchDisks()
        try? await launchEngine()
        for download in inLine where download.isActive && tasks[download.id] == nil { run(download.id) }
    }

    /// Goes on with files that were complete, but not yet compared or unpacked. For that, nobody needs the engine.
    private func finishUp() {
        let complete = downloads.filter { $0.isInFinalStep && tasks[$0.id] == nil }
        if !complete.isEmpty {
            // If one of them makes the app crash, it has to know about that the next time.
            saveNow()
            listDidChange()
        }
        for download in complete { startFinalSteps(download.id) }
        // The app may have been closed while it was still clearing up. What is under way does that itself.
        let others = downloads.filter { $0.isFinished && ($0.isArchive || AppleArchive.isArchive($0.name)) }
        if others.isEmpty { return }
        Task {
            for download in others where self[download.id]?.isInFinalStep != true {
                await Workshop.clear(leftBehindAs: download.workshopName, in: download.folder)
            }
        }
    }

    /// Settles what is left to do for a complete file. The state alone doesn't say, because comparing is saved as unpacking.
    private func beginAgain(_ download: inout Download) {
        let next = nextStep(for: download)
        download.state = .finished(isVerified: download.isRight == true)
        download.waitsForDisk = nil
        if [Download.Remark.notComparedYet, Download.Remark.notUnpackedYet].contains(download.remark) { download.remark = nil }
        // A disk can take longer than the app, or be somewhere else.
        if next != download.state, download.missingDisk != nil {
            download.waitsForDisk = true
            download.remark = download.remark ?? (next == .unpacking ? Download.Remark.notUnpackedYet : Download.Remark.notComparedYet)
            return
        }
        let restarts = (download.restarts ?? 0) + 1
        download.restarts = nil
        // Someone may have deleted the file, and the list notices that by itself. Or the settings are others by now.
        if next == download.state || !download.folder.appending(path: download.name).exists { return }
        if restarts > 2 {
            // Something is wrong with this one.
            download.remark = next == .unpacking ? Download.Remark.notUnpacked("The app was closed in the middle of it.")
                : download.wanted == nil ? Download.Remark.notComparedByApple : Download.Remark.notCompared
        } else {
            download.state = next
            download.restarts = restarts
        }
    }

    /// In the order in which they start: first those that were running, and those that someone wants next. Then the oldest.
    private var inLine: [Download] {
        // The newest comes first in the list, but files that were chosen together stand in their own order.
        var groups: [[Download]] = []
        for download in downloads {
            if let batch = download.batch, batch == groups.last?.last?.batch {
                groups[groups.endIndex - 1].append(download)
            } else {
                groups.append([download])
            }
        }
        func place(of download: Download) -> Int {
            ![.queued, .scheduled].contains(download.state) ? 0 : download.isPreferred == true ? 1 : 2
        }
        return groups.reversed().flatMap(\.self).sorted { place(of: $0) < place(of: $1) }
    }

    /// Stops everything. Whatever was under way continues at the next start.
    public func stopEngine() async {
        saveNow()
        diskWatch?.cancel()
        diskWatch = nil
        let tasks = Array(tasks.values), all = tasks + cleaning.values
        for task in tasks { task.cancel() }
        // Someone may be waiting to quit. But aria2 has to say first which files are complete by now, and a half unpacked
        // Xcode shouldn't stay behind.
        await Task { for task in all { await task.value } }.wait(atMost: .seconds(2))
        await engine.stop()
        // Something may have arrived in the last moment.
        saveNow()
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
        try? await engine.setSpeedLimit(speedLimit)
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
    ///
    /// - Parameter isSorted: Whether the folder for its kind of file comes first, if there is one.
    public func add(_ link: URL, to folder: URL, isSorted: Bool = false) {
        if let known = downloads.first(where: { $0.link == link && !$0.isFinished }) { return resume(known.id) }
        run(insert(link, siteID: sites.site(for: link)?.id, folder: folder, isSorted: isSorted))
    }

    /// Downloads a file that someone chose on a site's own page.
    ///
    /// - Parameters:
    ///   - own: The download that the browser has started, if nobody else can get the file.
    ///   - isSorted: Whether the folder for its kind of file comes first, if there is one.
    ///   - waiting: The download that the page was opened for, if any.
    public func add(
        _ file: RemoteFile, startedAs own: BrowserDownload? = nil, from site: Site, to folder: URL, isSorted: Bool = false,
        for waiting: Download.ID? = nil
    ) {
        // Signing in again leads to a file that is already partly here.
        let known = downloads.first { download in
            guard !download.isFinished else { return false }
            if download.fileName == nil { return download.id == waiting || download.link == file.source }
            let isSameName = download.originalName == safeFileName(file.name)
            return (isSameName || download.link == file.source) && download.isSame(as: file)
        }
        if known == nil {
            run(insert(file.source, siteID: site.id, folder: folder, isSorted: isSorted), with: file, startedAs: own)
        } else if let known, !known.isActive || known.isRetrying {
            update(known.id) {
                $0.link = file.source
                $0.siteID = site.id
            }
            run(known.id, with: file, startedAs: own)
        } else if let own {
            Task { await own.cancel() }
        }
        // The same sign-in is good for everything else that was waiting for it.
        for other in downloads where other.siteID == site.id && other.state == .needsSignIn { resume(other.id) }
    }

    /// Downloads the files that someone chose from a list.
    ///
    /// - Parameters:
    ///   - site: Whose sign-in the files need, if any.
    ///   - folder: Gets the files, with any folders that they belong in.
    ///   - isOwnFolder: Whether that folder is only for these files.
    ///   - isSorted: Whether the folder for its kind of file comes first, if there is only one file.
    ///   - waiting: The download that turned out to be this list, if any. The files take its place.
    public func add(
        _ files: [FileList.File], from list: FileList, on site: Site? = nil, to folder: URL, isOwnFolder: Bool = false,
        isSorted: Bool = false, for waiting: Download.ID? = nil
    ) {
        if let waiting { remove(waiting) }
        let batch = files.count > 1 ? Download.Batch(id: UUID(), name: list.title, folder: folder, isOwnFolder: isOwnFolder) : nil
        let known = Set(downloads.filter { !$0.isFinished }.map(\.link))
        let new = files.filter { !known.contains($0.link) }.map { file in
            let names = file.safeNames
            var download = Download(
                link: file.link, siteID: (site ?? sites.site(for: file.link))?.id,
                folder: names.dropLast().reduce(folder) { $0.appending(component: $1, directoryHint: .isDirectory) }
            )
            download.originalName = names.last
            download.batch = batch
            download.sha256 = file.sha256
            download.bytesTotal = file.size
            // Several belong together.
            download.isSorted = isSorted && batch == nil
            return download
        }
        downloads.insert(contentsOf: new, at: 0)
        updatePlaces()
        listDidChange()
        for download in new { run(download.id) }
        for link in files.map(\.link) where known.contains(link) {
            downloads.first { $0.link == link }.map { resume($0.id) }
        }
    }

    private func insert(_ link: URL, siteID: Site.ID?, folder: URL, isSorted: Bool) -> Download.ID {
        var download = Download(link: link, siteID: siteID, folder: folder)
        download.isSorted = isSorted
        downloads.insert(download, at: 0)
        updatePlaces()
        listDidChange()
        return download.id
    }

    /// Continues a download from where it stopped. One that waits to try again does so right away.
    public func resume(_ id: Download.ID) {
        guard let download = self[id], !download.isActive || download.isRetrying, !download.isFinished else { return }
        run(id)
    }

    public func pause(_ id: Download.ID) {
        guard let download = self[id], download.isActive else { return }
        tasks[id]?.cancel()
        update(id) {
            // Everything has arrived by then, so there is nothing to continue.
            $0.state = !download.isInFinalStep ? .paused
                : .finished(isVerified: download.state == .unpacking && download.isRight == true)
            $0.bytesPerSecond = 0
            $0.isPreferred = nil
        }
        someoneIsThere = true
        // The last bytes may arrive just now, and then there can be more to do.
        startFinalSteps(id)
    }

    /// Leaves out those that would have to start over.
    public func pauseAll() {
        for download in active where !download.isInBrowser && !download.isInFinalStep { pause(download.id) }
    }

    public func resumeAll() { resume(downloads.filter { $0.state == .paused }.map(\.id)) }

    /// Continues several downloads. The oldest goes first, like when they were new.
    public func resume(_ ids: some Sequence<Download.ID>) {
        let ids = Set(ids)
        for download in inLine where ids.contains(download.id) { resume(download.id) }
    }

    /// Gets finished files once more, for example because someone has deleted them.
    public func downloadAgain(_ ids: some Sequence<Download.ID>) {
        let ids = Set(ids)
        for download in inLine where ids.contains(download.id) && download.isFinished {
            update(download.id) {
                $0.state = .queued
                $0.bytesDone = 0
                // It may have become another file since, with another checksum. Only the marks can tell.
                if $0.marks.isEmpty { $0.sha256 = nil }
                $0.fileName = nil
                $0.unpackedName = nil
                $0.isSignedByApple = nil
                $0.isRight = nil
                $0.keepsArchive = nil
                $0.restarts = nil
            }
            run(download.id)
        }
    }

    /// Unpacks archives that are here already, for those who only decide then that they want that.
    public func unpack(_ ids: some Sequence<Download.ID>) {
        for id in ids {
            // If there is a remark, someone should have a look at the file first.
            guard let download = self[id], download.isFinished, download.isLooseArchive, download.unpackedName == nil,
                  download.remark == nil, download.file?.exists == true
            else { continue }
            update(id) {
                $0.isRight = $0.state == .finished(isVerified: true)
                $0.state = .unpacking
            }
            startFinalSteps(id)
        }
    }

    /// Lets downloads start before all others that wait.
    public func startNext(_ ids: some Sequence<Download.ID>) {
        let ids = Set(ids).filter { self[$0]?.state == .queued }
        for id in ids { update(id) { $0.isPreferred = true } }
        turns.moveToFront(ids)
        save()
    }

    /// Goes on with another link to the same file, for example because the old one has expired.
    ///
    /// Throws if the link leads to something else. Then everything stays as it is.
    public func renew(_ id: Download.ID, with link: URL) async throws {
        guard let download = self[id] else { return }
        guard download.canRenew else { throw NewLinkProblem.isUnderWay }
        // Without its disk, there is nothing to compare. That must not look as if nothing had arrived.
        guard download.folder.exists else { throw DownloadProblem.noFolder(download.folder) }
        let file: RemoteFile
        do {
            file = try await lookUp(link, on: sites.site(for: link))
        } catch DownloadProblem.needsSignIn {
            throw NewLinkProblem.needsSignIn
        } catch DownloadProblem.webPage, DownloadProblem.severalFiles {
            throw NewLinkProblem.notAFile
        }
        let result = await look(at: download, comparedWith: file)
        // Someone may have removed or resumed it in the meantime.
        guard !Task.isCancelled, let now = self[id] else { return }
        guard now.canRenew else { throw NewLinkProblem.isUnderWay }
        switch result {
        case .same: break
        // Next to nothing is here yet, so starting over costs nothing.
        case .nothingToCompare: startOver(id)
        case .different: throw NewLinkProblem.anotherFile(size: file.size == download.bytesTotal ? nil : file.size)
        case .cannotContinue: throw NewLinkProblem.cannotContinue
        }
        goOn(id, with: link, to: file)
    }

    private func goOn(_ id: Download.ID, with link: URL, to file: RemoteFile) {
        update(id) {
            $0.link = link
            $0.siteID = sites.site(for: link)?.id
            // It has been compared, so it doesn't matter if the new place marks its files in another way.
            $0.marks = file.marks
        }
        run(id, with: file)
    }

    /// If a new link leads to a file that is already partly here, the old download goes on with it.
    private func handOver(_ id: Download.ID, to file: RemoteFile) async -> Bool {
        let stopped = downloads.filter { $0.id != id && $0.canRenew && $0.originalName == safeFileName(file.name) }
        for old in stopped {
            // Nobody has said that it is the same file. If its own site marks it in another way now, it is a new version.
            guard old.link.shortHost != self[id]?.link.shortHost || old.isSame(as: file),
                  await look(at: old, comparedWith: file) == .same, !Task.isCancelled,
                  let new = self[id], self[old.id]?.canRenew == true
            else { continue }
            remove(id)
            goOn(old.id, with: new.link, to: file)
            didContinue?(old)
            return true
        }
        return false
    }

    /// Finds out whether a stopped download can go on with a file from somewhere else. The marks don't say enough: parts
    /// of a big archive can all have the same size and date, and every server marks the same file in its own way.
    private func look(at download: Download, comparedWith file: RemoteFile) async -> SameFile.Result {
        guard let size = file.size else { return .cannotContinue }
        guard size == download.bytesTotal else { return .different }
        return await SameFile(unfinished: download.unfinishedFile, progress: download.progressFile).compare(with: file)
    }

    /// Makes a command for the Terminal that gets the same file.
    public func curlCommand(for id: Download.ID) async throws -> CurlCommand {
        guard let download = self[id] else { throw CancellationError() }
        return try await sites.curlCommand(
            for: download.link, named: download.originalName, referer: download.referer, as: sites.site(withID: download.siteID)
        )
    }

    /// Remembers a checksum that someone has for a file. It is compared as soon as everything is here.
    ///
    /// - Parameter checksum: Nil to forget the one that is there.
    public func expect(_ checksum: Checksum?, for id: Download.ID) {
        update(id) {
            $0.wanted = checksum
            // Then there is nothing any more that the file could differ from.
            let isAboutIt = [Download.Remark.differs, Download.Remark.notCompared].contains($0.remark)
            if checksum == nil, isAboutIt { $0.remark = nil }
        }
        save()
    }

    /// For a finished file that matches a checksum that someone had. It counts the next time, too.
    public func markVerified(_ id: Download.ID, by checksum: Checksum) {
        guard self[id]?.isFinished == true else { return }
        update(id) {
            $0.wanted = checksum
            $0.state = .finished(isVerified: true)
            $0.remark = nil
        }
        save()
    }

    /// Doesn't wait for the end of the quiet hours. The next time, it does again.
    public func startNow(_ id: Download.ID) {
        update(id) {
            $0.ignoresQuietHours = true
            $0.pauseEnd = quietUntil
            if $0.state == .scheduled { $0.state = waitingState(of: $0) }
        }
        save()
        turns.startNext()
    }

    /// Takes a download off the list. A finished file stays; an unfinished one is deleted.
    public func remove(_ id: Download.ID) { remove([id]) }

    public func remove(_ ids: some Sequence<Download.ID>) {
        let ids = Set(ids)
        let removed = downloads.filter { ids.contains($0.id) }
        downloads.removeAll { ids.contains($0.id) }
        updatePlaces()
        for id in ids where fileLists[id] != nil { fileLists[id] = nil }
        if removed.contains(where: \.isActive) { someoneIsThere = true }
        listDidChange()
        for download in removed {
            let task = tasks.removeValue(forKey: download.id)
            task?.cancel()
            let isArchive = download.isArchive || AppleArchive.isArchive(download.name)
            guard download.fileName != nil, !download.isFinished || isArchive else { continue }
            cleaning[download.id] = Task {
                await task?.value
                if !download.isFinished {
                    deleteUnfinishedFiles(of: download)
                    if let batch = download.batch { deleteEmptyFolders(from: download.folder, upTo: batch.folder) }
                }
                // After a crash, something hidden may still be there. Later, nobody would look for it any more.
                if isArchive { await Workshop.clear(leftBehindAs: download.workshopName, in: download.folder) }
                cleaning[download.id] = nil
            }
        }
    }

    public func removeFinished() {
        remove(downloads.filter(\.isFinished).map(\.id))
    }

    // MARK: Downloading

    private func run(_ id: Download.ID, with file: RemoteFile? = nil, startedAs own: BrowserDownload? = nil) {
        let previous = tasks[id]
        // It may only be waiting to try again.
        previous?.cancel()
        update(id) {
            $0.state = .connecting
            $0.remark = nil
            $0.differsFromList = nil
            $0.waitsForDisk = nil
        }
        tasks[id] = Task {
            // After a pause, the engine may still be letting go of the file. And by then, all of it may be here.
            await previous?.value
            if self[id]?.isComplete == true {
                await own?.cancel()
                await takeFinalSteps(id)
            } else if let file, let own {
                await follow(own, of: file, for: id)
            } else {
                await follow(id, startingWith: file)
            }
        }
    }

    /// Sees a download through, until it is finished, paused, or needs someone.
    private func follow(_ id: Download.ID, startingWith file: RemoteFile?) async {
        var file = file
        var isResumable = false
        /// How much was here the last time something went wrong.
        var bytesAtSetback: Int64?
        /// Where it is trying to get by with fewer connections.
        var hosts: Set<String> = []
        /// The breaks that are left, and how much was here before the last one.
        var breaks = breaks[...]
        var bytesAtBreak: Int64 = 0
        defer { stopTrying(id) }
        while !Task.isCancelled, let download = self[id] {
            do {
                // Someone may have to sign in or choose, so what is behind a link gets settled right away. Only
                // the file itself waits for its turn.
                if file == nil, download.fileName == nil, download.originalName == nil {
                    let found = try await lookUp(download, on: sites.site(withID: download.siteID))
                    if await handOver(id, to: found) || Task.isCancelled { return }
                    update(id) {
                        $0.originalName = safeFileName(found.name)
                        $0.bytesTotal = found.size
                    }
                    file = found
                }
                if let disk = self[id]?.missingDisk { throw DownloadProblem.noDisk(disk) }
                if !turns.isFree(for: id) { update(id) { $0.state = waitingState(of: $0) } }
                let start = ContinuousClock.now
                await turns.wait(id)
                defer { turns.finish(id) }
                guard !Task.isCancelled, let download = self[id] else { return }
                if download.isPreferred != nil { update(id) { $0.isPreferred = nil } }
                // By now, a signed link may have run out.
                if ContinuousClock.now - start > .seconds(30) { file = nil }
                update(id) { $0.state = .connecting }
                try await launchEngine()
                let site = sites.site(withID: download.siteID)
                let current = if let file { file } else { try await lookUp(download, on: site) }
                // Its link may no longer be good in the next round.
                file = nil
                stopTrying(id)
                isResumable = current.isResumable
                hosts.formUnion([download.link.shortHost, current.link.shortHost])
                // By now, it's a new version. The checksum was for the old one.
                if !download.isSame(as: current) { update(id) { $0.sha256 = nil } }
                let sha256 = if let known = self[id]?.sha256 { PublishedSHA256(known, isCertain: true) } else {
                    await sites.publishedSHA256(of: current, on: site)
                }
                try await fetch(current, sha256: sha256, for: id)
            } catch {
                guard !Task.isCancelled, let download = self[id] else { return }
                if error as? EngineError == .stopped { engineState = .stopped }
                update(id) { $0.bytesPerSecond = 0 }
                let isStuck = bytesAtSetback == download.bytesDone
                let mayUseFewer = hosts.contains { (connectionLimit(of: $0) ?? settings.connectionsPerFile) > 1 }
                switch nextStep(
                    after: error, for: download, isStuck: isStuck, isResumable: isResumable, mayUseFewer: mayUseFewer
                ) {
                case .lookAgain:
                    bytesAtSetback = download.bytesDone
                    update(id) { $0.state = .connecting }
                case .useFewerConnections:
                    bytesAtSetback = download.bytesDone
                    for host in hosts {
                        let limit = min(connectionLimit(of: host) ?? 16, settings.connectionsPerFile)
                        learnedLimits[host] = limit > 4 ? 4 : 1
                    }
                    update(id) { $0.state = .connecting }
                    // The site has to notice first that the others are gone.
                    try? await Task.sleep(for: retryDelay)
                case .startOver:
                    startOver(id)
                    bytesAtSetback = 0
                    update(id) { $0.state = .connecting }
                case .waitForTurn: break
                case .waitForConnection:
                    unreachable[download.link.shortHost] = unreachable[download.link.shortHost] ?? id
                    update(id) { $0.state = .offline }
                    try? await Task.sleep(for: retryDelay)
                    passOn(id)
                case .stop(let state):
                    guard case .failed(let reason) = state else {
                        update(id) { $0.state = state }
                        return
                    }
                    // It made no difference, so it wasn't the number of connections.
                    for host in hosts { learnedLimits[host] = nil }
                    // Whenever more of the file has arrived, it was worth it.
                    if download.bytesDone > bytesAtBreak { breaks = self.breaks[...] }
                    guard settings.triesAgain, mayPass(error), let pause = breaks.popFirst() else {
                        update(id) { $0.state = state }
                        if case DownloadProblem.noDisk = error { waitForDisk(id) }
                        return
                    }
                    bytesAtBreak = download.bytesDone
                    bytesAtSetback = nil
                    stopTrying(id)
                    let seconds = TimeInterval(pause.components.seconds)
                    update(id) {
                        $0.state = .retrying(reason: reason.replacing(" Try again later.", with: ""), at: now() + seconds)
                    }
                    try? await Task.sleep(for: pause)
                    if !Task.isCancelled { update(id) { $0.state = .connecting } }
                }
                continue
            }
            return await takeFinalSteps(id)
        }
    }

    /// Takes the final steps in a task of their own, after whatever is still under way.
    private func startFinalSteps(_ id: Download.ID) {
        let previous = tasks[id]
        tasks[id] = Task {
            await previous?.value
            await takeFinalSteps(id)
        }
    }

    /// What comes after everything has arrived.
    private func takeFinalSteps(_ id: Download.ID) async {
        guard !Task.isCancelled else { return }
        await compare(id)
        await unpack(id)
        if !Task.isCancelled, self[id]?.restarts != nil {
            update(id) { $0.restarts = nil }
            save()
        }
    }

    /// Whether a problem that ended a download can go away without anyone doing something about it.
    private func mayPass(_ error: any Error) -> Bool {
        switch error {
        case DownloadProblem.engine(.refused), DownloadProblem.engine(.busy), DownloadProblem.engine(.cannotContinue),
             DownloadProblem.engine(.noConnection), DownloadProblem.engine(.other), EngineError.stopped:
            true
        case LinkProblem.siteError(let status): status >= 500 || status == 408 || status == 429
        // A name that nobody knows is more likely a typing error.
        case let error as URLError: error.isAboutConnection && error.code != .cannotFindHost
        default: false
        }
    }

    private enum NextStep {
        case lookAgain, useFewerConnections, startOver, waitForTurn, waitForConnection, stop(Download.State)
    }

    /// Many problems go away with a fresh link, for example when a signed one has expired. If not, the site
    /// gives a better reason than aria2 can. This can go on for as long as each round brings in more of the file.
    private func nextStep(
        after error: any Error, for download: Download, isStuck: Bool, isResumable: Bool, mayUseFewer: Bool
    ) -> NextStep {
        switch error {
        case DownloadProblem.heldBack: return .waitForTurn
        case DownloadProblem.needsSignIn: return .stop(.needsSignIn)
        case DownloadProblem.severalFiles(let list):
            fileLists[download.id] = list
            return .stop(.hasFiles)
        case DownloadProblem.webPage where download.fileName == nil || download.needsPage == true:
            return .stop(.needsChoice)
        // Where there used to be a file, a page can only mean that the site doesn't know us any more.
        case DownloadProblem.webPage: return .stop(.needsSignIn)
        case let error as URLError where error.code == .notConnectedToInternet: return .waitForConnection
        // If nothing is known about the file yet, the link may simply be wrong.
        case let error as URLError where error.isAboutConnection && (download.bytesDone > 0 || download.originalName != nil):
            return .waitForConnection
        // At first, an expired sign-in looks the same. And if the site did offer to continue, it is probably
        // only in trouble, so what is already here stays.
        case DownloadProblem.engine(.cannotContinue) where isStuck && !isResumable && download.bytesDone > 0:
            return .startOver
        case DownloadProblem.engine(.busy) where mayUseFewer: return .useFewerConnections
        // Some sites say nothing about it, and just hang up.
        case DownloadProblem.engine(.refused) where isStuck && mayUseFewer,
             DownloadProblem.engine(.noConnection) where isStuck && mayUseFewer:
            return .useFewerConnections
        case DownloadProblem.engine(.refused), DownloadProblem.engine(.busy), DownloadProblem.engine(.cannotContinue),
             DownloadProblem.engine(.noConnection), DownloadProblem.engine(.other),
             DownloadProblem.notTheFile, EngineError.stopped:
            return isStuck ? .stop(.failed(error.localizedDescription)) : .lookAgain
        default: return .stop(.failed(error.localizedDescription))
        }
    }

    private func lookUp(_ download: Download, on site: Site?) async throws -> RemoteFile {
        try await lookUp(download.link, referer: download.referer, size: download.bytesTotal, on: site)
    }

    private func lookUp(_ link: URL, referer: String? = nil, size: Int64? = nil, on site: Site?) async throws -> RemoteFile {
        switch try await sites.lookUp(link, referer: referer, as: site, size: size) {
        case .file(let file): return file
        case .files(let list): throw DownloadProblem.severalFiles(list)
        case .signIn: throw DownloadProblem.needsSignIn
        case .webPage: throw DownloadProblem.webPage
        }
    }

    /// Hands a file to the engine and keeps its row up to date until it is complete.
    private func fetch(_ file: RemoteFile, sha256: PublishedSHA256?, for id: Download.ID) async throws {
        try Task.checkCancellation()
        guard let download = try prepare(id, for: file) else { return }
        try makeRoom(for: download)
        arriving.insert(id)
        defer { arriving.remove(id) }
        let transfer = try await engine.add(
            file.link, named: download.unfinishedFile.lastPathComponent, in: download.folder,
            headers: file.headers, sha256: sha256?.value, connections: settings.connectionsPerFile, options: engineOptions,
            connectionLimit: [download.link, file.link].compactMap { connectionLimit(of: $0.shortHost) }.min()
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
                if hasToWait(id, whileItIs: status.state) {
                    // aria2 can take a while to let go of a big file, and nobody has to wait for that.
                    update(id) {
                        $0.state = .scheduled
                        $0.bytesPerSecond = 0
                    }
                    throw DownloadProblem.heldBack
                }
                try await Task.sleep(for: .milliseconds(500))
            }
        } catch {
            // In a task of its own, because this one may have been cancelled by a pause.
            let last = await Task {
                try? await engine.remove(transfer)
                return try? await engine.status(of: transfer)
            }.value
            let isHere = last?.state == .finished && (file.size == nil || last?.bytesDone == file.size)
            switch error {
            // The last bytes can arrive at the same moment. aria2 keeps no notes about a complete file, so it would start over.
            case is CancellationError where isHere, DownloadProblem.heldBack where isHere:
                if let last { update(id) { $0.follow(last) } }
                try finish(id, isVerified: sha256 != nil)
                // After a pause, the rest gets a task of its own.
                if !Task.isCancelled { return }
            case DownloadProblem.notTheFile where download.bytesDone > 0: break
            // Nothing that arrived is of any use.
            case DownloadProblem.notTheFile: startOver(id)
            case DownloadProblem.engine(.damaged) where sha256?.isCertain == true: startOver(id)
            // The checksum may be wrong itself, so someone has to decide. Without the progress, trying again
            // starts over.
            case DownloadProblem.engine(.damaged):
                try? FileManager.default.removeItem(at: download.progressFile)
                update(id) {
                    $0.bytesDone = $0.bytesTotal ?? $0.bytesDone
                    $0.differsFromList = true
                }
                throw DownloadProblem.differsFromList
            case DownloadProblem.engine:
                // All that aria2 knows is that it can't write any more.
                if let disk = self[id]?.missingDisk { throw DownloadProblem.noDisk(disk) }
            default: break
            }
            throw error
        }
    }

    /// Settles what the file is called, and starts over if the site has another version of it by now.
    private func prepare(_ id: Download.ID, for file: RemoteFile) throws -> Download? {
        guard var download = self[id] else { return nil }
        let isNew = download.fileName == nil, wanted = download.originalName ?? safeFileName(file.name)
        if isNew, download.isSorted == true, let folder = FileKind(ofFileNamed: wanted).flatMap({ settings.kindFolders[$0] }) {
            download.folder = folder
        }
        // Without its disk, nobody knows what is there. That must not look as if nothing had arrived.
        if let disk = download.missingDisk { throw DownloadProblem.noDisk(disk) }
        if isNew {
            let folder = download.folder
            // One that has only just started has no file yet, but its name is taken.
            let taken = downloads.filter { !$0.isFinished && $0.folder == folder }.compactMap(\.fileName)
            let name = unusedFileName(wanted, in: folder, reserved: Set(taken))
            update(id) {
                $0.folder = folder
                $0.fileName = name
                $0.originalName = wanted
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
        if isNew { self[id].map { didStart?($0) } }
        return self[id]
    }

    /// Says so right away if a file won't fit, instead of after filling the disk with most of it.
    private func makeRoom(for download: Download) throws {
        do {
            try FileManager.default.createDirectory(at: download.folder, withIntermediateDirectories: true)
        } catch {
            throw DownloadProblem.noFolder(download.folder)
        }
        guard download.bytesTotal != nil, let free = freeSpace(download.folder) else { return }
        // The others on this disk have the room only once their bytes arrive. One that was paused just now brings no more.
        let others = arriving.compactMap { self[$0] }
            .filter { $0.id != download.id && $0.isActive && $0.folder.disk == download.folder.disk }
        let left = max(0, others.reduce(free) { $0 - roomNeeded(by: $1) }), needed = roomNeeded(by: download)
        if needed > left { throw DownloadProblem.noSpace(needed: needed, free: left) }
    }

    /// How much more of the disk a download is going to take. On some disks, a file has all of its room from the start.
    private func roomNeeded(by download: Download) -> Int64 {
        let taken = (try? download.unfinishedFile.resourceValues(forKeys: [.fileAllocatedSizeKey]))?.fileAllocatedSize ?? 0
        return max(0, (download.bytesTotal ?? 0) - max(download.bytesDone, Int64(taken)))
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
            // Someone's own checksum still has to be compared, and counts more.
            $0.isRight = isVerified && download.wanted == nil
            $0.state = nextStep(for: $0)
        }
    }

    /// What comes when everything is here.
    private func nextStep(for download: Download) -> Download.State {
        let hasPieces = sites.hasPieces(of: download.link, on: sites.site(withID: download.siteID))
        return download.isRight != true && (download.wanted != nil || hasPieces) ? .comparing : stateAfterCheck(of: download)
    }

    /// What comes when it has been compared with its checksum, too.
    private func stateAfterCheck(of download: Download) -> Download.State {
        let isXcode = sites.site(withID: download.siteID)?.isApples == true && AppleArchive.isArchive(download.name)
        return isXcode && settings.unpacksXcode || download.isLooseArchive && settings.unpacksArchives
            ? .unpacking : .finished(isVerified: download.isRight == true)
    }

    /// Takes Xcode out of its archive, if Apple has signed that. Or whatever is in another archive, which then goes to
    /// the Trash.
    private func unpack(_ id: Download.ID) async {
        guard let download = self[id], download.state == .unpacking else { return }
        let file = download.folder.appending(path: download.name)
        do {
            if download.isArchive {
                let name = try await Archive(file: file, workshopName: download.workshopName).unpack()
                let isGone = (try? discard(file)) != nil
                update(id) {
                    $0.unpackedName = name
                    if !isGone {
                        $0.keepsArchive = true
                        $0.remark = $0.remark ?? Download.Remark.archiveStays
                    }
                    $0.state = .finished(isVerified: $0.isRight == true)
                }
            } else {
                let names = try await AppleArchive(file: file, testRoot: testRoot, workshopName: download.workshopName).unpack()
                update(id) {
                    $0.isSignedByApple = true
                    $0.unpackedName = names.first
                    $0.state = .finished(isVerified: $0.isRight == true)
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            if error as? AppleArchive.Problem == .notFromApple {
                let isGone = (try? discard(file)) != nil
                update(id) {
                    $0.bytesDone = 0
                    $0.state = .failed((isGone ? error : DownloadProblem.fakeStays).localizedDescription)
                }
            } else {
                update(id) {
                    $0.remark = Download.Remark.notUnpacked(error.localizedDescription)
                    $0.state = .finished(isVerified: $0.isRight == true)
                }
            }
        }
    }

    /// Compares a complete file with the checksum that someone has for it, or with Apple's list of its pieces.
    private func compare(_ id: Download.ID) async {
        guard let download = self[id], download.state == .comparing else { return }
        let file = download.folder.appending(path: download.name)
        if let wanted = download.wanted {
            let found = try? await Checksum(wanted.kind, of: file), isRight = found == wanted
            guard !Task.isCancelled else { return }
            // The file stays, because the checksum may be the one that is wrong.
            return update(id) {
                $0.remark = isRight ? nil : found == nil ? Download.Remark.notCompared : Download.Remark.differs
                $0.isRight = isRight
                $0.state = isRight ? stateAfterCheck(of: $0) : .finished(isVerified: false)
            }
        }
        let isRight = await matchesPieces(file, of: download)
        guard !Task.isCancelled else { return }
        if isRight == false {
            try? FileManager.default.removeItem(at: file)
            update(id) {
                $0.bytesDone = 0
                $0.state = .failed(DownloadProblem.engine(.damaged).localizedDescription)
            }
        } else {
            update(id) {
                if isRight == nil { $0.remark = Download.Remark.notComparedByApple }
                $0.state = .finished(isVerified: isRight == true)
            }
        }
    }

    /// Compares a complete file with Apple's list of its pieces, as soon as there is a connection. Nil if there is no list.
    private func matchesPieces(_ file: URL, of download: Download) async -> Bool? {
        var isConnected = false
        while !Task.isCancelled {
            let isRight = try? await sites.match(file, from: download.link)
            if isRight != nil || isConnected { return isRight }
            do {
                _ = try await lookUp(download, on: sites.site(withID: download.siteID))
                isConnected = true
            } catch let error as URLError where error.isAboutConnection {
                // This can take days, and it isn't what made the app quit.
                update(download.id) { $0.restarts = nil }
                save()
                waitingForConnection.insert(download.id)
                updateWakefulness()
                try? await Task.sleep(for: retryDelay)
                waitingForConnection.remove(download.id)
                updateWakefulness()
            } catch {
                isConnected = true
            }
        }
        return nil
    }

    /// Accepts a file that doesn't match its checksum, because lists can be wrong too.
    public func keepAnyway(_ id: Download.ID) {
        guard self[id]?.canKeepAnyway == true else { return }
        do {
            try finish(id, isVerified: false)
            update(id) { $0.remark = "Doesn't match its checksum" }
            startFinalSteps(id)
        } catch {
            update(id) { $0.state = .failed(error.localizedDescription) }
        }
    }

    /// Keeps a row up to date while the browser saves its file.
    private func follow(_ own: BrowserDownload, of file: RemoteFile, for id: Download.ID) async {
        do {
            guard !Task.isCancelled, try prepare(id, for: file) != nil else { throw CancellationError() }
            // The browser can't continue what was here before.
            startOver(id)
            update(id) {
                $0.needsPage = true
                $0.isInBrowser = true
            }
            guard let download = self[id] else { throw CancellationError() }
            try makeRoom(for: download)
            arriving.insert(id)
            defer { arriving.remove(id) }
            own.save(to: download.unfinishedFile)
            let interval = Duration.milliseconds(250)
            while own.state == .running {
                try await Task.sleep(for: interval)
                update(id) {
                    $0.bytesPerSecond = max(0, own.bytesDone - $0.bytesDone) * 4
                    $0.bytesDone = own.bytesDone
                    if $0.bytesDone > 0 { $0.state = .downloading }
                }
            }
            if case .failed(let reason) = own.state { throw DownloadProblem.browser(reason) }
            update(id) { $0.isInBrowser = false }
            try finish(id, isVerified: false)
        } catch {
            await own.cancel()
            startOver(id)
            update(id) {
                $0.isInBrowser = false
                $0.bytesPerSecond = 0
                if !(error is CancellationError) { $0.state = .failed(error.localizedDescription) }
            }
            if case DownloadProblem.noDisk = error { waitForDisk(id) }
            return
        }
        await takeFinalSteps(id)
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

    /// Cancelling a model shouldn't leave its folders behind.
    private func deleteEmptyFolders(from folder: URL, upTo top: URL) {
        var folder = folder
        while folder.path().hasPrefix(top.path()) {
            guard rmdir(folder.path(percentEncoded: false)) == 0 else { return }
            folder.deleteLastPathComponent()
        }
    }

    // MARK: Taking turns

    private var isFull: Bool { turns.running.count >= settings.downloadsAtOnce }

    private func mayStart(_ id: Download.ID) -> Bool {
        guard let download = self[id] else { return true }
        if isHeldBack(download) { return false }
        let host = download.link.shortHost
        // One is enough to find out when it's back. Otherwise all files of a model would fail one after another. But one that
        // waits for the end of the quiet hours doesn't find out anything.
        if let other = unreachable[host], other != id, self[other].map(isHeldBack) != true { return false }
        // The limit is for all files from there together.
        return connectionLimit(of: host) == nil || !turns.running.contains { self[$0]?.link.shortHost == host }
    }

    /// Lets the others from the same host go on.
    private func stopTrying(_ id: Download.ID) {
        guard let host = unreachable.first(where: { $0.value == id })?.key else { return }
        unreachable[host] = nil
        turns.startNext()
    }

    /// Lets the next one from the same host try. It may be only this file that can't be reached.
    private func passOn(_ id: Download.ID) {
        guard let host = unreachable.first(where: { $0.value == id })?.key,
              let next = turns.first(where: { self[$0].map { $0.link.shortHost == host && !isHeldBack($0) } == true })
        else { return }
        unreachable[host] = next
        turns.startNext()
    }

    private func connectionLimit(of host: String) -> Int? {
        [publishedLimit(host), learnedLimits[host]].compactMap(\.self).min()
    }

    private func isHeldBack(_ download: Download) -> Bool {
        quietEffect == .pause && download.ignoresQuietHours != true
    }

    /// Whether a download has to give way to the quiet hours. The check at the end needs no connection, so that goes on.
    func hasToWait(_ id: Download.ID, whileItIs state: Transfer.State) -> Bool {
        state != .checking && self[id].map(isHeldBack) == true
    }

    private func waitingState(of download: Download) -> Download.State {
        isHeldBack(download) ? .scheduled : .queued
    }

    /// What all downloads together may take, in bytes per second. Nil for no limit.
    private var speedLimit: Int64? {
        guard case .slowDown(let bytesPerSecond) = quietEffect else { return nil }
        return bytesPerSecond
    }

    private func watchQuietHours() {
        clock?.cancel()
        clock = nil
        checkClock(isNew: true)
        guard settings.quietHours != nil else { return }
        clock = Task { [weak self, clockInterval] in
            while !Task.isCancelled {
                try? await Task.sleep(for: clockInterval)
                self?.checkClock()
            }
        }
    }

    /// - Parameter isNew: Whether the hours are others now. They can end at the same time as before, and still do something else.
    private func checkClock(isNew: Bool = false) {
        let time = now()
        let hours = settings.quietHours.flatMap { $0.contains(time) ? $0 : nil }
        let end = hours?.nextChange(after: time)
        guard end != quietUntil || isNew else { return }
        quietUntil = end
        Task { try? await engine.setSpeedLimit(speedLimit) }
        for download in downloads where download.ignoresQuietHours == true {
            // It counts until the end of this pause, even if that comes at another time by now.
            let isOver = quietEffect != .pause || (download.pauseEnd ?? .distantFuture) <= time
            update(download.id) {
                $0.ignoresQuietHours = isOver ? nil : true
                $0.pauseEnd = isOver ? nil : end
            }
            save()
        }
        for download in downloads where [.queued, .scheduled].contains(download.state) {
            update(download.id) { $0.state = waitingState(of: $0) }
        }
        turns.startNext()
    }

    // MARK: Missing disks

    private func waitForDisk(_ id: Download.ID) {
        update(id) { $0.waitsForDisk = true }
        watchDisks()
    }

    /// Goes on with whatever needs a disk that isn't there yet, as soon as it is.
    private func watchDisks() {
        guard diskWatch == nil, downloads.contains(where: { $0.waitsForDisk == true }) else { return }
        diskWatch = Task { [weak self, retryDelay] in
            while let waiting = self?.downloads.filter({ $0.waitsForDisk == true }), !waiting.isEmpty {
                try? await Task.sleep(for: retryDelay)
                let found = await waiting.withDisk()
                if Task.isCancelled { return }
                self?.goOnWithDisk(found)
            }
            self?.diskWatch = nil
        }
    }

    private func goOnWithDisk(_ ids: [Download.ID]) {
        // Someone may have done something about them in the meantime.
        let waiting = ids.filter { self[$0]?.waitsForDisk == true }
        if waiting.isEmpty { return }
        for id in waiting where self[id]?.hasStepsLeft == true { update(id) { beginAgain(&$0) } }
        finishUp()
        resume(waiting)
    }

    // MARK: Saving

    private func update(_ id: Download.ID, _ change: (inout Download) -> Void) {
        guard let place = places[id] else { return }
        let old = downloads[place]
        change(&downloads[place])
        let download = downloads[place]
        guard download.state != old.state else { return }
        // Someone has only compared the file with a checksum, so that is no news.
        if old.isFinished, download.isFinished { return save() }
        if download.isFinished { hasNewFiles = true }
        if !download.isActive { someoneIsThere = false }
        listDidChange()
        if !download.isActive, download.state != .paused { didStop?(download) }
    }

    /// Several changes often come at once, for example when a model with a thousand files is paused.
    private func listDidChange() {
        save()
        guard !isNews else { return }
        isNews = true
        Task {
            isNews = false
            takeStock()
        }
    }

    private func takeStock() {
        updateWakefulness()
        let isBusy = downloads.contains(where: \.isActive)
        if isBusy, !wasBusy { hasNewFiles = false }
        let isDone = !isBusy && wasBusy && hasNewFiles && !someoneIsThere
        wasBusy = isBusy
        if isDone { didFinishAll?() }
    }

    /// A Mac that goes to sleep stops downloading.
    private func updateWakefulness() {
        let isBusy = settings.keepsMacAwake
            && downloads.contains { $0.isActive && $0.state != .offline && !waitingForConnection.contains($0.id) }
        if isBusy, wakefulness == nil {
            wakefulness = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Downloading files")
        } else if !isBusy, let wakefulness {
            ProcessInfo.processInfo.endActivity(wakefulness)
            self.wakefulness = nil
        }
    }

    private func save() {
        guard file != nil, saving == nil else { return }
        saving = Task {
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { saveNow() }
        }
    }

    private func saveNow() {
        saving?.cancel()
        saving = nil
        guard let file else { return }
        // Version 3.1.0 doesn't know two of the states, and would lose the whole list because of them. After a start,
        // these two lead to the same.
        let downloads = downloads.map { download in
            var download = download
            if download.isRetrying { download.state = .queued }
            if download.state == .comparing { download.state = .unpacking }
            return download
        }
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

extension [Download] {
    /// Those whose disk is there. One on the network can take its time, so this must not hold up the window.
    @concurrent fileprivate func withDisk() async -> [Download.ID] { filter { $0.missingDisk == nil }.map(\.id) }
}

extension URL {
    var exists: Bool { FileManager.default.fileExists(atPath: path(percentEncoded: false)) }

    /// Where the disk of a folder begins.
    fileprivate var disk: URL? { (try? resourceValues(forKeys: [.volumeURLKey]))?.volume }

    fileprivate var freeSpace: Int64? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let disk = try? resourceValues(forKeys: keys) else { return nil }
        // The second counts what macOS can clear away, but some external disks report zero.
        return max(Int64(disk.volumeAvailableCapacity ?? 0), disk.volumeAvailableCapacityForImportantUsage ?? 0)
    }
}

extension URLError {
    /// Whether it can go away by itself, for example when the Mac wakes up.
    fileprivate var isAboutConnection: Bool {
        [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost, .dnsLookupFailed,
         .cannotConnectToHost, .dataNotAllowed, .internationalRoamingOff].contains(code)
    }
}

/// Why a download can't go on with a new link.
private enum NewLinkProblem: LocalizedError {
    case needsSignIn, notAFile, cannotContinue, isUnderWay
    /// - Parameter size: Nil if only what is in it differs.
    case anotherFile(size: Int64?)

    var errorDescription: String? {
        switch self {
        case .needsSignIn: "This link needs a sign-in. Open the site from the sidebar, sign in, and click the download there."
        case .notAFile: "This link doesn't lead straight to a file."
        case .isUnderWay: "This download has gone on in the meantime. Pause it first if you want to use another link."
        case .cannotContinue: "The site behind this link can't continue a file. Paste it as a new download, which starts over."
        case .anotherFile(let size?): "This link leads to another file, with \(size.formatted(.byteCount(style: .file)))."
        case .anotherFile(nil): "This link leads to another version of the file."
        }
    }
}

private enum DownloadProblem: LocalizedError {
    case needsSignIn
    case webPage
    case severalFiles(FileList)
    case notTheFile
    /// The quiet hours have begun.
    case heldBack
    case noDisk(String)
    case noFolder(URL)
    case noSpace(needed: Int64, free: Int64)
    case engine(Transfer.Failure)
    /// Doesn't match a checksum that may be out of date.
    case differsFromList
    /// Not from Apple, and on a disk without a Trash.
    case fakeStays
    case browser(String)

    var errorDescription: String? {
        switch self {
        case .needsSignIn, .webPage, .severalFiles, .notTheFile, .heldBack:
            "The site sent something else instead of this file."
        case .differsFromList: "The file doesn't match the checksum next to it on the site. One of them may be out of date."
        case .fakeStays: "This archive isn't the way Apple signed it. Don't open it, and delete it."
        case .browser(let reason): "The download failed. \(reason)"
        case .noDisk(let name): "The disk “\(name)” isn't connected. This download goes on as soon as it is."
        case .noFolder(let folder):
            "The folder “\(folder.lastPathComponent)” isn't there. If it's on another disk, connect that and try again."
        case .noSpace(let needed, let free):
            "This needs \(needed.formatted(.byteCount(style: .file))), but the disk has only "
                + "\(free.formatted(.byteCount(style: .file))) left for it."
        case .engine(.refused): "The site refused to send this file."
        case .engine(.busy): "The site has too much to do right now. Try again later."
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
