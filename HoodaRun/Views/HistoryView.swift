import HealthKit
import SwiftData
import SwiftUI

/// Recent runs from Apple Health (recorded by the Ultra), linked to their plan when matched.
struct HistoryView: View {
    @Query private var runs: [ScheduledRun]
    @State private var workouts: [HKWorkout] = []
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            List {
                if !loaded {
                    ProgressView()
                } else if workouts.isEmpty {
                    ContentUnavailableView("No runs yet", systemImage: "figure.run",
                                           description: Text("Runs recorded on your Apple Watch show up here."))
                }
                ForEach(workouts, id: \.uuid) { w in
                    let plan = runs.first { $0.completedWorkoutID == w.uuid }
                    NavigationLink {
                        RunDetailView(workout: w, plan: plan?.spec)
                    } label: {
                        ActivityRow(workout: w, plannedName: plan?.name)
                    }
                }
            }
            .navigationTitle("Activities")
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private func load() async {
        workouts = (try? await HealthService.shared.runningWorkouts(
            from: .now.addingTimeInterval(-90 * 86_400), to: .now, limit: 100)) ?? []
        loaded = true
    }
}

struct ActivityRow: View {
    let workout: HKWorkout
    var plannedName: String? = nil

    var body: some View {
        let d = workout.distanceMeters
        VStack(alignment: .leading, spacing: 3) {
            Text(plannedName ?? "Run").font(.headline)
            Text(workout.startDate, format: .dateTime.weekday().month().day().hour().minute())
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 14) {
                Label("\(Fmt.miles(d)) mi", systemImage: "ruler")
                Label(Fmt.duration(workout.duration), systemImage: "clock")
                Label(Fmt.pace(d > 0 ? workout.duration / (d / metersPerMile) : nil), systemImage: "speedometer")
            }
            .font(.caption.monospacedDigit())
        }
    }
}

/// Summary + mile splits + lap splits (planned vs actual when matched).
struct RunDetailView: View {
    let workout: HKWorkout
    let plan: WorkoutSpec?

    private enum Mode: String, CaseIterable, Identifiable {
        case miles = "Mile Splits", laps = "Laps"
        var id: String { rawValue }
    }

    @Environment(PlanCoordinator.self) private var coordinator
    @State private var analysis: RunAnalysis?
    @State private var mode: Mode = .miles
    @State private var error: String?

    var body: some View {
        List {
            if let a = analysis {
                Section {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                        stat("Distance", "\(Fmt.miles(a.distanceMeters)) mi")
                        stat("Time", Fmt.duration(a.movingTime))
                        stat("Avg Pace", Fmt.pace(a.avgPace))
                        stat("Avg HR", a.avgHR.map { "\(Int($0.rounded())) bpm" } ?? "--")
                    }
                    .padding(.vertical, 6)
                }

                if let plan {
                    Section("Planned") {
                        Text(plan.name).font(.headline)
                        Text(plan.summary).font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section {
                    Picker("Splits", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    let rows = mode == .miles ? a.mileSplits : a.laps
                    if rows.isEmpty {
                        Text(mode == .laps ? "No laps recorded for this run." : "Not enough distance data.")
                            .foregroundStyle(.secondary)
                    } else {
                        SplitHeaderRow()
                        ForEach(rows) { SplitRowView(split: $0) }
                    }
                }
            } else if let error {
                Text(error).foregroundStyle(.red)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(workout.startDate.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                let a = try await HealthService.shared.analyze(workout, plan: plan?.resolved(with: coordinator.paces))
                analysis = a
                if plan != nil, !a.laps.isEmpty { mode = .laps }
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SplitHeaderRow: View {
    var body: some View {
        HStack {
            Text("Split").frame(width: 84, alignment: .leading)
            Text("Dist").frame(maxWidth: .infinity, alignment: .trailing)
            Text("Time").frame(maxWidth: .infinity, alignment: .trailing)
            Text("Pace").frame(maxWidth: .infinity, alignment: .trailing)
            Text("HR").frame(width: 36, alignment: .trailing)
        }
        .font(.caption.bold())
        .foregroundStyle(.secondary)
    }
}

private struct SplitRowView: View {
    let split: Split

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(split.label).lineLimit(1).frame(width: 84, alignment: .leading)
                Text(Fmt.distance(split.distanceMeters)).frame(maxWidth: .infinity, alignment: .trailing)
                Text(Fmt.duration(split.movingTime)).frame(maxWidth: .infinity, alignment: .trailing)
                Text(split.paceSecPerMile.map { Fmt.paceShort($0) } ?? "--")
                    .foregroundStyle(paceColor)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Text(split.avgHR.map { "\(Int($0.rounded()))" } ?? "--").frame(width: 36, alignment: .trailing)
            }
            if let target = split.target?.summary {
                Text("Target \(target)").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline.monospacedDigit())
    }

    private var paceColor: Color {
        switch split.onTarget {
        case .some(true): return .green
        case .some(false): return .orange
        case .none: return .primary
        }
    }
}
