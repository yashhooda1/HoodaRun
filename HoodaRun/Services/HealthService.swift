import Foundation
import HealthKit

struct RunAnalysis {
    let distanceMeters: Double
    let movingTime: TimeInterval
    let avgHR: Double?
    let mileSplits: [Split]
    let laps: [Split]

    var avgPace: Double? {
        distanceMeters > 1 ? movingTime / (distanceMeters / metersPerMile) : nil
    }
}

extension HKWorkout {
    var distanceMeters: Double {
        statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter()) ?? 0
    }
}

/// Reads completed runs from Apple Health and turns them into splits.
@MainActor
final class HealthService {
    static let shared = HealthService()
    let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        [HKObjectType.workoutType(),
         HKSeriesType.workoutRoute(),
         HKQuantityType(.distanceWalkingRunning),
         HKQuantityType(.heartRate),
         HKQuantityType(.runningSpeed),
         HKQuantityType(.vo2Max)]
    }

    func requestAuthorization() async throws {
        guard isAvailable else { return }
        try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: readTypes)
    }

    func runningWorkouts(from start: Date, to end: Date, limit: Int? = nil) async throws -> [HKWorkout] {
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForWorkouts(with: .running),
            HKQuery.predicateForSamples(withStart: start, end: end)
        ])
        let query = HKSampleQueryDescriptor(predicates: [.workout(predicate)],
                                            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
                                            limit: limit)
        return try await query.result(for: store)
    }

    /// Samples recorded by the workout itself; falls back to same-source samples in the
    /// workout window (avoids double counting the iPhone's pedometer).
    func quantitySamples(_ id: HKQuantityTypeIdentifier, during workout: HKWorkout) async throws -> [HKQuantitySample] {
        let type = HKQuantityType(id)
        let linked = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: HKQuery.predicateForObjects(from: workout))],
            sortDescriptors: [SortDescriptor(\.startDate)])
        let samples = try await linked.result(for: store)
        if !samples.isEmpty { return samples }

        let window = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate, options: .strictStartDate),
            HKQuery.predicateForObjects(from: [workout.sourceRevision.source])
        ])
        let fallback = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: window)],
                                               sortDescriptors: [SortDescriptor(\.startDate)])
        return try await fallback.result(for: store)
    }

    func analyze(_ workout: HKWorkout, plan: WorkoutSpec?) async throws -> RunAnalysis {
        let distance = try await quantitySamples(.distanceWalkingRunning, during: workout)
        let heartRate = try await quantitySamples(.heartRate, during: workout)

        let timeline = DistanceTimeline(spans: distance.map {
            DistanceSampleSpan(start: $0.startDate, end: $0.endDate, meters: $0.quantity.doubleValue(for: .meter()))
        })
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let hr = heartRate.map { HRPoint(date: $0.startDate, bpm: $0.quantity.doubleValue(for: bpm)) }

        let calc = SplitCalculator(timeline: timeline, heartRate: hr, pauses: Self.pauseIntervals(workout))
        let total = workout.distanceMeters > 0 ? workout.distanceMeters : timeline.total

        return RunAnalysis(
            distanceMeters: total,
            movingTime: workout.duration,
            avgHR: calc.avgHR(workout.startDate, workout.endDate),
            mileSplits: calc.distanceSplits(from: workout.startDate, to: workout.endDate),
            laps: calc.laps(Self.lapIntervals(workout), planned: plan?.flattened))
    }

    // MARK: Threshold inputs

    /// Recent runs (≥10 min), reduced to distance timeline + HR series for the estimator.
    func thresholdRuns(days: Int = 90, testWorkoutIDs: Set<UUID>) async throws -> [RunRecord] {
        let workouts = try await runningWorkouts(from: .now.addingTimeInterval(-Double(days) * 86_400),
                                                 to: .now, limit: 80)
        let bpm = HKUnit.count().unitDivided(by: .minute())
        var records: [RunRecord] = []
        for w in workouts where w.duration >= 10 * 60 {
            let distance = try await quantitySamples(.distanceWalkingRunning, during: w)
            guard !distance.isEmpty else { continue }
            let hr = try await quantitySamples(.heartRate, during: w)
            records.append(RunRecord(
                id: w.uuid, start: w.startDate, end: w.endDate,
                timeline: DistanceTimeline(spans: distance.map {
                    DistanceSampleSpan(start: $0.startDate, end: $0.endDate, meters: $0.quantity.doubleValue(for: .meter()))
                }),
                heartRate: HRSeries(hr.map { HRPoint(date: $0.startDate, bpm: $0.quantity.doubleValue(for: bpm)) }),
                pauses: Self.pauseIntervals(w),
                isThresholdTest: testWorkoutIDs.contains(w.uuid)))
        }
        return records
    }

    /// Most recent Apple Watch cardio fitness (VO₂ max) estimate.
    func latestVO2Max(days: Int = 90) async -> Double? {
        let predicate = HKQuery.predicateForSamples(withStart: .now.addingTimeInterval(-Double(days) * 86_400), end: .now)
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.vo2Max), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: 1)
        guard let sample = try? await query.result(for: store).first else { return nil }
        return sample.quantity.doubleValue(for: HKUnit(from: "ml/kg*min"))
    }

    static func pauseIntervals(_ w: HKWorkout) -> [DateInterval] {
        var result: [DateInterval] = []
        var pausedAt: Date?
        for e in (w.workoutEvents ?? []).sorted(by: { $0.dateInterval.start < $1.dateInterval.start }) {
            switch e.type {
            case .pause, .motionPaused:
                if pausedAt == nil { pausedAt = e.dateInterval.start }
            case .resume, .motionResumed:
                if let p = pausedAt {
                    result.append(DateInterval(start: p, end: max(p, e.dateInterval.start)))
                    pausedAt = nil
                }
            default:
                break
            }
        }
        if let p = pausedAt, p < w.endDate { result.append(DateInterval(start: p, end: w.endDate)) }
        return result
    }

    /// Lap boundaries, in order of preference: segment events (custom-workout steps),
    /// multiple workout activities, then manual lap markers.
    static func lapIntervals(_ w: HKWorkout) -> [DateInterval] {
        let events = (w.workoutEvents ?? []).sorted { $0.dateInterval.start < $1.dateInterval.start }

        let segments = events.filter { $0.type == .segment && $0.dateInterval.duration > 0 }.map(\.dateInterval)
        // Keep only leaf segments if Apple nests them.
        let leaves = segments.filter { s in
            !segments.contains { o in o != s && o.start >= s.start && o.end <= s.end }
        }
        if !leaves.isEmpty { return leaves }

        let activities = w.workoutActivities
        if activities.count > 1 {
            return activities.compactMap { a in a.endDate.map { DateInterval(start: a.startDate, end: $0) } }
        }

        let markers = events.filter { $0.type == .lap }.map(\.dateInterval.start)
            .filter { $0 > w.startDate && $0 < w.endDate }
        guard !markers.isEmpty else { return [] }
        let bounds = [w.startDate] + markers + [w.endDate]
        return zip(bounds, bounds.dropFirst()).map { DateInterval(start: $0, end: $1) }
    }
}
