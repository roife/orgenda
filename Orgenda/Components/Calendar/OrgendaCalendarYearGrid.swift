import SwiftUI

struct OrgendaCalendarYearGrid: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let year: Date
    let selectedDate: Date
    let selectionID: String
    let selectionNamespace: Namespace.ID
    let reduceMotion: Bool
    let yearRowHeight: CGFloat
    let monthLabelHeight: CGFloat
    let exposesAccessibility: Bool
    let onSelectMonth: (Date) -> Void
    private let calendar = Calendar.autoupdatingCurrent

    var body: some View {
        let dates = OrgCalendarDates(calendar: calendar)
        let shortMonths = calendar.shortMonthSymbols
        let selectedComponents = calendar.dateComponents([.era, .year, .month, .day], from: selectedDate)
        let yearComponents = calendar.dateComponents([.era, .year], from: year)
        let isSelectedYear = selectedComponents.era == yearComponents.era && selectedComponents.year == yearComponents.year

        VStack(spacing: OrgendaCalendarLayout.yearRowSpacing) {
            ForEach(0..<4, id: \.self) { row in
                HStack(spacing: OrgendaSpacing.contentInset) {
                    ForEach(0..<3, id: \.self) { column in
                        let monthNumber = row * 3 + column + 1
                        let month = dates.monthInYear(monthNumber, year: year)
                        let isSelectedMonth = isSelectedYear && selectedComponents.month == monthNumber
                        let selectedDay = isSelectedMonth ? selectedComponents.day : nil
                        let label = shortMonths.indices.contains(monthNumber - 1)
                            ? shortMonths[monthNumber - 1]
                            : month.formatted(.dateTime.month(.abbreviated))
                        yearMonthButton(
                            for: month,
                            monthNumber: monthNumber,
                            shortLabel: label,
                            isSelectedMonth: isSelectedMonth,
                            selectedDay: selectedDay
                        )
                    }
                }
            }
        }
    }

    private func yearMonthButton(
        for month: Date,
        monthNumber: Int,
        shortLabel: String,
        isSelectedMonth: Bool,
        selectedDay: Int?
    ) -> some View {
        let key = month.orgendaDayKey(in: calendar)
        return Button {
            onSelectMonth(month)
        } label: {
            VStack(spacing: OrgendaSpacing.inlineGap) {
                Text(shortLabel)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(height: monthLabelHeight)
                if !dynamicTypeSize.isAccessibilitySize {
                    MiniMonthCanvas(
                        month: month,
                        monthNumber: monthNumber,
                        selectedDay: selectedDay,
                        calendar: calendar
                    )
                    .equatable()
                    .frame(maxWidth: .infinity)
                    .frame(height: OrgendaCalendarLayout.miniMonthHeight)
                    .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: yearRowHeight)
            .background {
                if dynamicTypeSize.isAccessibilitySize && isSelectedMonth {
                    OrgendaCorners.standard
                        .fill(OrgendaTheme.accentSoft)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(month.formatted(.dateTime.month(.wide).year()))
        .accessibilityHint("Shows this month")
        .accessibilityAddTraits(isSelectedMonth ? .isSelected : [])
        .accessibilityHidden(!exposesAccessibility)
        .accessibilityIdentifier("orgenda.calendar.month.\(key)")
    }
}

/// Replaces 42 SwiftUI views per mini-month (504 per year page) with a single
/// equatable Canvas matching `OrgendaCalendarYearCanvas` geometry pixel-for-pixel.
private struct MiniMonthCanvas: View, Equatable {
    let month: Date
    let monthNumber: Int
    let selectedDay: Int?
    let calendar: Calendar

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.month == rhs.month
            && lhs.monthNumber == rhs.monthNumber
            && lhs.selectedDay == rhs.selectedDay
            && lhs.calendar == rhs.calendar
    }

    var body: some View {
        let gridDays = OrgCalendarDates(calendar: calendar).daysInMonthGrid(for: month)
        let cells: [(index: Int, day: Int)] = gridDays.enumerated().compactMap { index, date in
            let parts = calendar.dateComponents([.month, .day], from: date)
            guard parts.month == monthNumber, let day = parts.day else { return nil }
            return (index, day)
        }
        Canvas(rendersAsynchronously: true) { context, size in
            let spacing = OrgendaCalendarLayout.miniMonthSpacing
            let cellWidth = (size.width - spacing * 6) / 7
            let rowHeight = OrgendaCalendarLayout.miniMonthDayHeight
            let diameter = OrgendaCalendarLayout.miniMonthSelectionDiameter
            for (index, day) in cells {
                let isSelected = selectedDay == day
                let center = CGPoint(
                    x: CGFloat(index % 7) * (cellWidth + spacing) + cellWidth / 2,
                    y: CGFloat(index / 7) * (rowHeight + spacing) + rowHeight / 2
                )
                if isSelected {
                    let rect = CGRect(
                        x: center.x - diameter / 2,
                        y: center.y - diameter / 2,
                        width: diameter,
                        height: diameter
                    )
                    context.fill(Path(ellipseIn: rect), with: .color(OrgendaTheme.accent))
                }
                context.draw(
                    Text(String(day))
                        .font(.system(
                            size: OrgendaCalendarLayout.miniMonthDayNumberSize,
                            weight: isSelected ? .semibold : .regular,
                            design: .rounded
                        ))
                        .foregroundStyle(isSelected ? OrgendaTheme.onAccent : OrgendaTheme.ink),
                    at: center
                )
            }
        }
    }
}
