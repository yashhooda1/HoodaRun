import Charts
import SwiftData
import SwiftUI

/// Lactate threshold: current estimate, the training paces and HR zones it implies,
/// how it was calculated, the trend, and ways to make it more accurate.
struct ThresholdView: View {
    @Environment(PlanCoordinator.self) private var coordinator
    @Environment(\.modelContext) private var context
    @Query(sort: \ThresholdEstimate.date) private var history: [ThresholdEstimate]
    @State private var enteringRace = false
    @State private var message: String?

    var body: some View {
        @Bindable var c = coordinator
        NavigationStack {
            List {
                Section {
                    summary
                    recalcButton
                } footer: {
                    if let m = coordinator.thresholdMessage ?? message { Text(m) }
                }

                if let r = coordinator.threshold {
                    pacesSection(r)
                    if let lthr = r.lthr { hrSection(lthr, maxHR: r.maxHR) }
                    if !r.methods.isEmpty { methodsSection(r) }
                }

                if history.count >= 2 { trendSection }

                Section {
                    Button("Schedule a 30-min threshold test", systemImage: "stopwatch") {
                        Task {
                            let d = await coordinator.scheduleThresholdTest(context)
                            message = "Threshold test scheduled for \(d.formatted(.dateTime.weekday(.wide).hour().minute())) and sent to your watch."
                        }
                    }
                    Button("Enter a race result", systemImage: "flag.checkered") { enteringRace = true }
                    Toggle("Auto-update paces from my training", isOn: $c.autoUpdateFromTraining)
                    Stepper(value: maxHRBinding, in: 140...225) {
                        Text("Max HR: \(maxHRBinding.wrappedValue) bpm")
                        + Text(coordinator.maxHROverride == nil ? "  (from your runs)" : "").foregroundColor(.secondary)
                    }
                    if coordinator.maxHROverride != nil {
                        Button("Use max HR from my runs") { coordinator.maxHROverride = nil }
                    }
                } header: {
                    Text("Improve accuracy")
                } footer: {
                    Text("The test is the most accurate: 15 min easy, then 30 minutes at the hardest pace you can hold evenly, solo and on flat ground. Your average pace for the 30 minutes and your average heart rate over the last 20 become your threshold, and your paces update automatically.")
                }
            }
            .navigationTitle("Threshold")
            .sheet(isPresented: $enteringRace) { RaceResultSheet() }
        }
    }

    // MARK: Summary

