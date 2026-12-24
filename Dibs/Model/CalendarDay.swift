import Foundation

/// A date without a time or time zone, which is how GitHub stores iteration and date fields.
nonisolated struct CalendarDay: Codable, Comparable, Hashable, Sendable {
    var year: Int
    var month: Int
    var day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on in `timeZone`. Always Gregorian, like GitHub's dates.
    init(_ date: Date, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0)
    }

    /// Reads "2026-12-14", and ignores a time after it.
    init?(_ text: String) {
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    var text: String { String(format: "%04d-%02d-%02d", year, month, day) }

    func adding(days: Int) -> CalendarDay {
        CalendarDay(utcDate.addingTimeInterval(Double(days) * 86_400), timeZone: .gmt)
    }

    func days(since other: CalendarDay) -> Int {
        Int((utcDate.timeIntervalSince(other.utcDate) / 86_400).rounded())
    }

    /// Midnight UTC on this day. Format it with the UTC time zone.
    var utcDate: Date {
        Self.utc.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    /// Noon on this day where the user is, for date pickers.
    var localDate: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? utcDate
    }

    /// "Dec 14", with the year when it isn't this year.
    func formatted(now: Date = .now) -> String {
        var style = Date.FormatStyle(timeZone: .gmt).month(.abbreviated).day()
        if CalendarDay(now).year != year { style = style.year() }
        return utcDate.formatted(style)
    }

    /// "Dec 28 – Jan 10", with the year only when it's far enough away to be unclear.
    static func formatted(from start: CalendarDay, to end: CalendarDay, now: Date = .now) -> String {
        guard start < end else { return start.formatted(now: now) }
        let short = Date.FormatStyle(timeZone: .gmt).month(.abbreviated).day()
        if abs(start.days(since: CalendarDay(now))) > 270 {
            return Date.IntervalFormatStyle(timeZone: .gmt).month(.abbreviated).day().year().format(start.utcDate..<end.utcDate)
        }
        // Across New Year the system would add both years, which rarely fit.
        if start.year != end.year { return "\(start.utcDate.formatted(short)) – \(end.utcDate.formatted(short))" }
        return Date.IntervalFormatStyle(timeZone: .gmt).month(.abbreviated).day().format(start.utcDate..<end.utcDate)
    }

    static func < (a: CalendarDay, b: CalendarDay) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }

    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
}
