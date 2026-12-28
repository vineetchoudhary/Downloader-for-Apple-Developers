import Foundation

/// For example "3.1 GB" or "548 MB".
func sizeText(_ bytes: Int64) -> String {
    let unit = Unit(for: bytes)
    return unit.text(bytes, decimals: unit.decimals(for: bytes))
}

/// For example "1.9 of 3.1 GB". Both numbers have the same unit and as many decimals, so the text stays still.
func progressText(_ done: Int64, of total: Int64) -> String {
    let unit = Unit(for: total)
    let decimals = unit.decimals(for: total)
    return "\(unit.number(done, decimals: decimals)) of \(unit.text(total, decimals: decimals))"
}

/// For example "1 file" or "13 files".
func filesText(_ count: Int) -> String {
    count == 1 ? "1 file" : "\(count.formatted()) files"
}

/// For example "84 MB/s".
func speedText(_ bytesPerSecond: Int64) -> String {
    let unit = Unit(for: bytesPerSecond)
    return unit.text(bytesPerSecond, decimals: min(unit.decimals(for: bytesPerSecond * 10), 1)) + "/s"
}

/// For example "14 sec", or "1 hr, 12 min".
func timeText(seconds: Int64) -> String {
    Duration.seconds(seconds).formatted(
        .units(allowed: [.days, .hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: seconds < 3600 ? 1 : 2)
    )
}

/// When downloads that wait for the end of the quiet hours will start.
func startText(_ date: Date?) -> String {
    guard let date else { return "Starts soon" }
    let time = date.formatted(date: .omitted, time: .shortened)
    return Calendar.current.isDateInToday(date) ? "Starts at \(time)" : "Starts on \(date.formatted(.dateTime.weekday(.wide))) at \(time)"
}

private struct Unit {
    private let size: Double
    private let unit: UnitInformationStorage

    init(for bytes: Int64) {
        let all: [(Double, UnitInformationStorage)] = [(1e12, .terabytes), (1e9, .gigabytes), (1e6, .megabytes), (1e3, .kilobytes)]
        // From 999.5 on, the number would be rounded up to 1000.
        (size, unit) = all.first { Double(bytes) >= $0.0 * 0.9995 } ?? (1, .bytes)
    }

    func decimals(for bytes: Int64) -> Int {
        size > 1 && Double(bytes) / size < 99.95 ? 1 : 0
    }

    func number(_ bytes: Int64, decimals: Int) -> String {
        (Double(bytes) / size).formatted(.number.precision(.fractionLength(decimals)))
    }

    func text(_ bytes: Int64, decimals: Int) -> String {
        if size == 1 { return bytes.formatted(.byteCount(style: .file)) }
        return Measurement(value: Double(bytes) / size, unit: unit).formatted(
            .measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(decimals)))
        )
    }
}
