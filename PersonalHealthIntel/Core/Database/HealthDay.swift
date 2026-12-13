import Foundation

/// Calendar days use the same sortable key in storage, pickers, charts and reports.
enum HealthDay {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = "yyyy-MM-dd"
        f.isLenient = false
        return f
    }()

    static func key(_ date: Date = Date()) -> String { formatter.string(from: date) }
    static func date(_ key: String) -> Date? { formatter.date(from: key) }

    static func window(_ days: Int, ending end: Date = Date()) -> ClosedRange<String> {
        let first = Calendar.current.date(byAdding: .day, value: 1 - max(days, 1), to: end) ?? end
        return key(first)...key(end)
    }

    static func recent(_ metrics: [WearableMetric], days: Int) -> [WearableMetric] {
        let period = window(days)
        return metrics.filter { period.contains($0.date) }
    }
}
