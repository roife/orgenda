import SwiftUI

/// Preformatted heading labels so animating `yearExpansion` at 120Hz performs
/// zero ICU date formatting per frame.
struct OrgendaDateHeading: View {
    let date: Date
    var displayedMonth: Date? = nil
    var yearExpansion: CGFloat = 0

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let calendar = Calendar.autoupdatingCurrent
        let month = displayedMonth ?? date
        let dateParts = calendar.dateComponents([.year, .day, .weekday], from: date)
        let monthParts = calendar.dateComponents([.year, .month], from: month)
        let dayNumber = dateParts.day ?? 1
        let monthYear = monthParts.year ?? 0
        let monthNumber = monthParts.month ?? 1
        let yearText = String(monthYear)
        let weekdayIndex = (dateParts.weekday ?? 1) - 1
        let weekdaySymbols = calendar.shortWeekdaySymbols
        let weekdayText = (weekdaySymbols.indices.contains(weekdayIndex)
            ? weekdaySymbols[weekdayIndex]
            : date.formatted(.dateTime.weekday(.abbreviated))).uppercased()
        let shortMonths = calendar.shortMonthSymbols
        let monthText = (shortMonths.indices.contains(monthNumber - 1)
            ? shortMonths[monthNumber - 1]
            : month.formatted(.dateTime.month(.abbreviated))) + " "

        let accessibleParts: (prefix: String, suffix: String) = dynamicTypeSize.isAccessibilitySize
            ? Self.accessibleDateParts(for: date, year: dateParts.year ?? monthYear)
            : ("", "")

        let formatted = FormattedHeading(
            dayNumber: dayNumber,
            dayText: String(dayNumber),
            weekdayText: weekdayText,
            monthText: monthText,
            monthOrdinal: monthYear * 12 + monthNumber,
            yearNumber: monthYear,
            yearText: yearText,
            accessiblePrefix: accessibleParts.prefix,
            accessibleSuffix: accessibleParts.suffix,
            date: date,
            month: month
        )
        OrgendaAnimatedDateHeading(formatted: formatted, yearExpansion: yearExpansion)
    }

    private static func accessibleDateParts(for date: Date, year: Int) -> (prefix: String, suffix: String) {
        let label = date.formatted(.dateTime.month(.abbreviated).day().year())
        let selectedYear = String(year)
        guard let range = label.range(of: selectedYear, options: .backwards) else {
            return (date.formatted(.dateTime.month(.abbreviated).day()) + " ", "")
        }
        return (String(label[..<range.lowerBound]), String(label[range.upperBound...]))
    }
}

private struct FormattedHeading: Equatable {
    let dayNumber: Int
    let dayText: String
    let weekdayText: String
    let monthText: String
    let monthOrdinal: Int
    let yearNumber: Int
    let yearText: String
    let accessiblePrefix: String
    let accessibleSuffix: String
    let date: Date
    let month: Date
}

private struct OrgendaAnimatedDateHeading: View, Animatable {
    let formatted: FormattedHeading
    var yearExpansion: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var dayNumberSize = 50.0
    @ScaledMetric(relativeTo: .title3) private var monthYearSize = 20.0
    @ScaledMetric(relativeTo: .largeTitle) private var expandedYearSize = 34.0
    @ScaledMetric(relativeTo: .subheadline) private var accessibleYearSize = 17.0

    var animatableData: CGFloat {
        get { yearExpansion }
        set { yearExpansion = newValue }
    }

    private var progress: CGFloat { min(max(yearExpansion, 0), 1) }
    private var detailOpacity: CGFloat {
        let fade = min(progress / 0.45, 1)
        return 1 - fade * fade * (3 - 2 * fade)
    }
    private var sourceYearSize: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? accessibleYearSize : monthYearSize
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .lastTextBaseline, spacing: 0) {
                    Text(formatted.accessiblePrefix)
                        .opacity(detailOpacity)
                        .offset(y: sourceYearSize * progress)
                    yearPlaceholder
                    Text(formatted.accessibleSuffix)
                        .opacity(detailOpacity)
                        .offset(y: sourceYearSize * progress)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(OrgendaTheme.ink)
            } else {
                HStack(alignment: .lastTextBaseline, spacing: OrgendaSpacing.contentInset) {
                    Text(formatted.dayText)
                        .font(.system(size: dayNumberSize, weight: .bold, design: .rounded))
                        .foregroundStyle(OrgendaTheme.ink)
                        .fixedSize()
                        .contentTransition(reduceMotion ? .opacity : .numericText(
                            value: Double(formatted.dayNumber)
                        ))
                        .opacity(detailOpacity)
                        .offset(x: -12 * progress)

                    VStack(alignment: .leading, spacing: OrgendaSpacing.compactInset) {
                        Text(formatted.weekdayText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .opacity(detailOpacity)
                            .offset(y: sourceYearSize * progress)
                        monthLabel
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlayPreferenceValue(CalendarYearAnchor.self) { anchor in
            GeometryReader { proxy in
                if let anchor {
                    let source = proxy[anchor]
                    let targetSize = dynamicTypeSize.isAccessibilitySize ? accessibleYearSize : expandedYearSize
                    // A single visible year travels from its real inline bounds
                    // to the expanded heading, including during spring settling.
                    Text(formatted.yearText)
                        .font(.system(size: sourceYearSize,
                                      weight: .semibold, design: .rounded))
                        .foregroundStyle(OrgendaTheme.ink)
                        .fixedSize()
                        .contentTransition(reduceMotion ? .opacity : .numericText(
                            value: Double(formatted.yearNumber)
                        ))
                        .scaleEffect(1 + (targetSize / sourceYearSize - 1) * progress, anchor: .leading)
                        .frame(width: proxy.size.width, alignment: .leading)
                        .position(
                            x: proxy.size.width / 2 + source.minX * (1 - progress),
                            y: source.midY + (proxy.size.height / 2 - source.midY) * progress
                        )
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(progress < 0.5
            ? Text(formatted.date, format: .dateTime.weekday(.wide).month(.wide).day().year())
            : Text(formatted.yearText))
    }

    private var monthLabel: some View {
        HStack(alignment: .lastTextBaseline, spacing: 0) {
            Text(formatted.monthText)
                .font(.title3.weight(.semibold))
                .foregroundStyle(OrgendaTheme.ink)
                .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(formatted.monthOrdinal)))
                .opacity(detailOpacity)
                .offset(y: sourceYearSize * progress)
            yearPlaceholder
        }
    }

    private var yearPlaceholder: some View {
        Text(formatted.yearText)
            .font(.system(size: sourceYearSize, weight: .semibold, design: .rounded))
            .fixedSize()
            .hidden()
            .anchorPreference(key: CalendarYearAnchor.self, value: .bounds) { $0 }
    }
}

private struct CalendarYearAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}
