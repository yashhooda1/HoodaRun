import HealthKit
import SwiftData
import SwiftUI
import WorkoutKit

/// Tapping a calendar day: planned runs, completed activities, and "Add Workout".
struct DayDetailView: View {
    let day: Date
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(PlanCoordinator.self) private var coordinator
    @Query private var runs: [ScheduledRun]
    @Query private var allRuns: [ScheduledRun]
    @State private var workouts: [HKWorkout] = []
    @State private var showPicker = false

    init(day: Date) {
        self.day = day
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        _runs = Query(filter: #Predicate<ScheduledRun> { $0.date >= start && $0.date < end }, sort: \.date)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Planned") {
                    if runs.isEmpty {
                        Text("Rest day").foregroundStyle(.secondary)
                    }
                    ForEach(runs) { run in
                        NavigationLink {
                            ScheduledRunView(run: run)
                        } label: {
                            RunRow(spec: run.spec, completed: run.isCompleted)
                        }
                    }
                    .onDelete { offsets in
                        let doomed = offsets.map { runs[$0] }
                        Task { for r in doomed { await coordinator.delete(r, context: context) } }
                    }
                    Button {
                        showPicker = true
                    } label: {
                        Label("Add Workout", systemImage: "plus.circle.fill")
                    }
                }

                if !workouts.isEmpty {
                    Section("Activities") {
                        ForEach(workouts, id: \.uuid) { w in
                            NavigationLink {
                                RunDetailView(workout: w, plan: allRuns.first { $0.completedWorkoutID == w.uuid }?.spec)
                            } label: {
                                ActivityRow(workout: w)
                            }
                        }
                    }
                }
            }
            .navigationTitle(day.formatted(.dateTime.weekday(.wide).month().day()))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showPicker) { TemplatePickerView(day: day) }
            .task { await loadWorkouts() }
        }
    }

    private func loadWorkouts() async {
        let start = Calendar.current.startOfDay(for: day)
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return }
        workouts = (try? await HealthService.shared.runningWorkouts(from: start, to: end)) ?? []
    }
}

/// One planned run: structure, reschedule, send to watch, edit, delete.
struct ScheduledRunView: View {
    let run: ScheduledRun
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(PlanCoordinator.self) private var coordinator
    @State private var date: Date
    @State private var editing = false
    @State private var message: String?
    @State private var showingPreview = false

    init(run: ScheduledRun) {
        self.run = run
        _date = State(initialValue: run.date)
    }

    var body: some View {
        Form {
            Section { WorkoutStructureView(spec: run.spec) }

            Section("When") {
                DatePicker("Start", selection: $date)
                    .onChange(of: date) { _, newDate in
                        Task { await coordinator.move(run, to: newDate, context: context) }
                    }
            }

            if run.isCompleted, let d = run.completedDistance, let t = run.completedDuration {
                Section("Completed") {
                    LabeledContent("Distance", value: "\(Fmt.miles(d)) mi")
                    LabeledContent("Time", value: Fmt.duration(t))
                    LabeledContent("Avg Pace", value: Fmt.pace(d > 0 ? t / (d / metersPerMile) : nil))
                }
            }

            Section {
                Button("Preview & Send to Apple Watch", systemImage: "applewatch") {
                    showingPreview = true
                }
                Button("Edit Workout", systemImage: "pencil") { editing = true }
                Button("Delete", systemImage: "trash", role: .destructive) {
                    let target = run
                    dismiss()
                    Task { await coordinator.delete(target, context: context) }
                }
            } footer: {
                if let message { Text(message) }
            }
        }
        .navigationTitle(run.name)
        .navigationBarTitleDisplayMode(.inline)
        .workoutPreview(WorkoutKitBridge.plan(for: run.spec.resolved(with: coordinator.paces), id: run.id),
                        isPresented: $showingPreview)
        .sheet(isPresented: $editing) {
            NavigationStack {
                WorkoutEditorView(spec: run.spec) { updated in
                    Task { await coordinator.update(run, spec: updated, context: context) }
                }
            }
        }
    }
}

/// Pick a library workout (or build a new one) for a given day.
struct TemplatePickerView: View {
    let day: Date
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(PlanCoordinator.self) private var coordinator
    @Query(sort: \WorkoutTemplate.createdAt) private var templates: [WorkoutTemplate]
    @State private var time: Date
    @State private var creating = false

    init(day: Date) {
        self.day = day
        _time = State(initialValue: Calendar.current.date(bySettingHour: 6, minute: 0, second: 0, of: day) ?? day)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DatePicker("Start time", selection: $time, displayedComponents: .hourAndMinute)
                    Button("Create New Workout", systemImage: "plus.circle") { creating = true }
                }
                ForEach(RunType.allCases) { type in
                    let items = templates.filter { $0.runType == type }
                    if !items.isEmpty {
                        Section(type.label) {
                            ForEach(items) { template in
                                Button { schedule(template.spec) } label: { RunRow(spec: template.spec) }
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Add to \(day.formatted(.dateTime.month(.abbreviated).day()))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .sheet(isPresented: $creating) {
                NavigationStack {
                    WorkoutEditorView(spec: .blank) { spec in
                        context.insert(WorkoutTemplate(spec: spec))
                        schedule(spec)
                    }
                }
            }
        }
    }

    private func schedule(_ spec: WorkoutSpec) {
        let start = time
        Task {
            await coordinator.schedule(spec, on: start, context: context)
            dismiss()
        }
    }
}
