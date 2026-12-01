import SwiftUI

extension RunType {
    var color: Color {
        switch self {
        case .easy: return .green
        case .recovery: return .mint
        case .longRun: return .blue
        case .tempo: return .orange
        case .intervals: return .red
        case .speed: return .pink
        case .mileRepeats: return .purple
        case .fartlek: return .yellow
        case .strides: return .teal
        case .race: return .indigo
        case .test: return .brown
        }
    }
}

extension StepKind {
    var color: Color {
        switch self {
        case .warmup: return .red
        case .work: return .blue
        case .recovery: return .gray
        case .cooldown: return .green
        }
    }
}

/// A workout in a list: type stripe, name, structure, estimate.
struct RunRow: View {
    let spec: WorkoutSpec
    var completed = false
    @Environment(PlanCoordinator.self) private var coordinator

    var body: some View {
        let est = spec.estimate(paces: coordinator.paces)
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(spec.type.color)
                .frame(width: 5, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(spec.name).font(.headline)
                    if completed { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                }
                Text(spec.summary).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                WorkoutStripe(spec: spec, paces: coordinator.paces)
                    .padding(.top, 2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Fmt.distance(est.meters)).font(.subheadline.monospacedDigit())
                Text("~\(Int((est.seconds / 60).rounded())) min").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Garmin-style step bar: one segment per step, width ∝ estimated time,
/// red warm-up · blue run · gray recovery · green cool-down.
struct WorkoutStripe: View {
    let spec: WorkoutSpec
    let paces: PaceProfile

    var body: some View {
        let steps = spec.flattened.map { ($0.step.kind, max(WorkoutSpec.estimate($0.step, paces: paces).seconds, 1)) }
        let total = steps.reduce(0) { $0 + $1.1 }
        GeometryReader { geo in
            let gap: CGFloat = steps.count > 40 ? 1 : 2
            let usable = max(geo.size.width - gap * CGFloat(max(steps.count - 1, 0)), 0)
            HStack(spacing: gap) {
                ForEach(steps.indices, id: \.self) { i in
                    Capsule()
                        .fill(steps[i].0.color)
                        .frame(width: max(usable * steps[i].1 / total, 2))
                }
            }
        }
        .frame(height: 6)
    }
}

struct StepRow: View {
    let step: WorkoutStepSpec
    @Environment(PlanCoordinator.self) private var coordinator

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(step.kind.color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.name ?? step.kind.label)
                Text(step.summary).font(.caption).foregroundStyle(.secondary)
                if case .zone = step.target, let pace = step.target.resolved(coordinator.paces).summary {
                    Text(pace).font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
                }
            }
        }
    }
}

/// Read-only breakdown of a workout's structure.
struct WorkoutStructureView: View {
    let spec: WorkoutSpec
    @Environment(PlanCoordinator.self) private var coordinator

    var body: some View {
        let est = spec.estimate(paces: coordinator.paces)
        VStack(alignment: .leading, spacing: 10) {
            if let warmup = spec.warmup { StepRow(step: warmup) }
            ForEach(spec.blocks) { block in
                VStack(alignment: .leading, spacing: 6) {
                    if block.iterations > 1 {
                        Text("Repeat \(block.iterations)×").font(.caption.bold()).foregroundStyle(.secondary)
                    }
                    ForEach(block.steps) { StepRow(step: $0) }
                }
                .padding(.leading, block.iterations > 1 ? 10 : 0)
                .overlay(alignment: .leading) {
                    if block.iterations > 1 {
                        Rectangle().fill(.secondary.opacity(0.4)).frame(width: 2)
                    }
                }
            }
            if let cooldown = spec.cooldown { StepRow(step: cooldown) }
            Divider()
            HStack {
                Label(Fmt.distance(est.meters), systemImage: "ruler")
                Spacer()
                Label("~\(Fmt.duration(est.seconds))", systemImage: "clock")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            if !spec.notes.isEmpty {
                Text(spec.notes).font(.footnote)
            }
        }
        .padding(.vertical, 4)
    }
}
