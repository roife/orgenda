import Foundation

/// Context-aware date labels for browsing surfaces. The current year is
/// implied unless showing it is necessary to disambiguate another year.
enum OrgendaDatePresentation {
    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var relativeNames: [String: (yesterday: String, today: String, tomorrow: String)] = [:]

        func relativeName(offset: Int, locale: Locale) -> String {
            let key = locale.identifier
            lock.lock()
            if let entry = relativeNames[key] {
                lock.unlock()
                switch offset {
                case -1: return entry.yesterday
                case 0: return entry.today
                default: return entry.tomorrow
                }
            }
            lock.unlock()

            let formatter = RelativeDateTimeFormatter()
            formatter.locale = locale
            formatter.dateTimeStyle = .named
            let entry = (
                yesterday: formatter.localizedString(from: DateComponents(day: -1)).capitalized(with: locale),
                today: formatter.localizedString(from: DateComponents(day: 0)).capitalized(with: locale),
                tomorrow: formatter.localizedString(from: DateComponents(day: 1)).capitalized(with: locale)
            )
            lock.lock()
            relativeNames[key] = entry
            lock.unlock()

            switch offset {
            case -1: return entry.yesterday
            case 0: return entry.today
            default: return entry.tomorrow
            }
        }
    }

    private static let cache = Cache()

    static func relativeDayName(
        for date: Date,
        relativeTo reference: Date = .now,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String? {
        let offset = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: reference),
            to: calendar.startOfDay(for: date)
        ).day
        guard let offset, (-1...1).contains(offset) else { return nil }
        return cache.relativeName(offset: offset, locale: locale)
    }

    static func date(
        _ date: Date,
        relativeTo reference: Date = .now,
        month: Date.FormatStyle.Symbol.Month = .abbreviated,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        var style = Date.FormatStyle.dateTime
            .locale(locale)
            .month(month)
            .day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        if !calendar.isDate(date, equalTo: reference, toGranularity: .year) {
            style = style.year()
        }
        return date.formatted(style)
    }

    static func weekdayDate(
        _ date: Date,
        relativeTo reference: Date = .now,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        var style = Date.FormatStyle.dateTime
            .locale(locale)
            .weekday(.abbreviated)
            .month(.abbreviated)
            .day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        if !calendar.isDate(date, equalTo: reference, toGranularity: .year) {
            style = style.year()
        }
        return date.formatted(style)
    }

    static func relativeDate(
        _ date: Date,
        relativeTo reference: Date = .now,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        relativeDayName(for: date, relativeTo: reference, locale: locale, calendar: calendar)
            ?? weekdayDate(date, relativeTo: reference, locale: locale, calendar: calendar)
    }

    static func dateTime(
        _ date: Date,
        relativeTo reference: Date = .now,
        usesRelativeDay: Bool = true,
        locale: Locale = .autoupdatingCurrent,
        calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        let day = usesRelativeDay
            ? relativeDate(date, relativeTo: reference, locale: locale, calendar: calendar)
            : self.date(date, relativeTo: reference, locale: locale, calendar: calendar)
        var timeStyle = Date.FormatStyle.dateTime.locale(locale).hour().minute()
        timeStyle.calendar = calendar
        timeStyle.timeZone = calendar.timeZone
        let time = date.formatted(timeStyle)
        return "\(day) · \(time)"
    }

}
