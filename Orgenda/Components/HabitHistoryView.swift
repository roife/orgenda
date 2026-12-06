import SwiftUI

struct HabitHistoryView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let completedDates: Set<String>

    private static let compactColumns = Array(repeating: GridItem(.flexible(), spacing: OrgendaSpacing.compactInset), count: 14)
    private static let accessibleColumns = Array(repeating: GridItem(.flexible(), spacing: OrgendaSpacing.compactInset), count: 7)

    var body: some View {
        let calendar = Calendar.autoupdatingCurrent
        let today = calendar.startOfDay(for: .now)
        let columns = dynamicTypeSize.isAccessibilitySize ? Self.accessibleColumns : Self.compactColumns
        LazyVGrid(columns: columns, spacing: OrgendaSpacing.compactInset) {
            ForEach((0..<28).reversed(), id: \.self) { offset in
                let date = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
                let key = date.orgendaDayKey(in: calendar)
                let isCompleted = completedDates.contains(key)
                OrgendaCorners.indicator
                    .fill(isCompleted ? OrgendaTheme.habit : OrgendaTheme.habitPlaceholder)
                    .aspectRatio(1, contentMode: .fit)
                    .accessibilityLabel(date.formatted(date: .abbreviated, time: .omitted))
                    .accessibilityValue(isCompleted ? "Completed" : "Not completed")
                    .accessibilityIdentifier("habit.history.\(key)")
            }
        }
    }
}