    @ViewBuilder private var summary: some View {
        if let r = coordinator.threshold {
            VStack(alignment: .leading, spacing: 8) {
                Text("Lactate threshold pace").font(.subheadline).foregroundStyle(.secondary)
                Text(Fmt.pace(r.ltSecPerMile))
                    .font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                HStack(spacing: 20) {
                    stat("LTHR", r.lthr.map { "\($0) bpm" } ?? "--")
                    stat("VDOT", r.vdot.formatted(.number.precision(.fractionLength(1))))
                    stat("Confidence", r.confidence.label, color: color(r.confidence))
                }
                Text("\(r.source) · \(r.date.formatted(.relative(presentation: .named)))"
                     + (r.runsAnalyzed > 0 ? " · \(r.runsAnalyzed) runs analyzed" : ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("No threshold yet").font(.headline)
                Text("HoodaRun estimates your lactate threshold from runs recorded on your Apple Watch: your best sustained efforts, how your heart rate tracks your pace, and Apple's cardio fitness score. It then sets every training pace from it.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
    }

    private var recalcButton: some View {
        Button {
            Task { await coordinator.recalculateThreshold(context) }
        } label: {
            HStack {
                Label(coordinator.threshold == nil ? "Analyze my training" : "Recalculate from my training",
                      systemImage: "waveform.path.ecg")
                Spacer()
                if coordinator.isEstimatingThreshold { ProgressView() }
            }
        }
        .disabled(coordinator.isEstimatingThreshold)
    }

    // MARK: Sections

    private func pacesSection(_ r: ThresholdResult) -> some View {
        let proposed = r.paces
        let current = coordinator.paces
        return Section {
            ForEach(PaceZone.allCases) { z in
                let new = proposed.pace(for: z)
                let old = current.pace(for: z)
                HStack {
                    Text(z.label).fontWeight(z == .threshold ? .semibold : .regular)
                    Spacer()
                    if new != old {
                        Text(Fmt.paceShort(Double(old))).strikethrough().foregroundStyle(.secondary)
                    }
                    Text(Fmt.pace(Double(new))).monospacedDigit()
                }
            }
            Button("Apply to my workouts", systemImage: "checkmark.circle") {
                Task {
                    await coordinator.applyThreshold(context)
                    message = "Paces updated. Your library and upcoming runs on your watch now use them."
                }
            }
            .disabled(proposed == current)
        } header: {
            Text("Training paces")
        } footer: {
            Text(proposed == current
                 ? "These are your current paces. Workouts use pace zones, so they follow your threshold."
                 : "Crossed-out values are your current paces. Applying updates the whole library and the upcoming runs on your watch.")
        }
    }

    private func hrSection(_ lthr: Int, maxHR: Int?) -> some View {
        Section {
            ForEach(HeartRateZones.friel(lthr: lthr)) { z in
                HStack {
                    Text(z.name)
                    Spacer()
                    Text("\(z.rangeText) bpm").monospacedDigit().foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Heart rate zones")
        } footer: {
            Text("Joe Friel's zones from your LTHR of \(lthr) bpm" + (maxHR.map { " · max HR \($0)" } ?? "") + ".")
        }
    }

    private func methodsSection(_ r: ThresholdResult) -> some View {
        Section("How it was calculated") {
            ForEach(r.methods) { m in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(m.name).font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(m.ltSecPerMile.map { Fmt.pace($0) } ?? "--").monospacedDigit()
                    }
                    Text(m.detail).font(.caption).foregroundStyle(.secondary)
                    Text("\(m.confidence.label) confidence").font(.caption2).foregroundStyle(color(m.confidence))
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var trendSection: some View {
        Section {
            Chart(history) { e in
                LineMark(x: .value("Date", e.date), y: .value("Threshold", e.ltSecPerMile))
                PointMark(x: .value("Date", e.date), y: .value("Threshold", e.ltSecPerMile))
            }
            .chartYScale(domain: .automatic(includesZero: false, reversed: true))
            .chartYAxis {
                AxisMarks { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let s = value.as(Double.self) { Text(Fmt.paceShort(s)) }
                    }
                }
            }
            .frame(height: 170)
            .padding(.vertical, 6)
        } header: {
            Text("Threshold trend")
        } footer: {
            Text("Higher is faster.")
        }
    }

    // MARK: Helpers

    private var maxHRBinding: Binding<Int> {
        Binding(get: { coordinator.maxHROverride ?? coordinator.threshold?.maxHR ?? 185 },
                set: { coordinator.maxHROverride = $0 })
    }

    private func stat(_ title: String, _ value: String, color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(color)
        }
    }

    private func color(_ c: Confidence) -> Color {
        switch c {
        case .low: return .orange
        case .medium: return .yellow
        case .high: return .green
        }
    }
}

/// Manual entry: race or time-trial result → VDOT → threshold and paces.
private struct RaceResultSheet: View {
    @Environment(PlanCoordinator.self) private var coordinator
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var distance = RaceDistance.fiveK
    @State private var time = ""

    enum RaceDistance: String, CaseIterable, Identifiable {
        case mile = "Mile", fiveK = "5K", tenK = "10K", half = "Half Marathon", marathon = "Marathon"
        var id: String { rawValue }
        var meters: Double {
            switch self {
            case .mile: return metersPerMile
            case .fiveK: return 5_000
            case .tenK: return 10_000
            case .half: return 21_097.5
            case .marathon: return 42_195
            }
        }
    }

    private var seconds: Double? { Self.parse(time) }

    private var vdot: Double? {
        guard let s = seconds, let v = Daniels.vdot(meters: distance.meters, seconds: s), (20...85).contains(v) else { return nil }
        return v
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Distance", selection: $distance) {
                        ForEach(RaceDistance.allCases) { Text($0.rawValue).tag($0) }
                    }
                    TextField("Time, e.g. 19:45 or 1:29:30", text: $time)
                        .keyboardType(.numbersAndPunctuation)
                } footer: {
                    Text("Use a race or all-out time trial from the last couple of months.")
                }

                if let v = vdot {
                    let p = PaceProfile(vdot: v)
                    Section("Your paces") {
                        LabeledContent("VDOT", value: v.formatted(.number.precision(.fractionLength(1))))
                        ForEach(PaceZone.allCases) { z in
                            LabeledContent(z.label, value: Fmt.pace(Double(p.pace(for: z))))
                        }
                    }
                }
            }
            .navigationTitle("Race Result")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Use") {
                        guard let s = seconds else { return }
                        let label = distance.rawValue
                        let meters = distance.meters
                        Task {
                            await coordinator.useRaceResult(meters: meters, seconds: s, label: label, context: context)
                            dismiss()
                        }
                    }
                    .disabled(vdot == nil)
                }
            }
        }
    }

    /// "19:45" → 1185, "1:29:30" → 5370.
    static func parse(_ s: String) -> Double? {
        let parts = s.split(separator: ":").map { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard (1...3).contains(parts.count), parts.allSatisfy({ $0 != nil }) else { return nil }
        let total = parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
        return total > 0 ? total : nil
    }
}
