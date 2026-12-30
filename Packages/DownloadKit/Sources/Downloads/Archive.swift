import Foundation

/// An archive from the internet: ZIP, 7z or tar. Nobody vouches for it, so anything about it may be a trap.
struct Archive {
    enum Problem: LocalizedError, Equatable {
        case needsPassword
        case damaged
        case empty
        /// Files that would land outside of its folder.
        case leadsOutside
        /// To most disks, "A.txt" and "a.txt" are the same file, so one of them would be lost.
        case sameNames
        /// Such as a pipe. Whoever reads from one may wait forever.
        case oddThings
        case holdsMore
        /// Over 4 GB, but without the numbers for that. Older versions of macOS make such archives.
        case tooBigForItsForm
        /// Packed in a way that only other programs know.
        case unknownForm
        /// Nil if the archive doesn't say how much it holds.
        case noSpace(needed: Int64?)
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .needsPassword: "This archive needs a password."
            case .damaged: "This archive is damaged or incomplete."
            case .empty: "This archive is empty."
            case .leadsOutside: "This archive has files that would land outside its folder."
            case .sameNames: "This archive has files whose names differ only in capitals. This disk can't keep them apart."
            case .oddThings: "This archive has something in it that is neither a file nor a folder."
            case .holdsMore: "This archive holds more than it says."
            case .tooBigForItsForm: "This archive is over 4 GB, in an old form. Only the Finder may be able to open it."
            case .unknownForm: "This archive is packed in a way that macOS can't open."
            case .noSpace(let needed?):
                "There isn't enough free space on the disk. This archive needs \(needed.formatted(.byteCount(style: .file)))."
            case .noSpace(nil): "There isn't enough free space on the disk for what is in this archive."
            case .failed(let reason): reason
            }
        }
    }

    let file: URL
    /// How much may come out of an archive that doesn't say how much it holds. Nil for all that the disk has room for.
    var limit: Int64?
    /// What the hidden folder is called that it is unpacked in.
    var workshopName = ".\(UUID().uuidString)"

    /// What macOS can open by itself. For .zst and .rar, it would need other programs.
    private static let endings = [".zip", ".7z", ".tar", ".tar.gz", ".tgz", ".tar.bz2", ".tbz", ".tbz2", ".tar.xz", ".txz"]

    private static func ending(of name: String) -> String? {
        endings.first { name.lowercased().hasSuffix($0) && name.count > $0.count }
    }

    /// Whether a file with this name is an archive that can be unpacked.
    static func isArchive(_ name: String) -> Bool { ending(of: name) != nil }

    private var name: String { file.lastPathComponent }
    private var isZIP: Bool { Self.ending(of: name) == ".zip" }

    /// Unpacks the archive next to it, like the Finder does. The archive itself stays.
    ///
    /// - Returns: What is there now. That is either the only item in the archive, or a folder with all of them.
    func unpack() async throws -> String {
        let folder = file.deletingLastPathComponent()
        // That may take up a lot of the room.
        await Workshop.clear(leftBehindAs: workshopName, in: folder)
        let contents = isZIP ? try readContents() : Contents()
        let disk = try folder.resourceValues(forKeys: [
            .volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeSupportsCaseSensitiveNamesKey,
        ])
        let losesNames = disk.volumeSupportsCaseSensitiveNames != true
        if contents.hasSameNames, losesNames { throw Problem.sameNames }
        // The second counts what macOS can clear away, but some external disks report zero.
        let free = max(Int64(disk.volumeAvailableCapacity ?? 0), disk.volumeAvailableCapacityForImportantUsage ?? 0)
        if let size = contents.size, size > free { throw Problem.noSpace(needed: size) }
        // Something has to be left for everything else on this Mac.
        let limit = contents.size ?? limit ?? free - 1 << 30
        // There is hardly ever less in an archive than what it takes itself.
        if contents.size == nil, limit < Int64(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) {
            throw Problem.noSpace(needed: nil)
        }

        // Nothing appears in the folder before it is complete.
        let workshop = try Workshop(named: workshopName, in: folder)
        do {
            let names = try await extract(contents, upTo: limit, in: workshop)
            // Other archives than ZIP files only tell their names on the way.
            if losesNames, haveDoubles(names) { throw Problem.sameNames }
            let name = try takeOut(of: workshop, to: folder)
            await workshop.clear()
            return name
        } catch {
            await workshop.clear()
            throw error
        }
    }

    // MARK: Before

    /// What the archive says about itself.
    private struct Contents {
        /// Only ZIP files say that without being read to the end.
        var size: Int64?
        var hasSameNames = false
        /// How the names are written, for old archives that don't use UTF-8.
        var charset: String?
    }

    /// Reads the list at the end of the archive. Sees most problems before anything is unpacked.
    private func readContents() throws -> Contents {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let length = Int(try handle.seekToEnd())
        func read(_ count: Int, at offset: Int) throws -> Data {
            guard offset >= 0, 0..<1 << 28 ~= count, offset <= length - count else { throw Problem.damaged }
            try handle.seek(toOffset: UInt64(offset))
            return try handle.read(upToCount: count) ?? Data()
        }

        // The last part says where the list is. Only a comment of up to 64 KB can follow.
        let start = max(0, length - 1 << 16)
        let tail = try read(length - start, at: start)
        guard let end = tail.range(of: Data("PK\u{5}\u{6}".utf8), options: .backwards)?.lowerBound else { throw Problem.damaged }
        var size = try tail.number(at: end + 12, bytes: 4)
        var offset = try tail.number(at: end + 16, bytes: 4)
        if end >= 20, tail[(end - 20)...].starts(with: "PK\u{6}\u{7}".utf8) {
            // The same, with room for bigger numbers.
            let record = try read(56, at: tail.number(at: end - 12, bytes: 8))
            size = try record.number(at: 40, bytes: 8)
            offset = try record.number(at: 48, bytes: 8)
        } else if start + end > UInt32.max {
            throw Problem.tooBigForItsForm
        }

        let list = try read(size, at: offset)
        var contents = Contents()
        var total: Int64 = 0
        var names: [String: Data] = [:]
        var oldNames = Data()
        var next = 0
        while next < list.count {
            let entry = next
            guard list[entry...].starts(with: "PK\u{1}\u{2}".utf8) else { throw Problem.damaged }
            if try list.number(at: entry + 8, bytes: 2) & 1 == 1 { throw Problem.needsPassword }
            var size = try list.number(at: entry + 24, bytes: 4)
            var extra = try entry + 46 + list.number(at: entry + 28, bytes: 2)
            let comment = try extra + list.number(at: entry + 30, bytes: 2)
            next = try comment + list.number(at: entry + 32, bytes: 2)
            guard next <= list.count else { throw Problem.damaged }

            let bytes = list[(entry + 46)..<extra]
            let name = String(decoding: bytes, as: UTF8.self)
            if !name.utf8.elementsEqual(bytes) { oldNames += bytes + [10] }
            // The last one is no file, but what the Finder knows about the folder outside.
            if name.hasPrefix("/") || name.split(separator: "/").contains(where: { ["..", "._.."].contains($0) }) {
                throw Problem.leadsOutside
            }
            if !name.hasSuffix("/"), let other = names.updateValue(bytes, forKey: name.lowercased()), other != bytes {
                contents.hasSameNames = true
            }

            // Sizes over 4 GB are among the extras, at the start of number 1.
            let isBig = size == UInt32.max
            while isBig, extra < comment {
                if try list.number(at: extra, bytes: 2) == 1 {
                    size = try list.number(at: extra + 4, bytes: 8)
                    break
                }
                extra += try 4 + list.number(at: extra + 2, bytes: 2)
            }
            let (sum, isTooMuch) = total.addingReportingOverflow(Int64(size))
            guard size >= 0, !isTooMuch else { throw Problem.damaged }
            total = sum
        }
        contents.size = total
        if !oldNames.isEmpty { contents.charset = charset(of: oldNames) }
        return contents
    }

    /// Makes a guess that works for Chinese, Japanese and Korean. The rest is taken for what ZIP archives began with.
    private func charset(of names: Data) -> String {
        let guess = NSString.stringEncoding(for: names, encodingOptions: nil, convertedString: nil, usedLossyConversion: nil)
        let name = CFStringConvertEncodingToIANACharSetName(CFStringConvertNSStringEncodingToEncoding(guess)) as String?
        return ["cp932", "gb18030", "cp949", "cp950"].first { $0 == name } ?? "cp437"
    }

    // MARK: Unpacking

    /// - Returns: The names of the files, unless the archive has said them before.
    private func extract(_ contents: Contents, upTo limit: Int64, in workshop: Workshop) async throws -> [String] {
        let tooMuch = contents.size == nil ? Problem.noSpace(needed: nil) : .holdsMore
        let (status, messages) = try await withThrowingTaskGroup(of: (status: Int32, messages: String).self) { group in
            group.addTask {
                // Without a password, it would ask for one again and again.
                try await workshop.run(
                    ["/usr/bin/bsdtar", isZIP ? "-x" : "-xv", "--passphrase", "none", "-f", file.path(percentEncoded: false)]
                        + (contents.charset.map { ["--options", "hdrcharset=\($0)"] } ?? [])
                )
            }
            group.addTask {
                // A small archive can hold enough to fill the disk.
                while true {
                    let start = ContinuousClock.now
                    if workshop.size > limit { throw tooMuch }
                    // Thousands of files take their time, and that should go into unpacking them.
                    try await Task.sleep(for: max(.milliseconds(500), (ContinuousClock.now - start) * 10))
                }
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
        if status != 0 {
            let errors = errors(in: messages)
            func says(_ words: String...) -> Bool { words.contains { errors.contains($0) } }
            if says("No space left") { throw Problem.noSpace(needed: contents.size) }
            if says("Too much data") { throw Problem.holdsMore }
            if says("'..'", "through symlink") { throw Problem.leadsOutside }
            if says(
                "CRC", "wrong size", "decompression failed", "Truncated", "truncated", "Damaged", "Inconsistent", "Invalid",
                "Lzma library error", "Unrecognized archive format", "Hard-link target", "(null)"
            ) { throw Problem.damaged }
            if says("passphrase", "ncrypt") { throw Problem.needsPassword }
            if says("Unknown codec", "not supported") { throw Problem.unknownForm }
            let reason = errors.split(separator: "\n").first { !$0.contains("Error exit delayed") } ?? "bsdtar can't open it."
            throw Problem.failed(String(reason.trimmingPrefix("bsdtar: ").trimmingPrefix("Error opening archive: ").prefix(200)))
        }
        if workshop.size > limit { throw tooMuch }
        try await workshop.unlock()
        if workshop.hasOddThings { throw Problem.oddThings }
        // Without this mark, macOS would skip its safety check on the apps in there.
        if let mark = file.quarantine {
            let result = try await workshop.run(["/usr/bin/xattr", "-rsw", URL.quarantine, mark, "."])
            if result.status != 0 { throw Problem.failed("macOS can't mark these files as downloaded.") }
        }
        return isZIP ? [] : names(in: messages)
    }

    /// Leaves out the names of files, because "encrypt.txt" in there wouldn't mean a password. If something is wrong with
    /// a file, that comes after its name, as in "x tool/encrypt.txt: Truncated tar archive".
    private func errors(in messages: String) -> String {
        messages.split(separator: "\n").compactMap { line in
            guard line.hasPrefix("x ") else { return line }
            return line.firstRange(of: ": ").map { line[$0.upperBound...] }
        }.joined(separator: "\n")
    }

    /// Reads lines such as "x tool/f\\303\\274r.txt", where everything outside of ASCII is written as numbers.
    private func names(in messages: String) -> [String] {
        messages.split(separator: "\n").filter { $0.hasPrefix("x ") }.map { line in
            var bytes: [UInt8] = []
            var rest = line.utf8.dropFirst(2)
            while let byte = rest.popFirst() {
                if byte == UInt8(ascii: "\\"), let number = UInt8(String(decoding: rest.prefix(3), as: UTF8.self), radix: 8) {
                    bytes.append(number)
                    rest = rest.dropFirst(3)
                } else {
                    bytes.append(byte)
                }
            }
            return String(decoding: bytes, as: UTF8.self)
        }
    }

    /// Whether files have names that differ only in capitals. The same name twice is a newer version of that file.
    private func haveDoubles(_ names: [String]) -> Bool {
        var seen: [String: String] = [:]
        return names.contains { name in
            // Two folders become one, and nothing gets lost.
            if name.hasSuffix("/") { return false }
            let other = seen.updateValue(name, forKey: name.lowercased())
            return other != nil && other != name
        }
    }

    /// Puts the only item next to the archive, or all of them in a folder.
    private func takeOut(of workshop: Workshop, to folder: URL) throws -> String {
        let items = try FileManager.default.contentsOfDirectory(atPath: workshop.folder.path(percentEncoded: false))
            // What the Finder keeps for itself.
            .filter { ![".DS_Store", "__MACOSX"].contains($0) }
        guard let first = items.first else { throw Problem.empty }
        let isAlone = items.count == 1
        let title = String(name.dropLast(Self.ending(of: name)?.count ?? 0))
        let name = unusedFileName(safeFileName(isAlone ? first : title), in: folder)
        try FileManager.default.moveItem(
            at: isAlone ? workshop.folder.appending(path: first) : workshop.folder, to: folder.appending(path: name)
        )
        return name
    }
}

/// A new folder to unpack something in.
///
/// Archives can have links to any other folder, such as someone's documents. So all that writes or deletes files has to
/// run through here: macOS then lets it do that in this folder and nowhere else. Don't replace that with code that goes
/// through the files by itself. One that followed a link has emptied other folders before.
struct Workshop {
    let folder: URL
    /// Without any links in it, because that is what macOS compares.
    private let place: String

    init(named name: String, in parent: URL) throws {
        let folder = parent.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try self.init(thatExistsAs: name, in: parent)
    }

    private init(thatExistsAs name: String, in parent: URL) throws {
        folder = parent.appending(path: name, directoryHint: .isDirectory)
        // Without a "/" at the end, a link counts as a link, and not as the folder that it leads to.
        let values = try parent.appending(path: name, directoryHint: .notDirectory)
            .resourceValues(forKeys: [.canonicalPathKey, .isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink != true, let place = values.canonicalPath, place.hasSuffix("/" + name)
        else { throw CocoaError(.fileNoSuchFile) }
        self.place = place
    }

    /// Deletes one that is still there from an earlier time, for example because the app has crashed.
    @concurrent static func clear(leftBehindAs name: String, in parent: URL) async {
        guard let workshop = try? Workshop(thatExistsAs: name, in: parent) else { return }
        await workshop.stopOldPrograms()
        await workshop.clear()
    }

    /// Without the app, a program that was unpacking goes on, and brings back what gets deleted. By now it has no parent
    /// any more, but this is still the folder that it works in.
    private func stopOldPrograms() async {
        let old = Self.programsWithoutParent(in: place)
        for id in old { kill(id, SIGKILL) }
        for _ in 0..<50 where old.contains(where: { kill($0, 0) == 0 }) { try? await Task.sleep(for: .milliseconds(100)) }
    }

    private static func programsWithoutParent(in place: String) -> [pid_t] {
        var ids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 100)
        let count = proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.size))
        return ids.prefix(Int(max(0, count))).filter { id in
            var program = proc_bsdinfo(), folders = proc_vnodepathinfo()
            let programSize = Int32(MemoryLayout.size(ofValue: program)), foldersSize = Int32(MemoryLayout.size(ofValue: folders))
            guard proc_pidinfo(id, PROC_PIDTBSDINFO, 0, &program, programSize) == programSize, program.pbi_ppid == 1,
                  proc_pidinfo(id, PROC_PIDVNODEPATHINFO, 0, &folders, foldersSize) == foldersSize
            else { return false }
            return withUnsafeBytes(of: folders.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } == place
        }
    }

    /// Runs a program that can't write or delete anything outside of the folder.
    func run(_ command: [String]) async throws -> (status: Int32, messages: String) {
        let rules = #"(version 1)(allow default)(deny file-write*)(allow file-write* (subpath (param "PLACE")))"#
        let result = try await Downloads.run([["/usr/bin/sandbox-exec", "-D", "PLACE=\(place)", "-p", rules] + command], in: folder)
        return (result.statuses[0], result.messages)
    }

    /// Takes away what can lock people out of their own files. Archives can bring along access lists, and folders that
    /// can't be opened.
    func unlock() async throws {
        // This goes where links lead. There, macOS stops it.
        _ = try await run(["/bin/chmod", "-RN", "."])
        _ = try await run(["/bin/chmod", "-R", "u+rwX", "."])
        // The links themselves can have such a list, too, and then nobody can delete them.
        for item in items([.isSymbolicLinkKey]) where item.values.isSymbolicLink == true { item.url.removeAccessListOfLink() }
    }

    /// Deletes the folder with all that is left in it. Not even a cancellation stops this.
    func clear() async {
        await Task {
            // That is enough for most of them, and goes on even if the app quits in the meantime.
            _ = try? await run(["/bin/rm", "-rf", place])
            if !folder.exists { return }
            try? await unlock()
            _ = try? await run(["/bin/rm", "-rf", place])
        }.value
    }

    /// How much is in it.
    var size: Int64 { items([.fileSizeKey]).reduce(0) { $0 + Int64($1.values.fileSize ?? 0) } }

    /// Whether there is anything but files, folders and links.
    var hasOddThings: Bool {
        let usual: [URLFileResourceType] = [.regular, .directory, .symbolicLink]
        return items([.fileResourceTypeKey]).contains { !usual.contains($0.values.fileResourceType ?? .unknown) }
    }

    /// Everything in it. This doesn't follow links.
    private func items(_ keys: Set<URLResourceKey>) -> some Sequence<(url: URL, values: URLResourceValues)> {
        let items = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys))
        return AnyIterator {
            while let item = items?.nextObject() as? URL {
                if let values = try? item.resourceValues(forKeys: keys) { return (item, values) }
            }
            return nil
        }
    }
}

