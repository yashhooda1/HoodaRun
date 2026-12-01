import Foundation

let metersPerMile = 1609.344

// MARK: - Run type (drives calendar colors + library grouping)

enum RunType: String, Codable, CaseIterable, Identifiable {
    case easy, recovery, longRun, tempo, intervals, speed, mileRepeats, fartlek, strides, race, test

    var id: String { rawValue }

    var label: String {
        switch self {
        case .easy: return "Easy"
        case .recovery: return "Recovery"
        case .longRun: return "Long Run"
        case .tempo: return "Tempo"
        case .intervals: return "Intervals"
        case .speed: return "Speed Work"
        case .mileRepeats: return "Mile Repeats"
        case .fartlek: return "Fartlek"
        case .strides: return "Strides"
        case .race: return "Race"
        case .test: return "Test"
        }
    }
}

// MARK: - Step building blocks

enum StepKind: String, Codable, CaseIterable, Identifiable {
    case warmup, work, recovery, cooldown

    var id: String { rawValue }

    var label: String {
        switch self {
        case .warmup: return "Warm Up"
        case .work: return "Run"
        case .recovery: return "Recover"
        case .cooldown: return "Cool Down"
        }
    }
}

enum StepGoal: Codable, Hashable {
    case open
    case distance(meters: Double)
    case time(seconds: Double)

    var summary: String {
        switch self {
        case .open: return "Open"
        case .distance(let m): return Fmt.distance(m)
        case .time(let s): return Fmt.duration(s)
        }
    }
}

enum StepTarget: Codable, Hashable {
    case none
    case pace(fastSecPerMile: Int, slowSecPerMile: Int)
    case heartRateZone(Int)
    /// Relative target ("5K pace", "MP +30s") resolved against the athlete's current paces,
    /// so workouts retune automatically when their threshold changes.
    case zone(PaceZone, offset: Int)

    static func at(_ zone: PaceZone, _ offset: Int = 0) -> StepTarget { .zone(zone, offset: offset) }

    var summary: String? {
        switch self {
        case .none: return nil
        case .pace(let fast, let slow):
            return "\(Fmt.paceShort(Double(fast)))–\(Fmt.paceShort(Double(slow)))/mi"
        case .heartRateZone(let z): return "HR Zone \(z)"
        case .zone(let z, let off):
            return off == 0 ? "\(z.short) pace" : "\(z.short) \(off > 0 ? "+" : "−")\(abs(off))s"
        }
    }

    /// Converts a zone target into a concrete pace range for these paces.
    func resolved(_ p: PaceProfile) -> StepTarget {
        guard case let .zone(z, off) = self else { return self }
        return p.target(p.pace(for: z) + off, z.tolerance)
    }

    var midPace: Double? {
        if case let .pace(fast, slow) = self { return Double(fast + slow) / 2 }
        return nil
    }
}

struct WorkoutStepSpec: Codable, Hashable, Identifiable {
    var id = UUID()
    var kind: StepKind
    var goal: StepGoal
    var target: StepTarget = .none
    var name: String? = nil

    var summary: String {
        [goal.summary, target.summary].compactMap { $0 }.joined(separator: " @ ")
    }

    static func warmup(_ goal: StepGoal, _ target: StepTarget = .none) -> Self {
        .init(kind: .warmup, goal: goal, target: target)
    }
    static func run(_ goal: StepGoal, _ target: StepTarget = .none, name: String? = nil) -> Self {
        .init(kind: .work, goal: goal, target: target, name: name)
    }
    static func recover(_ goal: StepGoal, _ target: StepTarget = .none) -> Self {
        .init(kind: .recovery, goal: goal, target: target)
    }
    static func cooldown(_ goal: StepGoal, _ target: StepTarget = .none) -> Self {
        .init(kind: .cooldown, goal: goal, target: target)
    }
    /// Standing rest (vs. a jog recovery).
    static func rest(_ goal: StepGoal) -> Self {
        .init(kind: .recovery, goal: goal, name: "Rest")
    }
    static func jog(_ goal: StepGoal, _ target: StepTarget = .none) -> Self {
        .init(kind: .recovery, goal: goal, target: target, name: "Jog")
    }
}

