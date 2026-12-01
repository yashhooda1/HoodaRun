import SwiftUI

/// Garmin Connect–style workout builder: warm up, repeat blocks of steps, cool down.
struct WorkoutEditorView: View {
    @State private var draft: WorkoutSpec
    let onSave: (WorkoutSpec) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(PlanCoordinator.self) private var coordinator

    init(spec: WorkoutSpec, onSave: @escaping (WorkoutSpec) -> Void) {
        _draft = State(initialValue: spec)
        self.onSave = onSave
    }

    var body: some View {
        let p = coordinator.paces
        let est = draft.estimate(paces: p)
        Form {
            Section("Workout") {
                TextField("Name", text: $draft.name)
                Picker("Type", selection: $draft.type) {
                    ForEach(RunType.allCases) { Text($0.label).tag($0) }
                }
                TextField("Notes", text: $draft.notes, axis: .vertical)
            }

            Section("Warm Up") {
                Toggle("Include warm up", isOn: presence(\.warmup, default: .warmup(.distance(meters: metersPerMile))))
                if let warmup = draft.warmup {
                    NavigationLink { StepEditorView(step: unwrap(\.warmup, fallback: warmup)) } label: { StepRow(step: warmup) }
                }
            }

            ForEach($draft.blocks) { $block in
                Section {
                    Stepper("Repeat \(block.iterations)×", value: $block.iterations, in: 1...50)
                    ForEach($block.steps) { $step in
                        NavigationLink { StepEditorView(step: $step) } label: { StepRow(step: step) }
                    }
                    .onDelete { $block.wrappedValue.steps.remove(atOffsets: $0) }
                    Menu {
                        Button("Run step") { $block.wrappedValue.steps.append(.run(.distance(meters: 400), .at(.fiveK))) }
                        Button("Recovery step") { $block.wrappedValue.steps.append(.recover(.time(seconds: 90))) }
                    } label: {
                        Label("Add Step", systemImage: "plus")
                    }
                } header: {
                    HStack {
                        Text(block.iterations > 1 ? "Repeat Block" : "Block")
                        Spacer()
                        Button("Remove", role: .destructive) {
                            let id = block.id
                            draft.blocks.removeAll { $0.id == id }
                        }
                        .font(.caption)
                        .textCase(nil)
                    }
                }
            }

            Section {
                Menu {
                    Button("Steady run") {
                        draft.blocks.append(.single(.run(.distance(meters: 3 * metersPerMile), .at(.easy))))
                    }
                    Button("Intervals (run + recover)") {
                        draft.blocks.append(.repeat(6, [.run(.distance(meters: 800), .at(.fiveK)),
                                                        .recover(.distance(meters: 400))]))
                    }
                    Button("Strides") {
                        draft.blocks.append(.repeat(6, [.run(.time(seconds: 20), name: "Stride"),
                                                        .recover(.time(seconds: 60))]))
                    }
                    Button("Fartlek surges") {
                        draft.blocks.append(.repeat(8, [.run(.time(seconds: 60), .at(.fiveK), name: "Surge"),
                                                        .recover(.time(seconds: 60))]))
                    }
                } label: {
                    Label("Add Block", systemImage: "plus.rectangle.on.rectangle")
                }
            }

            Section("Cool Down") {
                Toggle("Include cool down", isOn: presence(\.cooldown, default: .cooldown(.distance(meters: metersPerMile))))
                if let cooldown = draft.cooldown {
                    NavigationLink { StepEditorView(step: unwrap(\.cooldown, fallback: cooldown)) } label: { StepRow(step: cooldown) }
                }
            }

            Section("Estimate") {
                LabeledContent("Distance", value: Fmt.distance(est.meters))
                LabeledContent("Time", value: Fmt.duration(est.seconds))
                Text(draft.summary).font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(draft.name.isEmpty ? "New Workout" : draft.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    onSave(draft)
                    dismiss()
                }
                .disabled(!draft.isValid || draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func presence(_ kp: WritableKeyPath<WorkoutSpec, WorkoutStepSpec?>, default d: WorkoutStepSpec) -> Binding<Bool> {
        Binding(get: { draft[keyPath: kp] != nil },
                set: { draft[keyPath: kp] = $0 ? (draft[keyPath: kp] ?? d) : nil })
    }

    private func unwrap(_ kp: WritableKeyPath<WorkoutSpec, WorkoutStepSpec?>, fallback: WorkoutStepSpec) -> Binding<WorkoutStepSpec> {
        Binding(get: { draft[keyPath: kp] ?? fallback },
                set: { draft[keyPath: kp] = $0 })
    }
}

/// Edit one step: type, duration (open / distance / time) and target (pace / HR zone).
struct StepEditorView: View {
    @Binding var step: WorkoutStepSpec
    @Environment(PlanCoordinator.self) private var coordinator
    @State private var unit: DistUnit = .mi

    private enum GoalKind: String, CaseIterable, Identifiable {
        case open = "Open", distance = "Distance", time = "Time"
        var id: String { rawValue }
    }

    private enum TargetKind: String, CaseIterable, Identifiable {
        case none = "None", zone = "Zone", pace = "Pace", hr = "HR"
        var id: String { rawValue }
    }

    enum DistUnit: String, CaseIterable, Identifiable {
        case mi, km, m
        var id: String { rawValue }
        var meters: Double {
            switch self {
            case .mi: return metersPerMile
            case .km: return 1000
            case .m: return 1
            }
        }
    }

    var body: some View {
        let p = coordinator.paces
        Form {
            Section("Step") {
                Picker("Type", selection: $step.kind) {
                    ForEach(StepKind.allCases) { Text($0.label).tag($0) }
                }
                TextField("Custom name (optional)", text: nameBinding)
            }

            Section("Duration") {
                Picker("Goal", selection: goalKind) {
                    ForEach(GoalKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                switch step.goal {
                case .distance:
                    HStack {
                        TextField("Distance", value: distanceValue, format: .number.precision(.fractionLength(0...3)))
                            .keyboardType(.decimalPad)
                        Picker("Unit", selection: $unit) {
                            ForEach(DistUnit.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                case .time:
                    Stepper("Minutes: \(minutes.wrappedValue)", value: minutes, in: 0...300)
                    Stepper("Seconds: \(seconds.wrappedValue)", value: seconds, in: 0...55, step: 5)
                case .open:
                    Text("Advance to the next step manually on the watch.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Target") {
                Picker("Target", selection: targetKind) {
                    ForEach(TargetKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                switch step.target {
                case .pace(let fast, let slow):
                    Stepper("Fast: \(Fmt.pace(Double(fast)))", value: paceBinding(fast: true), in: 150...1200, step: 5)
                    Stepper("Slow: \(Fmt.pace(Double(slow)))", value: paceBinding(fast: false), in: 150...1200, step: 5)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            preset("Easy", p.easy, 30)
                            preset("MP", p.marathon, 8)
                            preset("HM", p.half, 6)
                            preset("Tempo", p.tempo, 8)
                            preset("10K", p.tenK, 6)
                            preset("5K", p.interval, 6)
                            preset("Mile", p.repetition, 5)
                        }
                    }
                case .heartRateZone(let zone):
                    Stepper("Zone \(zone)", value: zoneBinding, in: 1...5)
                case .zone(_, let off):
                    Picker("Zone", selection: paceZoneBinding) {
                        ForEach(PaceZone.allCases) { Text($0.label).tag($0) }
                    }
                    Stepper(off == 0 ? "On pace" : "\(off > 0 ? "Slower" : "Faster") by \(abs(off))s/mi",
                            value: zoneOffsetBinding, in: -60...60, step: 5)
                    if let current = step.target.resolved(p).summary {
                        Text("Currently \(current). Updates when your paces change.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                case .none:
                    EmptyView()
                }
            }
        }
        .navigationTitle(step.name ?? step.kind.label)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if case .distance(let m) = step.goal { unit = m < 1500 ? .m : .mi }
        }
    }

    private func preset(_ title: String, _ center: Int, _ tolerance: Int) -> some View {
        Button(title) { step.target = coordinator.paces.target(center, tolerance) }
            .buttonStyle(.bordered)
    }

    // MARK: Bindings

    private var paceZoneBinding: Binding<PaceZone> {
        Binding(get: {
            if case let .zone(z, _) = step.target { return z }
            return .easy
        }, set: { z in
            var off = 0
            if case let .zone(_, o) = step.target { off = o }
            step.target = .zone(z, offset: off)
        })
    }

    private var zoneOffsetBinding: Binding<Int> {
        Binding(get: {
            if case let .zone(_, o) = step.target { return o }
            return 0
        }, set: { o in
            if case let .zone(z, _) = step.target { step.target = .zone(z, offset: o) }
        })
    }

    private var nameBinding: Binding<String> {
        Binding(get: { step.name ?? "" }, set: { step.name = $0.isEmpty ? nil : $0 })
    }

    private var goalKind: Binding<GoalKind> {
        Binding(get: {
            switch step.goal {
            case .open: return .open
            case .distance: return .distance
            case .time: return .time
            }
        }, set: { kind in
            switch kind {
            case .open: step.goal = .open
            case .distance: step.goal = .distance(meters: metersPerMile); unit = .mi
            case .time: step.goal = .time(seconds: 300)
            }
        })
    }

    private var distanceValue: Binding<Double> {
        Binding(get: {
            if case .distance(let m) = step.goal { return m / unit.meters }
            return 0
        }, set: { step.goal = .distance(meters: max(0, $0) * unit.meters) })
    }

    private var totalSeconds: Int {
        if case .time(let s) = step.goal { return Int(s) }
        return 0
    }

    private var minutes: Binding<Int> {
        Binding(get: { totalSeconds / 60 },
                set: { step.goal = .time(seconds: Double($0 * 60 + totalSeconds % 60)) })
    }

    private var seconds: Binding<Int> {
        Binding(get: { totalSeconds % 60 },
                set: { step.goal = .time(seconds: Double((totalSeconds / 60) * 60 + $0)) })
    }

    private var targetKind: Binding<TargetKind> {
        Binding(get: {
            switch step.target {
            case .none: return .none
            case .pace: return .pace
            case .heartRateZone: return .hr
            case .zone: return .zone
            }
        }, set: { kind in
            let p = coordinator.paces
            switch kind {
            case .none: step.target = .none
            case .pace: step.target = p.target(step.kind == .work ? p.interval : p.easy, 10)
            case .hr: step.target = .heartRateZone(2)
            case .zone: step.target = .at(step.kind == .work ? .fiveK : .easy)
            }
        })
    }

    private func paceBinding(fast: Bool) -> Binding<Int> {
        Binding(get: {
            if case let .pace(f, s) = step.target { return fast ? f : s }
            return 0
        }, set: { value in
            guard case let .pace(f, s) = step.target else { return }
            step.target = fast
                ? .pace(fastSecPerMile: value, slowSecPerMile: max(s, value))
                : .pace(fastSecPerMile: min(f, value), slowSecPerMile: value)
        })
    }

    private var zoneBinding: Binding<Int> {
        Binding(get: {
            if case .heartRateZone(let z) = step.target { return z }
            return 2
        }, set: { step.target = .heartRateZone($0) })
    }
}
