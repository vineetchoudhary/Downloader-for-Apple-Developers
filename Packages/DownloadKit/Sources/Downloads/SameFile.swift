import Foundation
import Sites

/// Compares what is here of a file with what a link leads to. Two files can have the same name and size, and the rest
/// of one behind the beginning of the other would be of no use.
struct SameFile {
    /// The part that is here.
    let unfinished: URL
    /// Where aria2 keeps track of which pieces it has.
    let progress: URL

    enum Result { case same, different, nothingToCompare, cannotContinue }

    /// Looks at a few places of the part that is here.
    func compare(with file: RemoteFile) async -> Result {
        guard let handle = try? FileHandle(forReadingFrom: unfinished), let data = try? Data(contentsOf: progress)
        else { return .nothingToCompare }
        defer { try? handle.close() }
        guard let progress = Progress(data), progress.fileSize == file.size else { return .cannotContinue }
        guard !progress.parts.isEmpty else { return .nothingToCompare }
        // From the first to the last one.
        let last = progress.parts.count - 1, count = min(last, 5)
        let places = (0...count).map { progress.parts[count == 0 ? 0 : last * $0 / count] }
        let here = places.map { place in
            try? handle.seek(toOffset: UInt64(place.lowerBound))
            return (try? handle.read(upToCount: place.count)) ?? Data()
        }
        guard let there = await file.parts(places) else { return .cannotContinue }
        return there == here ? .same : .different
    }

    /// What aria2 writes next to an unfinished file: https://aria2.github.io/manual/en/html/technical-notes.html
    struct Progress: Equatable {
        let fileSize: Int64
        /// A place in each piece of the file that is at least partly here.
        let parts: [Range<Int64>]

        /// aria2 divides a file into pieces, and those that it is working on into blocks.
        private static let blockSize: Int64 = 16 << 10

        init?(_ data: Data) {
            let data = Data(data)
            var place = 0
            /// Reads on, and returns nil at the end.
            func bytes(_ count: Int64?) -> Data? {
                guard let count, count >= 0, count <= data.count - place else { return nil }
                defer { place += Int(count) }
                return data[place..<place + Int(count)]
            }
            func number(_ size: Int64) -> Int64? { bytes(size)?.reduce(0) { $0 << 8 | Int64($1) } }
            /// The places of the bits that are set. The first one is the highest bit of the first byte.
            func bits(in data: Data) -> [Int64] {
                (0..<Int64(data.count) * 8).filter { data[data.startIndex + Int($0 / 8)] & (0x80 >> ($0 % 8)) != 0 }
            }
            // First the version, then the kind of download, and what only torrents have.
            guard number(2) == 1, bytes(4) != nil, bytes(number(4)) != nil,
                  let pieceSize = number(4), pieceSize > 0, let fileSize = number(8), fileSize > 0,
                  // How much was uploaded.
                  bytes(8) != nil, let complete = bytes(number(4)), let count = number(4)
            else { return nil }
            // In a damaged file, these can be anything. With only those pieces that the file has, no number gets too big.
            let pieces = (fileSize - 1) / pieceSize + 1
            var starts = bits(in: complete).filter { $0 < pieces }.map { $0 * pieceSize }
            for _ in 0..<count {
                guard let piece = number(4), piece < pieces, bytes(4) != nil, let blocks = bytes(number(4)) else { return nil }
                let start = piece * pieceSize
                if let block = bits(in: blocks).first, block * Self.blockSize < fileSize - start {
                    starts.append(start + block * Self.blockSize)
                }
            }
            self.fileSize = fileSize
            parts = starts.sorted().map { $0..<$0 + min(Self.blockSize, fileSize - $0) }
        }
    }
}
