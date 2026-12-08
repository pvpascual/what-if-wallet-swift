import Foundation

/// Date helpers. Price dates are always normalized to start of day in UTC (TRD Section 4.2).
enum DateUtils {
    static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()

    static func startOfDayUTC(_ date: Date) -> Date {
        utcCalendar.startOfDay(for: date)
    }

    /// Converts a date the user picked in their local calendar to the same calendar day at UTC midnight.
    /// Without this, picking "Jan 1" late in the evening west of UTC would ask for Jan 2's price.
    static func utcDay(fromLocal date: Date, calendar: Calendar = .current) -> Date {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return utcCalendar.date(from: parts) ?? startOfDayUTC(date)
    }

    static func addingDays(_ days: Int, to date: Date) -> Date {
        utcCalendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func isWeekend(_ date: Date) -> Bool {
        utcCalendar.isDateInWeekend(date)
    }

    /// `yyyy-MM-dd` in UTC, as used by Twelve Data / Alpha Vantage and v1.2 backups.
    static func dayString(_ date: Date) -> String {
        date.formatted(dayStyle)
    }

    static func date(fromDayString string: String) -> Date? {
        try? dayStyle.parse(string)
    }

    /// Parses Twelve Data's `yyyy-MM-dd` or `yyyy-MM-dd HH:mm:ss` timestamps (UTC).
    static func date(fromProviderTimestamp string: String) -> Date? {
        date(fromDayString: String(string.prefix(10)))
    }

    private static let dayStyle = Date.ISO8601FormatStyle(timeZone: TimeZone(identifier: "UTC") ?? .gmt)
        .year().month().day()

    /// Format for exported file names: `YYYY-MM-DD_HHmm` in the user's time zone.
    static func fileStamp(_ date: Date = .now) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "%04d-%02d-%02d_%02d%02d",
                      parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
                      parts.hour ?? 0, parts.minute ?? 0)
    }

    /// "Fri, Jan 2, 2015" — the "price as of" label (TRD Section 5.1.2). Price dates are UTC days.
    static func priceDayLabel(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.timeZone = utcCalendar.timeZone
        return date.formatted(style.weekday(.abbreviated))
    }
}
