import Foundation
import HealthKit
import WorkoutKit

/// Converts our Codable WorkoutSpec into Apple's WorkoutKit types.
enum WorkoutKitBridge {
    static func plan(for spec: WorkoutSpec, id: UUID) -> WorkoutPlan {
        WorkoutPlan(.custom(customWorkout(spec)), id: id)
    }

    static func customWorkout(_ spec: WorkoutSpec) -> CustomWorkout {
        CustomWorkout(activity: .running,
                      location: .outdoor,
                      displayName: spec.name,
                      warmup: spec.warmup.map(workoutStep),
                      blocks: spec.blocks.map(intervalBlock),
                      cooldown: spec.cooldown.map(workoutStep))
    }

    static func intervalBlock(_ block: IntervalBlockSpec) -> IntervalBlock {
        let steps = block.steps.map { s in
            IntervalStep(s.kind == .recovery ? .recovery : .work, step: workoutStep(s))
        }
        return IntervalBlock(steps: steps, iterations: block.iterations)
    }

    static func workoutStep(_ s: WorkoutStepSpec) -> WorkoutStep {
        var step = WorkoutStep(goal: goal(s.goal), alert: alert(s.target))
        if let name = s.name, !name.isEmpty { step.displayName = name }  // watchOS 11+ shows this on the watch
        return step
    }

    static func goal(_ g: StepGoal) -> WorkoutGoal {
        switch g {
        case .open: return .open
        case .distance(let m): return .distance(m, .meters)
        case .time(let s): return .time(s, .seconds)
        }
    }

    static func alert(_ t: StepTarget) -> (any WorkoutAlert)? {
        switch t {
        case .none:
            return nil
        case .pace(let fast, let slow):
            // Pace (sec/mi) → speed (m/s). Slower pace = lower speed.
            let lo = Measurement(value: metersPerMile / Double(max(fast, slow)), unit: UnitSpeed.metersPerSecond)
            let hi = Measurement(value: metersPerMile / Double(min(fast, slow)), unit: UnitSpeed.metersPerSecond)
            return SpeedRangeAlert(target: lo...hi, metric: .current)
        case .heartRateZone(let zone):
            return HeartRateZoneAlert(zone: zone)
        case .zone:
            return nil  // callers resolve zones first via WorkoutSpec.resolved(with:)
        }
    }
}

struct UpcomingRun {
    let id: UUID
    let spec: WorkoutSpec
    let date: Date
}

/// Pushes planned runs into the native Workout app on the Apple Watch.
@MainActor
final class WatchScheduler {
    static let shared = WatchScheduler()
    private let scheduler = WorkoutScheduler.shared

    var maxScheduled: Int { WorkoutScheduler.maxAllowedScheduledWorkoutCount }

    func requestAuthorization() async -> Bool {
        await scheduler.requestAuthorization() == .authorized
    }

    /// WorkoutKit caps how many workouts can sit on the watch, so the calendar is the
    /// source of truth and we mirror only the next N upcoming runs. Idempotent.
    func sync(_ upcoming: [UpcomingRun]) async {
        for existing in await scheduler.scheduledWorkouts {
            await scheduler.remove(existing.plan, at: existing.date)
        }
        for run in upcoming.filter(\.spec.isValid).prefix(maxScheduled) {
            await scheduler.schedule(WorkoutKitBridge.plan(for: run.spec, id: run.id), at: components(run.date))
        }
    }


    private func components(_ date: Date) -> DateComponents {
        Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    }
}
