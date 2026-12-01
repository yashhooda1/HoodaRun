import HealthKit
import SwiftData
import SwiftUI

private struct DaySelection: Identifiable {
    let id: Date
}

/// Garmin-style month grid: colored bars for planned runs (faded = upcoming,
/// solid = completed, gray = missed or unplanned activity).
struct CalendarView: View {
    @Environment(PlanCoordinator.self) private var coordinator
    @Query(sort: \ScheduledRun.date) private var runs: [ScheduledRun]

    @State private var month = Calendar.mondayFirst.dateInterval(of: .month, for: .now)?.start ?? .now
    @State private var selection: DaySelection?
    @State private var activities: [Date: [HKWorkout]] = [:]

    private let cal = Calendar.mondayFirst

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    header
                    weekdayRow
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                        ForEach(gridDays, id: \.self) { day in
                            DayCell(day: day,
                                    inMonth: cal.isDate(day, equalTo: month, toGranularity: .month),
                                    isToday: cal.isDateInToday(day),
                                    runs: runsByDay[day] ?? [],
                                    unplannedCount: unplanned(on: day))
                                .onTapGesture { selection = DaySelection(id: day) }
                        }
                    }
                    monthSummary
                }
                .padding(.horizontal, 8)
            }
            .navigationTitle("Calendar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Today") { month = cal.dateInterval(of: .month, for: .now)?.start ?? .now }
                }
            }
            .sheet(item: $selection) { DayDetailView(day: $0.id) }
            .task(id: month) { await loadActivities() }
        }
    }

    // MARK: Pieces

    private var header: some View {
        HStack {
            Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left") }
            Spacer()
            Text(month, format: .dateTime.month(.wide).year()).font(.title3.weight(.semibold))
            Spacer()
            Button { shiftMonth(1) } label: { Image(systemName: "chevron.right") }
        }
        .font(.title3)
        .padding(.horizontal, 8)
        .padding(.top, 4)
    }

    private var weekdayRow: some View {
        HStack(spacing: 4) {
            ForEach(["M", "T", "W", "T", "F", "S", "S"].indices, id: \.self) { i in
                Text(["M", "T", "W", "T", "F", "S", "S"][i])
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var monthSummary: some View {
        let inMonth = runs.filter { cal.isDate($0.date, equalTo: month, toGranularity: .month) }
        let planned = inMonth.reduce(0.0) { $0 + $1.spec.estimate(paces: coordinator.paces).meters }
        let done = inMonth.compactMap(\.completedDistance).reduce(0, +)
        return HStack {
            VStack(alignment: .leading) {
                Text("Planned").font(.caption).foregroundStyle(.secondary)
                Text("\(Fmt.miles(planned)) mi").font(.headline.monospacedDigit())
            }
            Spacer()
            VStack(alignment: .trailing) {
                Text("Completed").font(.caption).foregroundStyle(.secondary)
                Text("\(Fmt.miles(done)) mi").font(.headline.monospacedDigit())
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(.secondarySystemBackground)))
        .padding(.top, 6)
    }

    // MARK: Data

    private var gridDays: [Date] {
        guard let range = cal.range(of: .day, in: .month, for: month) else { return [] }
        let offset = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        let cells = Int((Double(offset + range.count) / 7).rounded(.up)) * 7
        guard let first = cal.date(byAdding: .day, value: -offset, to: month) else { return [] }
        return (0..<cells).compactMap { cal.date(byAdding: .day, value: $0, to: first) }
    }

    private var runsByDay: [Date: [ScheduledRun]] {
        Dictionary(grouping: runs) { cal.startOfDay(for: $0.date) }
    }

    private func unplanned(on day: Date) -> Int {
        let linked = Set(runs.compactMap(\.completedWorkoutID))
        return (activities[day] ?? []).filter { !linked.contains($0.uuid) }.count
    }

    private func shiftMonth(_ delta: Int) {
        if let m = cal.date(byAdding: .month, value: delta, to: month) { month = m }
    }

    private func loadActivities() async {
        guard let first = gridDays.first, let last = gridDays.last,
              let end = cal.date(byAdding: .day, value: 1, to: last) else { return }
        let workouts = (try? await HealthService.shared.runningWorkouts(from: first, to: end)) ?? []
        activities = Dictionary(grouping: workouts) { cal.startOfDay(for: $0.startDate) }
    }
}

extension Calendar {
    static var mondayFirst: Calendar {
        var c = Calendar.current
        c.firstWeekday = 2
        return c
    }
}

private struct DayCell: View {
    let day: Date
    let inMonth: Bool
    let isToday: Bool
    let runs: [ScheduledRun]
    let unplannedCount: Int

    private let maxBars = 3

    var body: some View {
        let extraUnplanned = min(unplannedCount, max(0, maxBars - runs.count))
        let overflow = runs.count + unplannedCount - maxBars
        VStack(alignment: .leading, spacing: 3) {
            Text(day, format: .dateTime.day())
                .font(.caption.bold())
                .foregroundStyle(inMonth ? .primary : .secondary)
            ForEach(runs.prefix(maxBars)) { run in
                RoundedRectangle(cornerRadius: 2)
                    .fill(barColor(run))
                    .frame(height: 6)
            }
            ForEach(0..<extraUnplanned, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 2).fill(Color.gray).frame(height: 6)
            }
            Spacer(minLength: 0)
            if overflow > 0 {
                Text("+\(overflow)").font(.caption2.bold()).foregroundStyle(.blue)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color(.secondarySystemBackground).opacity(inMonth ? 1 : 0.4)))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(isToday ? Color.blue : .clear, lineWidth: 2))
        .contentShape(Rectangle())
    }

    private func barColor(_ run: ScheduledRun) -> Color {
        if run.isCompleted { return run.runType.color }
        if run.isMissed { return .gray.opacity(0.5) }
        return run.runType.color.opacity(0.45)
    }
}
