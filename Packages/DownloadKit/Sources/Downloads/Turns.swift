import Foundation

/// Lets downloads start one after another, so that neither this Mac nor a site has too many at once.
@MainActor
final class Turns {
    private struct Waiting {
        let id: UUID
        /// Stays the same, so that one that is cancelled can be found.
        let ticket: Int
        /// Grows from the first to the last in line.
        var place: Int
        let start: CheckedContinuation<Void, Never>
    }

    private(set) var running: Set<UUID> = []
    /// In the order in which they start.
    private var waiting: [Waiting] = []
    /// The place that each ticket stands for now.
    private var places: [Int: Int] = [:]
    private var lastTicket = 0
    private let isFull: () -> Bool
    /// Whether one may start next to those that are running, if there is room.
    private let mayStart: (UUID) -> Bool

    init(isFull: @escaping () -> Bool, mayStart: @escaping (UUID) -> Bool) {
        self.isFull = isFull
        self.mayStart = mayStart
    }

    func isFree(for id: UUID) -> Bool { !isFull() && mayStart(id) }

    /// Returns when it is this one's turn, or when its task is cancelled.
    func wait(_ id: UUID) async {
        if isFree(for: id) {
            running.insert(id)
            return
        }
        lastTicket += 1
        let ticket = lastTicket
        await withTaskCancellationHandler {
            await withCheckedContinuation { start in
                if Task.isCancelled {
                    start.resume()
                } else {
                    let place = (waiting.last?.place ?? 0) + 1
                    places[ticket] = place
                    waiting.append(Waiting(id: id, ticket: ticket, place: place, start: start))
                }
            }
        } onCancel: {
            Task { @MainActor in self.leave(ticket) }
        }
    }

    func finish(_ id: UUID) {
        // One that was cancelled while it waited never ran.
        if running.remove(id) != nil { startNext() }
    }

    /// Starts whatever may start by now.
    func startNext() {
        var place = 0
        while place < waiting.count, !isFull() {
            if mayStart(waiting[place].id) {
                let next = waiting.remove(at: place)
                places[next.ticket] = nil
                running.insert(next.id)
                next.start.resume()
            } else {
                place += 1
            }
        }
    }

    /// The first in line that fits.
    func first(where fits: (UUID) -> Bool) -> UUID? { waiting.first { fits($0.id) }?.id }

    /// Lets some of those that wait go before all others. Their own order stays.
    func moveToFront(_ ids: Set<UUID>) {
        var chosen = waiting.filter { ids.contains($0.id) }
        let start = (waiting.first?.place ?? 0) - chosen.count
        for index in chosen.indices {
            chosen[index].place = start + index
            places[chosen[index].ticket] = start + index
        }
        waiting = chosen + waiting.filter { !ids.contains($0.id) }
        startNext()
    }

    private func leave(_ ticket: Int) {
        guard let place = places.removeValue(forKey: ticket) else { return }
        var range = waiting.startIndex..<waiting.endIndex
        while let middle = range.isEmpty ? nil : (range.lowerBound + range.upperBound) / 2 {
            if waiting[middle].place == place { return waiting.remove(at: middle).start.resume() }
            range = waiting[middle].place < place ? middle + 1..<range.upperBound : range.lowerBound..<middle
        }
    }
}