extension URL {
    fileprivate static let quarantine = "com.apple.quarantine"

    /// How macOS has marked something that was downloaded. Nil if it isn't marked.
    fileprivate var quarantine: String? {
        var mark = [UInt8](repeating: 0, count: 1024)
        let size = getxattr(path(percentEncoded: false), Self.quarantine, &mark, mark.count, 0, 0)
        return size > 0 ? String(decoding: mark.prefix(size), as: UTF8.self) : nil
    }

    /// For a link, and never for what it leads to. chmod can't do this.
    fileprivate func removeAccessListOfLink() {
        var what = attrlist()
        what.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        what.commonattr = attrgroup_t(ATTR_CMN_EXTENDED_SECURITY)
        var security = kauth_filesec()
        security.fsec_magic = UInt32(KAUTH_FILESEC_MAGIC)
        // That stands for no list at all (KAUTH_FILESEC_NOACL).
        security.fsec_acl.acl_entrycount = .max
        let size = MemoryLayout.offset(of: \kauth_filesec.fsec_acl)! + 8
        // First where the value begins, and how long it is.
        let start = attrreference_t(attr_dataoffset: Int32(MemoryLayout<attrreference_t>.size), attr_length: UInt32(size))
        var value = withUnsafeBytes(of: start) { Data($0) } + withUnsafeBytes(of: security) { Data($0.prefix(size)) }
        _ = value.withUnsafeMutableBytes {
            setattrlist(path(percentEncoded: false), &what, $0.baseAddress!, $0.count, UInt32(FSOPT_NOFOLLOW))
        }
    }
}

extension Data {
    /// A number the way ZIP archives store it, with the lowest byte first.
    fileprivate func number(at offset: Int, bytes: Int) throws -> Int {
        guard offset >= 0, offset + bytes <= count else { throw Archive.Problem.damaged }
        return self[offset..<offset + bytes].reversed().reduce(0) { $0 << 8 | Int($1) }
    }
}
