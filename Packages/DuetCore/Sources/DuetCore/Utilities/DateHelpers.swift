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
}
