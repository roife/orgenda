import SwiftUI

enum OrgendaCalendarLayout {
    static let miniMonthSelectionDiameter: CGFloat = 14
    static let miniMonthDayHeight: CGFloat = 11
    static let miniMonthDayNumberSize: CGFloat = 9
    static let miniMonthSpacing: CGFloat = 1
    static let yearRowSpacing: CGFloat = 10
    static let densityHandleHitSlop: CGFloat = 14
    static let monthRowSpacing = OrgendaSpacing.textGap
    static let monthRowCount = 6
    static let miniMonthHeight = miniMonthDayHeight * CGFloat(monthRowCount)
        + miniMonthSpacing * CGFloat(monthRowCount - 1)
    static let monthHeight = OrgendaDateLayout.dayCellHeight * CGFloat(monthRowCount)
        + monthRowSpacing * CGFloat(monthRowCount - 1)
}

/// Shared timing and curves for calendar density transitions.
enum OrgendaCalendarTransition {
    static let opacityMax = 1.0
    static let opacityMiddle = 0.66
    static let opacityBend = 6.0
    static let opacityEnd = 1.0
    static let blurMax = 5.0
    static let blurEnd = 1.0
    static let blurPower = 1.65
    static let morphPower = 1.0
    static let snapDuration = 0.32

    static func veilOpacity(at progress: CGFloat) -> Double {
        let value = min(max(Double(progress) / opacityEnd, 0), 1)
        let opacity = value <= 0.5
            ? opacityMiddle + (1 - opacityMiddle) * pow(1 - 2 * value, opacityBend)
            : opacityMiddle * (1 - pow(2 * value - 1, opacityBend))
        return opacityMax * opacity
    }

    static func blurRadius(at progress: CGFloat) -> CGFloat {
        let value = pow(min(max(Double(progress) / blurEnd, 0), 1), blurPower)
        let smoothed = value * value * value * (value * (value * 6 - 15) + 10)
        return CGFloat(blurMax * (1 - smoothed))
    }

    static func morphProgress(at progress: CGFloat) -> CGFloat {
        CGFloat(pow(min(max(Double(progress), 0), 1), morphPower))
    }
}

/// Geometry for week, month, year, and the resize transition between them.
struct OrgendaCalendarSizing {
    typealias Density = OrgendaCalendar.Density

    let usesAccessibilityText: Bool
    let dayNumberSize: CGFloat
    let weekdayLineHeight: CGFloat
    let monthLabelHeight: CGFloat
    let accessibleDayDiameter: CGFloat
    let accessibleDateStripHeight: CGFloat
    let yearRowHeight: CGFloat
    let yearHeight: CGFloat
    let weekSelectionHeight: CGFloat
    let monthSelectionHeight: CGFloat
    let yearSelectionHeight: CGFloat
    let monthDragPosition: CGFloat
    let yearDragPosition: CGFloat

    init(
        usesAccessibilityText: Bool,
        dayNumberSize: CGFloat,
        weekdayLineHeight: CGFloat,
        monthLabelHeight: CGFloat
    ) {
        self.usesAccessibilityText = usesAccessibilityText
        self.dayNumberSize = dayNumberSize
        self.weekdayLineHeight = weekdayLineHeight
        self.monthLabelHeight = monthLabelHeight

        let accessibleDiameter = OrgendaDateLayout.accessibleDayDiameter(numberSize: dayNumberSize)
        let accessibleStrip = accessibleDiameter + weekdayLineHeight + OrgendaDateLayout.eventMarkerDiameter
            + OrgendaSpacing.compactInset * 4
        let rowHeight: CGFloat = usesAccessibilityText ? max(44, monthLabelHeight + 16) : monthLabelHeight + 78
        let totalYearHeight = rowHeight * 4 + OrgendaCalendarLayout.yearRowSpacing * 3
        let weekdayChrome: CGFloat = usesAccessibilityText ? 0 : weekdayLineHeight + OrgendaSpacing.inlineGap

        self.accessibleDayDiameter = accessibleDiameter
        self.accessibleDateStripHeight = accessibleStrip
        self.yearRowHeight = rowHeight
        self.yearHeight = totalYearHeight

        let weekHeight = (usesAccessibilityText ? accessibleStrip : OrgendaDateLayout.dayCellHeight) + weekdayChrome
        let monthHeight = (usesAccessibilityText ? accessibleStrip : OrgendaCalendarLayout.monthHeight) + weekdayChrome
        self.weekSelectionHeight = weekHeight
        self.monthSelectionHeight = monthHeight
        self.yearSelectionHeight = totalYearHeight

        // Week and Month share a date strip at accessibility sizes, but still
        // need distinct drag stops so both remain reachable.
        let monthPos = max(96, monthHeight - weekHeight)
        self.monthDragPosition = monthPos
        self.yearDragPosition = monthPos + max(96, totalYearHeight - monthHeight)
    }

    func calendarHeight(for density: Density) -> CGFloat {
        switch density {
        case .week: usesAccessibilityText ? accessibleDateStripHeight : OrgendaDateLayout.dayCellHeight
        case .month: usesAccessibilityText ? accessibleDateStripHeight : OrgendaCalendarLayout.monthHeight
        case .year: yearHeight
        }
    }

    func selectionHeight(for density: Density) -> CGFloat {
        switch density {
        case .week: weekSelectionHeight
        case .month: monthSelectionHeight
        case .year: yearSelectionHeight
        }
    }

    func dragPosition(for density: Density) -> CGFloat {
        switch density {
        case .week: 0
        case .month: monthDragPosition
        case .year: yearDragPosition
        }
    }

    func density(at position: CGFloat) -> Density {
        if position < monthDragPosition / 2 { return .week }
        if position < (monthDragPosition + yearDragPosition) / 2 { return .month }
        return .year
    }

    func selectionHeight(at position: CGFloat) -> CGFloat {
        if position < monthDragPosition {
            let progress = position / monthDragPosition
            return weekSelectionHeight + (monthSelectionHeight - weekSelectionHeight) * progress
        }
        let progress = (position - monthDragPosition) / (yearDragPosition - monthDragPosition)
        return monthSelectionHeight + (yearSelectionHeight - monthSelectionHeight) * progress
    }

    var miniMonthTopInset: CGFloat {
        (yearRowHeight - monthLabelHeight - OrgendaSpacing.inlineGap - OrgendaCalendarLayout.miniMonthHeight) / 2
    }
}