struct IntervalBlockSpec: Codable, Hashable, Identifiable {
    var id = UUID()
    var iterations: Int
    var steps: [WorkoutStepSpec]

    static func single(_ step: WorkoutStepSpec) -> Self { .init(iterations: 1, steps: [step]) }
    static func `repeat`(_ n: Int, _ steps: [WorkoutStepSpec]) -> Self { .init(iterations: n, steps: steps) }
}

/// A planned step expanded out of its repeat block — used to label laps ("Run 3/6").
struct FlatStep: Hashable {
    let label: String
    let step: WorkoutStepSpec
}

// MARK: - Workout

struct WorkoutSpec: Codable, Hashable {
    var name: String
    var type: RunType
    var notes: String = ""
    var warmup: WorkoutStepSpec? = nil
    var blocks: [IntervalBlockSpec]
    var cooldown: WorkoutStepSpec? = nil

    static var blank: WorkoutSpec {
        WorkoutSpec(name: "", type: .easy, blocks: [.single(.run(.distance(meters: 3 * metersPerMile)))])
    }

    var isValid: Bool {
        !blocks.isEmpty && blocks.allSatisfy { !$0.steps.isEmpty && $0.iterations >= 1 }
    }

    /// Copy with every zone target turned into a concrete pace range (what the watch receives).
    func resolved(with p: PaceProfile) -> WorkoutSpec {
        func r(_ s: WorkoutStepSpec) -> WorkoutStepSpec {
            var s = s
            s.target = s.target.resolved(p)
            return s
        }
        var copy = self
        copy.warmup = warmup.map(r)
        copy.cooldown = cooldown.map(r)
        copy.blocks = blocks.map { b in
            var b = b
            b.steps = b.steps.map(r)
            return b
        }
        return copy
    }

    var flattened: [FlatStep] {
        var out: [FlatStep] = []
        if let warmup { out.append(FlatStep(label: "Warm Up", step: warmup)) }
        for block in blocks {
            for i in 1...max(block.iterations, 1) {
                for step in block.steps {
                    let label = block.iterations > 1 ? "\(step.name ?? step.kind.label) \(i)/\(block.iterations)" : (step.name ?? step.kind.label)
                    out.append(FlatStep(label: label, step: step))
                }
            }
        }
        if let cooldown { out.append(FlatStep(label: "Cool Down", step: cooldown)) }
        return out
    }

    /// One-line structure, e.g. "WU 2 mi · 6× (800m @ 6:22–6:38/mi + 400m) · CD 1 mi"
    var summary: String {
        var parts: [String] = []
        if let warmup { parts.append("WU \(warmup.goal.summary)") }
        for block in blocks {
            let inner = block.steps.map(\.summary).joined(separator: " + ")
            parts.append(block.iterations > 1 ? "\(block.iterations)× (\(inner))" : inner)
        }
        if let cooldown { parts.append("CD \(cooldown.goal.summary)") }
        return parts.joined(separator: " · ")
    }

    /// Rough distance/time estimate using the athlete's paces for steps without a pace target.
    func estimate(paces: PaceProfile) -> (meters: Double, seconds: Double) {
        var m = 0.0, t = 0.0
        for flat in flattened {
            let e = Self.estimate(flat.step, paces: paces)
            m += e.meters; t += e.seconds
        }
        return (m, t)
    }

    /// Per-step estimate. Open steps count as 60s so they still show up in the stripe.
    static func estimate(_ s: WorkoutStepSpec, paces: PaceProfile) -> (meters: Double, seconds: Double) {
        let pace = s.target.resolved(paces).midPace ?? Double(s.kind == .recovery ? paces.easy + 60 : paces.easy)
        let secPerMeter = pace / metersPerMile
        switch s.goal {
        case .open: return (0, 60)
        case .distance(let m): return (m, m * secPerMeter)
        case .time(let t): return (t / secPerMeter, t)
        }
    }
}
