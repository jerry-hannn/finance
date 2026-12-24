import Foundation

public enum DateHelpers {
    public static func dayOfMonth(for date: Date, calendar: Calendar = .current) -> Int {
        calendar.component(.day, from: date)
    }

    /// Ideal linear progress ratio (0.0...1.0) through `month` relative to `referenceDate`.
    /// Past months return 1.0, future months return 0.0.
    public static func idealPaceRatio(
        for month: MonthKey,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> Double {
        let currentMonth = MonthKey(date: referenceDate, calendar: calendar)
        if month < currentMonth { return 1.0 }
        if month > currentMonth { return 0.0 }
        let totalDays = max(1, month.daysInMonth(calendar: calendar))
        let day = min(max(dayOfMonth(for: referenceDate, calendar: calendar), 1), totalDays)
        return Double(day) / Double(totalDays)
    }

    public static func isSameMonth(_ date: Date, month: MonthKey, calendar: Calendar = .current) -> Bool {
        MonthKey(date: date, calendar: calendar) == month
    }

    public static func daysBetween(_ from: Date, _ to: Date, calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: from)
        let end = calendar.startOfDay(for: to)
        return calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }

    public static func date(year: Int, month: Int, day: Int, calendar: Calendar = .current) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        return calendar.date(from: comps) ?? Date()
    }

    /// Formats a date as a timezone-independent calendar day key ("yyyy-MM-dd") in `calendar`.
    public static func isoDayString(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 2026
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    /// Parses a "yyyy-MM-dd" calendar day key into local noon on that date.
    public static func date(fromISODay isoDay: String, calendar: Calendar = .current) -> Date? {
        let parts = isoDay.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return nil
        }
        return date(year: year, month: month, day: day, calendar: calendar)
    }

    /// Returns local noon on the 1st of the month containing `referenceDate`.
    public static func startOfMonth(for referenceDate: Date = Date(), calendar: Calendar = .current) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: referenceDate)
        return date(year: comps.year ?? 2026, month: comps.month ?? 1, day: 1, calendar: calendar)
    }
}
