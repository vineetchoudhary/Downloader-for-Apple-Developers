import Foundation

/// Lets downloads start one after another, so that neither this Mac nor a site has too many at once.
@MainActor
final class Turns {
    private struct Waiting {
        let id: UUID
        let number: Int
        let start: CheckedContinuation<Void, Never>
    }

    private(set) var running: Set<UUID> = []
    /// In the order in which they came, which is also that of their numbers.
    private var waiting: [Waiting] = []
    private var lastNumber = 0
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
        lastNumber += 1
        let number = lastNumber
        await withTaskCancellationHandler {
            await withCheckedContinuation { start in
                if Task.isCancelled {
                    start.resume()
                } else {
                    waiting.append(Waiting(id: id, number: number, start: start))
                }
            }
        } onCancel: {
            Task { @MainActor in self.leave(number) }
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
                running.insert(next.id)
                next.start.resume()
            } else {
                place += 1
            }
        }
    }

    private func leave(_ number: Int) {
        var places = waiting.startIndex..<waiting.endIndex
        while let middle = places.isEmpty ? nil : (places.lowerBound + places.upperBound) / 2 {
            if waiting[middle].number == number { return waiting.remove(at: middle).start.resume() }
            places = waiting[middle].number < number ? middle + 1..<places.upperBound : places.lowerBound..<middle
        }
    }
}
