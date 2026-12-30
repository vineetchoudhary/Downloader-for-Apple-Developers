import AppKit
import Downloads
import SwiftUI

/// One entry of the list: a download, or several that belong together.
enum ListItem: Identifiable {
    case single(Download)
    case batch(Download.Batch, [Download])

    var id: UUID {
        switch self {
        case .single(let download): download.id
        case .batch(let batch, _): batch.id
        }
    }

    /// What belongs together is one item, in the place of its first download.
    static func items(of downloads: [Download]) -> [ListItem] {
        var batches = Dictionary(grouping: downloads.filter { $0.batch != nil }) { $0.batch!.id }
        return downloads.compactMap { download in
            guard let batch = download.batch else { return .single(download) }
            return batches.removeValue(forKey: batch.id).map { .batch(batch, $0) }
        }
    }
}

/// Some downloads, and what can be done with all of them together.
struct Chosen {
    let downloads: [Download]
    /// Groups that someone chose by their own row, and not file by file.
    private let groups: Set<Download.Batch.ID>
    private let app: AppModel

    init(_ downloads: [Download], groups: Set<Download.Batch.ID> = [], in app: AppModel) {
        self.downloads = downloads
        self.groups = groups
        self.app = app
    }

    /// - Parameter rows: The IDs of downloads and batches. Of a batch, only what the list shows counts.
    init(rows: Set<UUID>, in app: AppModel) {
        self.init(rows.isEmpty ? [] : app.listed.filter { download in
            rows.contains(download.id) || download.batch.map { rows.contains($0.id) } == true
        }, groups: rows, in: app)
    }

    var isEmpty: Bool { downloads.isEmpty }

    // MARK: Files

    fileprivate var finished: [Download] { downloads.filter(\.isFinished) }
    var hasFiles: Bool { downloads.contains(where: \.isFinished) }
    /// What opens. A group opens as one folder, even while some of its files are still on their way.
    private var openable: (folders: [URL], files: [Download]) {
        let whole = Set(finished.compactMap(\.batch)).filter { groups.contains($0.id) && $0.hasOwnFolder(in: app) }
        return (whole.map(\.folder), finished.filter { $0.batch.map(whole.contains) != true })
    }

    /// Opening a hundred files by accident would be no fun.
    var canOpen: Bool {
        let (folders, files) = openable
        return hasFiles && folders.count + files.count <= 10
    }

    func open() {
        let (folders, files) = openable
        act(on: folders + files.compactMap(\.item)) { for file in $0 { NSWorkspace.shared.open(file) } }
    }

    func showInFinder() {
        act(on: items(from: finished)) { NSWorkspace.shared.activateFileViewerSelecting($0) }
    }

    func preview() {
        let files = finished.compactMap(\.item).filter(\.exists)
        if files.isEmpty { return sayThatTheyAreGone() }
        app.previews = files
        app.preview = files.first
    }

    /// What a drag takes along.
    var dragged: [URL] { items(from: finished).filter(\.exists) }

    /// Takes them off the list, too. An app that came out of an archive stays, because someone may be using it.
    func moveToTrash() {
        let finished = finished
        let files = items(from: finished, as: \.ownItem, sparesOthers: true).filter(\.exists)
        if files.isEmpty { return sayThatTheyAreGone() }
        NSWorkspace.shared.recycle(files) { [app] _, problem in
            Task { @MainActor in
                // Some disks have no Trash, and others need a password.
                if let problem, files.contains(where: \.exists) {
                    app.notice = .init(title: "This can't be moved to the Trash.", text: problem.localizedDescription)
                    return
                }
                app.downloads.remove(finished.map(\.id))
            }
        }
    }

    private func act(on files: [URL], _ action: ([URL]) -> Void) {
        let files = files.filter(\.exists)
        if files.isEmpty { sayThatTheyAreGone() } else { action(files) }
    }

    private func sayThatTheyAreGone() {
        // Of Xcode, someone may only have deleted the archive.
        let gone = finished.filter { $0.item?.exists != true }
        app.missing = .init(
            name: finished.count == 1 ? finished[0].name : name ?? "\(finished.count) files", downloads: gone.map(\.id),
            contents: gone.isEmpty && finished.count == 1 ? finished[0].item?.lastPathComponent : nil,
            disk: finished.lazy.compactMap(\.missingDisk).first
        )
    }

    /// Finished files that aren't there any more.
    var gone: [Download] { finished.filter { app.gone.contains($0.id) } }

