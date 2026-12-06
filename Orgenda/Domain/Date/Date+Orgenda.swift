import Foundation

extension Calendar {
    /// Shared Gregorian calendar pinned to the system's autoupdating time zone.
    static let orgGregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }()
}

extension Date {
    private static let orgDateOnlyFormat = Date.VerbatimFormatStyle(
        format: "\(year: .padded(4))-\(month: .twoDigits)-\(day: .twoDigits) \(weekday: .abbreviated)",
        locale: Locale(identifier: "en_US_POSIX"),
        timeZone: .autoupdatingCurrent,
        calendar: Calendar(identifier: .gregorian)
    )

    private static let orgDateTimeFormat = Date.VerbatimFormatStyle(
        format: "\(year: .padded(4))-\(month: .twoDigits)-\(day: .twoDigits) \(weekday: .abbreviated) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
        locale: Locale(identifier: "en_US_POSIX"),
        timeZone: .autoupdatingCurrent,
        calendar: Calendar(identifier: .gregorian)
    )

    var startOfDay: Date { Calendar.autoupdatingCurrent.startOfDay(for: self) }

    func adding(days: Int) -> Date {
        Calendar.autoupdatingCurrent.date(byAdding: .day, value: days, to: self) ?? self
    }

    var orgendaDayKey: String {
        orgendaDayKey(in: .autoupdatingCurrent)
    }

    func orgendaDayKey(in calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: self)
        return Self.formatDayKey(
            year: components.year ?? 0,
            month: components.month ?? 0,
            day: components.day ?? 0
        )
    }

    private static func formatDayKey(year: Int, month: Int, day: Int) -> String {
        let y = max(0, year)
        let m = max(0, month)
        let d = max(0, day)
        var buffer = [UInt8](repeating: 48, count: 10) // "0000-00-00"
        buffer[0] = UInt8(48 + (y / 1000) % 10)
        buffer[1] = UInt8(48 + (y / 100) % 10)
        buffer[2] = UInt8(48 + (y / 10) % 10)
        buffer[3] = UInt8(48 + y % 10)
        buffer[4] = 45 // '-'
        buffer[5] = UInt8(48 + (m / 10) % 10)
        buffer[6] = UInt8(48 + m % 10)
        buffer[7] = 45 // '-'
        buffer[8] = UInt8(48 + (d / 10) % 10)
        buffer[9] = UInt8(48 + d % 10)
        return String(decoding: buffer, as: UTF8.self)
    }

    /// Combines the calendar day of `self` with the hour and minute of `timeSource`.
    func applyingTime(from timeSource: Date, calendar: Calendar = .autoupdatingCurrent) -> Date {
        let time = calendar.dateComponents([.hour, .minute], from: timeSource)
        return calendar.date(
            bySettingHour: time.hour ?? 9,
            minute: time.minute ?? 0,
            second: 0,
            of: self
        ) ?? self
    }

    /// New timestamps share one Gregorian, English representation. Edits to
    /// existing timestamps use their drafts to retain the original spelling.
    func orgTimestamp(active: Bool = true, includesTime: Bool, recurrence: String? = nil) -> String {
        let body = orgDateText(includesTime: includesTime) + (recurrence.map { " " + $0 } ?? "")
        return active ? "<\(body)>" : "[\(body)]"
    }

    func orgDateText(includesTime: Bool) -> String {
        formatted(includesTime ? Self.orgDateTimeFormat : Self.orgDateOnlyFormat)
    }

    /// Org timestamps use the Gregorian calendar and must not roll invalid
    /// dates or times into a different day when Foundation constructs them.
    static func orgTimestamp(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0) -> Date? {
        let calendar = Calendar.orgGregorian
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        guard let date = calendar.date(from: components),
              calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date) == components
        else { return nil }
        return date
    }
}
