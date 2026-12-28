import Foundation

/// Hours in which downloads hold back, such as the working day.
public struct QuietHours: Sendable, Equatable {
    public enum Effect: Sendable, Equatable {
        case pause
        case slowDown(bytesPerSecond: Int64)
    }

    /// In minutes after midnight.
    public var start: Int
    /// If this comes before the start, they go on past midnight.
    public var end: Int
    /// Leaves out those that begin on a Saturday or Sunday.
    public var onlyOnWeekdays: Bool
    public var effect: Effect

    public init(from start: Int, to end: Int, onlyOnWeekdays: Bool = false, effect: Effect) {
        self.start = start
        self.end = end
        self.onlyOnWeekdays = onlyOnWeekdays
        self.effect = effect
    }

    public func contains(_ date: Date, in calendar: Calendar = .current) -> Bool {
        let time = calendar.dateComponents([.hour, .minute], from: date)
        let minute = time.hour! * 60 + time.minute!
        /// Whether they begin on the day that many days before this one.
        func begins(daysBefore days: Int) -> Bool {
            !onlyOnWeekdays || !calendar.isDateInWeekend(calendar.date(byAdding: .day, value: -days, to: date)!)
        }
        if start <= end { return (start..<end).contains(minute) && begins(daysBefore: 0) }
        return (minute >= start && begins(daysBefore: 0)) || (minute < end && begins(daysBefore: 1))
    }

    /// When they begin or end the next time.
    public func nextChange(after date: Date, in calendar: Calendar = .current) -> Date? {
        let isInside = contains(date, in: calendar)
        let today = calendar.startOfDay(for: date)
        return (0...7).lazy.flatMap { day in
            [start, end].sorted().compactMap { minute -> Date? in
                calendar.date(byAdding: .day, value: day, to: today).flatMap {
                    calendar.date(bySettingHour: minute / 60 % 24, minute: minute % 60, second: 0, of: $0)
                }
            }
        }
        .first { $0 > date && contains($0, in: calendar) != isInside }
    }
}