    func downloadAgain(_ gone: [Download]) { app.downloads.downloadAgain(gone.map(\.id)) }

    /// The files themselves, or the folder of their own that a whole batch has.
    ///
    /// - Parameter sparesOthers: Whether a folder counts only if nothing else is in it.
    private func items(
        from downloads: [Download], as file: KeyPath<Download, URL?> = \.item, sparesOthers: Bool = false
    ) -> [URL] {
        let batches = Dictionary(grouping: downloads, by: \.batch)
        return batches.flatMap { batch, part in
            let files = part.compactMap { $0[keyPath: file] }
            guard let batch, batch.hasOwnFolder(in: app), app.downloads.downloads.count(where: { $0.batch == batch }) == part.count,
                  !sparesOthers || batch.folder.contains(only: files)
            else { return files }
            return [batch.folder]
        }
    }

    // MARK: Downloading

    var canPause: Bool { downloads.contains(where: \.canPause) }
    var canResume: Bool { downloads.contains { $0.state == .paused } }
    var canStartNow: Bool { downloads.contains { $0.state == .scheduled } }
    var canTryAgain: Bool { downloads.contains { $0.isRetrying || $0.hasFailed } }
    var canStartNext: Bool { downloads.contains { $0.state == .queued } }
    var canRenew: Bool { downloads.count == 1 && downloads[0].canRenew }
    var canCopyCommand: Bool { downloads.count == 1 && downloads[0].hasOwnLink }
    var canCheck: Bool {
        guard downloads.count == 1, let download = downloads.first else { return false }
        return download.isFinished ? !download.hasOnlyContents : download.hasOwnLink && !download.isInFinalStep
    }
    var canStopFinalStep: Bool { downloads.contains(where: \.isInFinalStep) }

    func pause() { for download in downloads where download.canPause { app.downloads.pause(download.id) } }
    func resume() { app.downloads.resume(downloads.filter { $0.state == .paused }.map(\.id)) }
    func startNow() { for download in downloads where download.state == .scheduled { app.downloads.startNow(download.id) } }
    func tryAgain() { app.downloads.resume(downloads.filter { $0.isRetrying || $0.hasFailed }.map(\.id)) }
    func startNext() { app.downloads.startNext(downloads.map(\.id)) }
    func renew() { app.renewing = downloads.first }
    func copyCommand() { if let download = downloads.first { app.copyCommand(for: download) } }
    func check() {
        guard let download = downloads.first else { return }
        if let file = download.file, !file.exists { return sayThatTheyAreGone() }
        app.check = .init(file: download.file, download: download.id)
    }
    func stopFinalStep() { for download in downloads where download.isInFinalStep { app.downloads.pause(download.id) } }

    var links: [String] { downloads.map(\.link.absoluteString) }

    func copyLinks() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(links.joined(separator: "\n"), forType: .string)
    }

    // MARK: Removing

    /// Those that would have to start from zero again.
    private var unfinished: [Download] { downloads.filter { !$0.isFinished && !$0.isInFinalStep && $0.bytesDone > 0 } }

    /// What all of them are called together: the name of the only one, or of what they belong to.
    private var name: String? {
        let batches = Set(downloads.map(\.batch))
        return downloads.count == 1 ? downloads[0].name : batches.count == 1 ? batches.first??.name : nil
    }

    var removeTitle: String {
        if unfinished.isEmpty { return "Remove from List" }
        if hasFiles, name == nil { return "Remove from List…" }
        return downloads.count == 1 ? "Cancel Download…" : "Cancel Downloads…"
    }

    /// Asks first if something would get lost.
    func remove() {
        let unfinished = unfinished
        if unfinished.isEmpty { return app.downloads.remove(downloads.map(\.id)) }
        let name = name
        let lost = sizeText(unfinished.reduce(0) { $0 + $1.bytesDone })
        app.question = AppModel.Question(
            downloads: downloads.map(\.id),
            title: name.map { "Cancel “\($0)”?" } ?? (hasFiles ? "Remove" : "Cancel") + " \(downloads.count) downloads?",
            explanation: "The \(lost) that arrived so far will be deleted." + (hasFiles ? " Files that are complete stay." : ""),
            action: hasFiles && name == nil ? "Remove" : downloads.count == 1 ? "Cancel Download" : "Cancel Downloads"
        )
    }
}

/// What a right-click on the list offers. It has only what applies to one of the downloads at least.
struct ChosenMenu: View {
    let chosen: Chosen

