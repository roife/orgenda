import SwiftUI

enum OrgendaDateLayout {
    static let dayDiameter: CGFloat = 34
    static let dayNumberSize: CGFloat = 15
    static let weekdayLineHeight: CGFloat = 17
    static let eventMarkerDiameter: CGFloat = 3
    static let eventMarkerSpacing = OrgendaSpacing.textGap
    static let dayCellHeight: CGFloat = 44

    static func accessibleDayDiameter(numberSize: CGFloat) -> CGFloat {
        max(dayDiameter, numberSize * 1.4 + 12)
    }
}

struct OrgendaDateButton: View, Equatable {
    struct Selection: Equatable {
        let id: String
        let namespace: Namespace.ID
    }

    let date: Date
    let dayNumber: Int
    let isWeekend: Bool
    let isSelected: Bool
    let isToday: Bool
    var isDimmed = false
    var showsWeekday = false
    var scalesForAccessibility = false
    // A non-nil value reserves the marker slot, even on unmarked dates.
    var eventMarker: Bool? = nil
    var selection: Selection? = nil
    let action: () -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.date == rhs.date
            && lhs.dayNumber == rhs.dayNumber
            && lhs.isWeekend == rhs.isWeekend
            && lhs.isSelected == rhs.isSelected
            && lhs.isToday == rhs.isToday
            && lhs.isDimmed == rhs.isDimmed
            && lhs.showsWeekday == rhs.showsWeekday
            && lhs.scalesForAccessibility == rhs.scalesForAccessibility
            && lhs.eventMarker == rhs.eventMarker
            && lhs.selection == rhs.selection
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var scaledDayNumberSize = OrgendaDateLayout.dayNumberSize

    var body: some View {
        Button(action: action) {
            VStack(spacing: showsWeekday ? OrgendaSpacing.compactInset : OrgendaDateLayout.eventMarkerSpacing) {
                if showsWeekday {
                    Text(date, format: .dateTime.weekday(.narrow))
                        .textCase(.uppercase)
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(isWeekend ? OrgendaTheme.weekend : .secondary)
                }

                dayNumberView

                if let eventMarker {
                    Circle()
                        .fill(eventMarker ? OrgendaTheme.accent : .clear)
                        .frame(
                            width: OrgendaDateLayout.eventMarkerDiameter,
                            height: OrgendaDateLayout.eventMarkerDiameter
                        )
                }
            }
            .dynamicTypeSize(scalesForAccessibility ? dynamicTypeSize : min(dynamicTypeSize, .xxxLarge))
            .frame(maxWidth: .infinity, minHeight: OrgendaDateLayout.dayCellHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).month(.wide).day().year()))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var selectionSurface: some View {
        let surface = Circle()
            .fill(OrgendaTheme.accent)
            .frame(width: dayDiameter, height: dayDiameter)

        if let selection, !reduceMotion {
            surface
                .matchedGeometryEffect(id: selection.id, in: selection.namespace, properties: .frame)
        } else {
            surface
                .transition(.opacity)
        }
    }

    private var dayNumberView: some View {
        Text(String(dayNumber))
            .font(.subheadline.weight(isSelected ? .semibold : .regular))
            .fontDesign(.rounded)
            .lineLimit(1)
            .foregroundStyle(dayColor)
            .frame(width: dayDiameter, height: dayDiameter)
            .background {
                // Content selection stays in the grid's normal drawing order.
                if isSelected {
                    selectionSurface
                } else if isToday {
                    Circle()
                        .stroke(OrgendaTheme.todayOutline, lineWidth: 1.5)
                }
            }
    }

    private var dayDiameter: CGFloat {
        guard scalesForAccessibility && dynamicTypeSize.isAccessibilitySize else {
            return OrgendaDateLayout.dayDiameter
        }
        return OrgendaDateLayout.accessibleDayDiameter(numberSize: scaledDayNumberSize)
    }

    private var dayColor: Color {
        if isSelected { return OrgendaTheme.onAccent }
        return OrgendaTheme.calendarDayColor(isWeekend: isWeekend, isDimmed: isDimmed, contrast: colorSchemeContrast)
    }
}