    var body: some View {
        let gone = chosen.gone, hasFiles = chosen.finished.count > gone.count
        if hasFiles {
            Button("Open", action: chosen.open).disabled(!chosen.canOpen)
            Button("Quick Look", action: chosen.preview)
            Button("Show in Finder", action: chosen.showInFinder)
        }
        if !gone.isEmpty { Button(hasFiles ? "Download Missing Files" : "Download Again") { chosen.downloadAgain(gone) } }
        if chosen.hasFiles { Divider() }
        if chosen.canStartNow { Button("Start Now", action: chosen.startNow) }
        if chosen.canPause { Button("Pause", action: chosen.pause) }
        if chosen.canResume { Button("Resume", action: chosen.resume) }
        if chosen.canTryAgain { Button("Try Again", action: chosen.tryAgain) }
        if chosen.canStartNext { Button("Download Next", action: chosen.startNext) }
        if chosen.canRenew { Button("Use New Link…", action: chosen.renew) }
        if chosen.canStopFinalStep {
            let isUnpacking = chosen.downloads.contains { $0.state == .unpacking }
            Button(isUnpacking ? "Stop Unpacking" : "Skip the Check", action: chosen.stopFinalStep)
        }
        Button(chosen.downloads.count == 1 ? "Copy Link" : "Copy Links", action: chosen.copyLinks)
        if chosen.canCopyCommand { Button("Copy as curl Command", action: chosen.copyCommand) }
        if chosen.canCheck, gone.isEmpty { Button("Compare with Checksum…", action: chosen.check) }
        Divider()
        if hasFiles { Button("Move to Trash", action: chosen.moveToTrash) }
        Button(chosen.removeTitle, action: chosen.remove)
    }
}

extension Download {
    /// The file, or what was in it.
    nonisolated var item: URL? {
        if let unpackedItem, unpackedItem.exists { unpackedItem } else { file }
    }

    /// What the app has made: the file, or what was in it if the archive is in the Trash.
    nonisolated fileprivate var ownItem: URL? { hasOnlyContents ? unpackedItem : file }

    /// The disk that the file was saved on, if it isn't connected. Nobody knows then whether the file is still there.
    nonisolated var missingDisk: String? {
        var place = folder.standardizedFileURL
        // Links can lead around in circles.
        for _ in 0..<40 {
            if place.exists { return nil }
            let parent = place.deletingLastPathComponent()
            if parent.path(percentEncoded: false) == "/Volumes/" { return place.lastPathComponent }
            // The folder for downloads can be a link to another disk.
            let target = try? FileManager.default.destinationOfSymbolicLink(atPath: place.path)
            place = target.map { URL(filePath: $0, relativeTo: parent).standardizedFileURL } ?? parent
        }
        return nil
    }

    /// A browser can't continue a file later, and in the end there is nothing left to pause.
    var canPause: Bool { isActive && !isInBrowser && !isInFinalStep }

    var hasFailed: Bool {
        if case .failed = state { true } else { false }
    }
}

extension [Download] {
    /// Those that are finished, but not where they were saved. A disk on the network can take its time, so this must not
    /// hold up the window.
    @concurrent nonisolated func gone() async -> [Download.ID] {
        filter { !Task.isCancelled && $0.isFinished && $0.item?.exists != true && $0.missingDisk == nil }.map(\.id)
    }
}

extension Download.Batch {
    /// Whether the files got a folder of their own, such as "whisper-large-v3".
    fileprivate func hasOwnFolder(in app: AppModel) -> Bool {
        if let isOwnFolder { return isOwnFolder }
        // Up to 3.2.0, the list didn't remember that. Such a folder has the name of the group. But many web pages are called
        // "Downloads", and that is the name of a folder for everything, too.
        let isSameName = folder.lastPathComponent == name.split(separator: "/").last.map(String.init)
        return isSameName && !app.preferences.isForDownloads(folder)
    }
}

extension URL {
    nonisolated var exists: Bool { FileManager.default.fileExists(atPath: path(percentEncoded: false)) }

    /// Whether a folder has no other files than these.
    fileprivate func contains(only files: [URL]) -> Bool {
        let known = Set(files.map { $0.standardizedFileURL.path(percentEncoded: false) })
        let all = FileManager.default.enumerator(at: self, includingPropertiesForKeys: [.isDirectoryKey])
        while let file = all?.nextObject() as? URL {
            let isFolder = (try? file.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            if !isFolder, file.lastPathComponent != ".DS_Store", !known.contains(file.standardizedFileURL.path(percentEncoded: false)) {
                return false
            }
        }
        return all != nil
    }
}
